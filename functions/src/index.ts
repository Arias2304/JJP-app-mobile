import {initializeApp} from "firebase-admin/app";
import {DocumentReference, FieldValue, getFirestore} from "firebase-admin/firestore";
import {getMessaging} from "firebase-admin/messaging";
import {getStorage} from "firebase-admin/storage";
import * as logger from "firebase-functions/logger";
import {onDocumentCreated} from "firebase-functions/v2/firestore";
import {HttpsError, onCall} from "firebase-functions/v2/https";
import {onSchedule} from "firebase-functions/v2/scheduler";

initializeApp();

// Firestore/Eventarc in this Firebase project are in São Paulo. Keep both the
// background trigger and callable copy operation co-located with the data.
const region = "southamerica-east1";
const clientNotificationTypes = new Set([
  "clientProgressPublished", "clientMediaPublished", "projectUpdated",
]);
const invalidTokenCodes = new Set([
  "messaging/registration-token-not-registered",
  "messaging/invalid-registration-token",
]);

type NotificationDocument = {
  userId?: unknown;
  type?: unknown;
  title?: unknown;
  message?: unknown;
  entityType?: unknown;
  entityId?: unknown;
  projectId?: unknown;
};

type DeviceDocument = {
  token?: unknown;
  isActive?: unknown;
};

type DeadlineSource = "projectTask" | "operationalTask";
type ReminderType = "dueSoon24h" | "dueToday" | "overdue";

const deadlineTimeZone = "America/Bogota";
const hourMs = 60 * 60 * 1000;

function timestampDate(value: unknown): Date | null {
  return typeof value === "object" && value !== null &&
    "toDate" in value && typeof (value as {toDate?: unknown}).toDate === "function"
    ? (value as {toDate: () => Date}).toDate() : null;
}

function localDateKey(value: Date): string {
  const parts = new Intl.DateTimeFormat("en-US", {
    timeZone: deadlineTimeZone, year: "numeric", month: "2-digit", day: "2-digit",
  }).formatToParts(value);
  const field = (name: string) => parts.find((part) => part.type === name)?.value ?? "";
  return `${field("year")}-${field("month")}-${field("day")}`;
}

function localHour(value: Date): number {
  const part = new Intl.DateTimeFormat("en-US", {
    timeZone: deadlineTimeZone, hour: "2-digit", hourCycle: "h23",
  }).formatToParts(value).find((item) => item.type === "hour")?.value;
  return Number(part ?? "24") % 24;
}

function isTerminalDeadlineStatus(status: unknown, source: DeadlineSource): boolean {
  if (source === "projectTask") return status === "completed" || status === "cancelled";
  return status === "approved" || status === "cancelled" || status === "pending_review";
}

function eligibleReminder(dueDate: Date, now: Date): ReminderType | null {
  const remaining = dueDate.getTime() - now.getTime();
  if (remaining <= 0) return "overdue";
  // A two-hour tolerance keeps the hourly job resilient to delayed runs.
  if (remaining >= 23 * hourMs && remaining <= 25 * hourMs) return "dueSoon24h";
  // The day-of reminder is sent at the start of the Bogotá business day. The
  // gap avoids a due-soon and day-of message being generated in the same run.
  if (localDateKey(dueDate) === localDateKey(now) && localHour(now) <= 1 &&
      remaining > 2 * hourMs) return "dueToday";
  return null;
}

function reminderCopy(source: DeadlineSource, type: ReminderType, title: string, due: Date) {
  const time = new Intl.DateTimeFormat("es-CO", {
    timeZone: deadlineTimeZone, hour: "2-digit", minute: "2-digit", hourCycle: "h23",
  }).format(due);
  const taskLabel = source === "projectTask" ? "Tu tarea" : "Tu tarea operativa";
  if (type === "overdue") {
    return {title: "Tarea vencida", message: `${title} está vencida.`, suffix: "Overdue"};
  }
  if (type === "dueToday") {
    return {title: `${taskLabel} vence hoy`, message: `${title} vence hoy a las ${time}.`, suffix: "DueToday"};
  }
  return {title: `${taskLabel} vence mañana`, message: `${title} vence mañana a las ${time}.`, suffix: "DueSoon"};
}

async function createDeadlineReminder(
  source: DeadlineSource,
  taskReference: DocumentReference,
  taskId: string,
  recipientId: string,
  reminderType: ReminderType,
  expectedDue: Date,
) {
  const db = getFirestore();
  const reminderId = `${source}_${taskId}_${reminderType}_${expectedDue.getTime()}_${recipientId}`;
  const reminderReference = db.collection("deadline_reminders").doc(reminderId);
  await db.runTransaction(async (transaction) => {
    const [taskSnapshot, reminderSnapshot, userSnapshot] = await Promise.all([
      transaction.get(taskReference), transaction.get(reminderReference),
      transaction.get(db.collection("users").doc(recipientId)),
    ]);
    if (!taskSnapshot.exists || reminderSnapshot.exists || !userSnapshot.exists ||
        userSnapshot.data()?.role === "client" || userSnapshot.data()?.isActive !== true) return;
    const task = taskSnapshot.data()!;
    const due = timestampDate(task.dueDate);
    if (!due || due.getTime() !== expectedDue.getTime() ||
        isTerminalDeadlineStatus(task.status, source)) return;
    const currentType = eligibleReminder(due, new Date());
    if (currentType !== reminderType) return;
    const name = stringValue(task.title, 160) ?? "Esta tarea";
    const copy = reminderCopy(source, reminderType, name, due);
    const notification = db.collection("notifications").doc();
    transaction.set(notification, {
      userId: recipientId,
      type: `${source === "projectTask" ? "task" : "operationalTask"}${copy.suffix}`,
      title: copy.title,
      message: copy.message,
      entityType: source === "projectTask" ? "task" : "operationalTask",
      entityId: taskId,
      projectId: typeof task.projectId === "string" ? task.projectId : null,
      isRead: false, readAt: null, createdAt: FieldValue.serverTimestamp(),
      createdBySystem: true,
      metadata: {reminderType, dueDateEpoch: due.getTime()},
    });
    transaction.set(reminderReference, {
      taskType: source, taskId, userId: recipientId, reminderType,
      dueDate: task.dueDate, dueDateEpoch: due.getTime(), notificationId: notification.id,
      sentAt: FieldValue.serverTimestamp(),
    });
  });
}

async function processDeadlineCollection(collection: "tasks" | "operational_tasks", source: DeadlineSource) {
  const db = getFirestore();
  const now = new Date();
  const query = await db.collection(collection)
    .where("dueDate", ">=", new Date(now.getTime() - 48 * hourMs))
    .where("dueDate", "<=", new Date(now.getTime() + 25 * hourMs)).get();
  for (const snapshot of query.docs) {
    const data = snapshot.data();
    const due = timestampDate(data.dueDate);
    if (!due || isTerminalDeadlineStatus(data.status, source)) continue;
    const type = eligibleReminder(due, now);
    if (!type) continue;
    const recipients = source === "projectTask"
      ? (Array.isArray(data.assignedUserIds) ? data.assignedUserIds : [])
      : (type === "overdue" ? [data.assignedTo, data.assignedBy] : [data.assignedTo]);
    for (const recipient of new Set(recipients.filter((value): value is string => typeof value === "string" && value.length > 0))) {
      await createDeadlineReminder(source, snapshot.ref, snapshot.id, recipient, type, due);
    }
  }
}

/// Hourly backend-only evaluator. It reads only a bounded deadline window and
/// writes a deterministic receipt before the notification, so retries cannot
/// produce duplicate internal notifications or FCM sends.
export const checkTaskDeadlines = onSchedule(
  {schedule: "every 1 hours", timeZone: deadlineTimeZone, region},
  async () => {
    await Promise.all([
      processDeadlineCollection("tasks", "projectTask"),
      processDeadlineCollection("operational_tasks", "operationalTask"),
    ]);
  },
);

function stringValue(value: unknown, maxLength = 160): string | null {
  return typeof value === "string" && value.trim().length > 0
    ? value.trim().slice(0, maxLength)
    : null;
}

function safeBody(type: string, message: string): string {
  // A rejection may contain internal comments. Only the assignment copy is
  // mirrored, and it is bounded; other messages are intentionally generic.
  if (type === "taskAssigned") return message.slice(0, 140);
  if (type === "clientProgressPublished" || type === "clientMediaPublished" || type === "projectUpdated") {
    return "Hay una nueva actualización disponible.";
  }
  if (type.includes("Rejected")) return "Revisa el resultado en la aplicación.";
  return "Tienes una nueva actualización. Ábrela para ver el detalle.";
}

function validNotification(data: NotificationDocument): data is Required<
  Pick<NotificationDocument, "userId" | "type" | "title" | "message" | "entityType" | "entityId">
> & NotificationDocument {
  return stringValue(data.userId, 128) !== null
    && stringValue(data.type, 80) !== null
    && stringValue(data.title, 100) !== null
    && stringValue(data.message, 500) !== null
    && stringValue(data.entityType, 80) !== null
    && stringValue(data.entityId, 128) !== null;
}

export const sendPushOnNotificationCreated = onDocumentCreated(
  {document: "notifications/{notificationId}", region},
  async (event) => {
    const snapshot = event.data;
    if (!snapshot) return;
    const notification = snapshot.data() as NotificationDocument;
    if (!validNotification(notification)) {
      logger.warn("Skipped malformed notification push", {notificationId: snapshot.id});
      return;
    }

    const userId = stringValue(notification.userId)!;
    const type = stringValue(notification.type)!;
    const user = await getFirestore().collection("users").doc(userId).get();
    if (!user.exists) {
      logger.warn("Skipped push for missing recipient", {notificationId: snapshot.id});
      return;
    }
    if (user.data()?.role === "client" && !clientNotificationTypes.has(type)) {
      logger.warn("Skipped non-client notification for client recipient", {
        notificationId: snapshot.id,
        type,
      });
      return;
    }

    const devices = await user.ref.collection("devices")
      .where("isActive", "==", true)
      .get();
    const seenTokens = new Set<string>();
    const targets = devices.docs.flatMap((device) => {
      const token = stringValue((device.data() as DeviceDocument).token, 4096);
      return token === null || seenTokens.has(token)
        ? []
        : (seenTokens.add(token), [{token, reference: device.ref}]);
    });
    if (targets.length === 0) return;

    const title = stringValue(notification.title, 100)!;
    const message = stringValue(notification.message, 500)!;
    const payloadData: Record<string, string> = {
      notificationId: snapshot.id,
      entityType: stringValue(notification.entityType)!,
      entityId: stringValue(notification.entityId)!,
      notificationType: type,
    };
    const projectId = stringValue(notification.projectId);
    if (projectId !== null) payloadData.projectId = projectId;

    for (let index = 0; index < targets.length; index += 500) {
      const batch = targets.slice(index, index + 500);
      const result = await getMessaging().sendEachForMulticast({
        tokens: batch.map((target) => target.token),
        notification: {title, body: safeBody(type, message)},
        data: payloadData,
        android: {
          priority: "high",
          notification: {channelId: "general_notifications"},
        },
      });
      const invalidDevices = result.responses.flatMap((response, responseIndex) => {
        const code = response.error?.code;
        return response.success || !code || !invalidTokenCodes.has(code)
          ? []
          : [batch[responseIndex].reference];
      });
      await Promise.all(invalidDevices.map((reference) => reference.update({
        isActive: false,
        invalidatedAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      })));
      if (result.failureCount > 0) {
        logger.warn("One or more FCM deliveries failed", {
          notificationId: snapshot.id,
          failures: result.failureCount,
          invalidTokens: invalidDevices.length,
        });
      }
    }
  },
);

function requiredString(value: unknown, field: string, maxLength = 512): string {
  const parsed = stringValue(value, maxLength);
  if (parsed === null) throw new HttpsError("invalid-argument", `Invalid ${field}.`);
  return parsed;
}

function optionalText(value: unknown, field: string, maxLength: number): string | null {
  if (value === undefined || value === null || value === "") return null;
  if (typeof value !== "string" || value.trim().length > maxLength) {
    throw new HttpsError("invalid-argument", `Invalid ${field}.`);
  }
  return value.trim() || null;
}

/**
 * Creates a client-safe copy of one approved report photo.  The Flutter app
 * supplies identifiers only; all relationships and the source path are proved
 * again here using Admin SDK before any Storage operation takes place.
 */
export const publishClientMedia = onCall({region}, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Sign in first.");
  const db = getFirestore();
  const uid = request.auth.uid;
  const user = await db.collection("users").doc(uid).get();
  if (!user.exists || user.data()?.isActive !== true || user.data()?.role !== "admin") {
    throw new HttpsError("permission-denied", "Only an active admin can publish media.");
  }

  const data = request.data as Record<string, unknown>;
  const projectId = requiredString(data.projectId, "projectId", 128);
  const reportId = requiredString(data.reportId, "reportId", 128);
  const sourceStoragePath = requiredString(data.sourceStoragePath, "sourceStoragePath", 1024);
  const title = optionalText(data.title, "title", 120);
  const description = optionalText(data.description, "description", 1000);
  const order = data.order === undefined ? 0 : data.order;
  if (!Number.isInteger(order) || (order as number) < 0 || (order as number) > 1000000) {
    throw new HttpsError("invalid-argument", "Invalid order.");
  }

  const [project, report] = await Promise.all([
    db.collection("projects").doc(projectId).get(),
    db.collection("task_progress_reports").doc(reportId).get(),
  ]);
  if (!project.exists) throw new HttpsError("not-found", "Project not found.");
  if (!report.exists) throw new HttpsError("not-found", "Report not found.");
  const reportData = report.data()!;
  if (reportData.projectId !== projectId || reportData.status !== "approved") {
    throw new HttpsError("failed-precondition", "Only approved reports from this project can be published.");
  }
  const taskId = requiredString(reportData.taskId, "report.taskId", 128);
  const task = await db.collection("tasks").doc(taskId).get();
  if (!task.exists || task.data()?.projectId !== projectId) {
    throw new HttpsError("failed-precondition", "The report task does not belong to this project.");
  }
  const photos = Array.isArray(reportData.photos) ? reportData.photos : [];
  const source = photos.find((photo: unknown) =>
    typeof photo === "object" && photo !== null &&
    (photo as Record<string, unknown>).storagePath === sourceStoragePath,
  ) as Record<string, unknown> | undefined;
  const expectedPrefix = `projects/${projectId}/tasks/${taskId}/progress_reports/${reportId}/`;
  if (!source || !sourceStoragePath.startsWith(expectedPrefix)) {
    throw new HttpsError("permission-denied", "The selected file is not evidence for this report.");
  }
  const sourceFileName = requiredString(source.fileName, "photo.fileName", 180);
  if (sourceStoragePath !== `${expectedPrefix}${sourceFileName}` || !/^[A-Za-z0-9._-]+$/.test(sourceFileName)) {
    throw new HttpsError("invalid-argument", "Invalid source file.");
  }
  const existing = await db.collection("client_project_media_audit")
    .where("sourceStoragePath", "==", sourceStoragePath).limit(1).get();
  if (!existing.empty) {
    throw new HttpsError("already-exists", "This photograph is already published.");
  }

  const bucket = getStorage().bucket();
  const sourceFile = bucket.file(sourceStoragePath);
  const [exists] = await sourceFile.exists();
  if (!exists) throw new HttpsError("not-found", "The source image no longer exists.");
  const mediaRef = db.collection("client_project_media").doc();
  const publishedStoragePath = `client_projects/${projectId}/gallery/${mediaRef.id}/${sourceFileName}`;
  const destinationFile = bucket.file(publishedStoragePath);
  const [sourceMetadata] = await sourceFile.getMetadata();
  await sourceFile.copy(destinationFile);
  // Do not carry `createdBy` or firebaseStorageDownloadTokens from the
  // internal object. Client reads are authenticated by Storage Rules, not a
  // reusable token URL, and no internal-user metadata reaches this namespace.
  await destinationFile.setMetadata({
    contentType: sourceMetadata.contentType || "image/jpeg",
    cacheControl: "private, max-age=86400",
    metadata: {},
  });

  try {
    const now = FieldValue.serverTimestamp();
    const batch = db.batch();
    // This is the only document clients can read: no internal IDs or paths.
    batch.set(mediaRef, {
      projectId, publishedStoragePath, title, description, order,
      isPublished: true, publishedBy: uid, publishedAt: now, updatedAt: now,
    });
    batch.set(db.collection("client_project_media_audit").doc(mediaRef.id), {
      mediaId: mediaRef.id, projectId, sourceReportId: reportId,
      sourceTaskId: taskId, sourceActivityId: task.data()?.activityId ?? null,
      sourceStoragePath, publishedStoragePath, createdBy: uid, createdAt: now,
    });
    batch.set(db.collection("project_timeline_events").doc(`client_media_${mediaRef.id}`), {
      projectId, type: "clientMediaPublished", actorId: uid, actorRole: "admin",
      actorDisplayName: stringValue(user.data()?.fullName, 160) ?? "Administrador",
      title: "Fotografía publicada al cliente",
      description: "Administrador publicó una nueva fotografía para el cliente.",
      entityType: "clientMedia", entityId: mediaRef.id,
      metadata: {sourceReportId: reportId}, visibility: "admin_manager",
      systemGenerated: false, createdAt: now,
    });
    const clients = Array.isArray(project.data()?.clientIds)
      ? project.data()!.clientIds.filter((id: unknown): id is string => typeof id === "string") : [];
    for (const clientId of new Set(clients)) {
      batch.set(db.collection("notifications").doc(), {
        userId: clientId, type: "clientMediaPublished", title: "Nuevas fotos de tu obra",
        message: "Publicamos nuevas fotografías del avance de tu obra.",
        entityType: "clientProjectMedia", entityId: mediaRef.id, projectId, isRead: false,
        readAt: null, createdAt: now, createdBySystem: true,
      });
    }
    await batch.commit();
  } catch (error) {
    await bucket.file(publishedStoragePath).delete({ignoreNotFound: true});
    throw error;
  }
  return {mediaId: mediaRef.id, publishedStoragePath};
});
