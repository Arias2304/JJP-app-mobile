import {initializeApp} from "firebase-admin/app";
import {getAuth} from "firebase-admin/auth";
import {DocumentReference, FieldPath, FieldValue, getFirestore} from "firebase-admin/firestore";
import {getMessaging} from "firebase-admin/messaging";
import {getStorage} from "firebase-admin/storage";
import * as logger from "firebase-functions/logger";
import {onDocumentCreated, onDocumentUpdated, onDocumentWritten} from "firebase-functions/v2/firestore";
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

/**
 * Firestore Rules cannot hide individual fields on /tasks.  This projection is
 * the only task document a worker can read, and contains just the execution
 * context required by the mobile flow. It is updated by Admin SDK so clients
 * cannot forge a view for another worker.
 */
async function syncWorkerTaskViews(taskId: string, data?: Record<string, unknown>) {
  const db = getFirestore();
  const current = await db.collection("worker_task_views").where("taskId", "==", taskId).get();
  const batch = db.batch();
  if (!data || typeof data.projectId !== "string" || !Array.isArray(data.assignedUserIds)) {
    current.docs.forEach((doc) => batch.delete(doc.ref));
    await batch.commit();
    return;
  }
  const [project, objective, activity] = await Promise.all([
    db.collection("projects").doc(data.projectId).get(),
    typeof data.objectiveId === "string"
      ? db.collection("project_objectives").doc(data.objectiveId).get() : Promise.resolve(null),
    typeof data.activityId === "string"
      ? db.collection("project_activities").doc(data.activityId).get() : Promise.resolve(null),
  ]);
  // Obra eliminada (borrado lógico): el trabajador deja de ver sus tareas.
  const projectDeleted = project.data()?.isDeleted === true;
  const workers = projectDeleted ? [] : [...new Set(data.assignedUserIds.filter((id): id is string => typeof id === "string" && id.length > 0))];
  const desired = new Set(workers.map((workerId) => `${workerId}_${taskId}`));
  current.docs.filter((doc) => !desired.has(doc.id)).forEach((doc) => batch.delete(doc.ref));
  for (const workerId of workers) {
    batch.set(db.collection("worker_task_views").doc(`${workerId}_${taskId}`), {
      workerId, taskId, projectId: data.projectId,
      projectName: typeof project.data()?.name === "string" ? project.data()!.name : "Obra asignada",
      projectNumber: typeof project.data()?.projectNumber === "string" ? project.data()!.projectNumber : "",
      objectiveTitle: typeof objective?.data()?.title === "string" ? objective.data()!.title : null,
      activityTitle: typeof activity?.data()?.title === "string" ? activity.data()!.title : null,
      title: typeof data.title === "string" ? data.title : "Tarea asignada",
      description: typeof data.description === "string" ? data.description : "",
      assignedUserIds: [workerId], priority: data.priority ?? "medium", status: data.status ?? "pending",
      dueDate: data.dueDate ?? null, scheduledStart: data.scheduledStart ?? null,
      scheduledEnd: data.scheduledEnd ?? null, objectiveId: data.objectiveId ?? null,
      activityId: data.activityId ?? null, createdBy: "", updatedAt: FieldValue.serverTimestamp(),
      // Visibilidad por rol que decide el Admin: define la primera etapa de
      // aprobación del avance que registra el trabajador.
      hiddenFromManagers: data.hiddenFromManagers === true,
      hiddenFromSupervisors: data.hiddenFromSupervisors === true,
    });
  }
  await batch.commit();
}

export const syncWorkerTaskViewsOnWrite = onDocumentWritten(
  {document: "tasks/{taskId}", region},
  async (event) => syncWorkerTaskViews(event.params.taskId, event.data?.after.exists
    ? event.data.after.data() : undefined),
);

/** Responsables de un rol en la obra: principal (campo antiguo) + lista. */
function projectPeople(project: Record<string, unknown> | undefined, single: string, many: string): string[] {
  const first = typeof project?.[single] === "string" ? project[single] as string : "";
  const list = Array.isArray(project?.[many]) ? (project![many] as unknown[]) : [];
  return [...new Set([first, ...list].filter((id): id is string => typeof id === "string" && id.length > 0))];
}

/**
 * Avisa a los revisores de un avance nuevo. El trabajador no puede leer la
 * obra para saber quiénes son (puede haber varios supervisores), así que lo
 * hace el servidor según la etapa con la que nació el reporte.
 */
export const notifyProgressReviewers = onDocumentCreated(
  {document: "task_progress_reports/{reportId}", region},
  async (event) => {
    const report = event.data?.data();
    if (!report || typeof report.projectId !== "string") return;
    const db = getFirestore();
    const [project, task] = await Promise.all([
      db.collection("projects").doc(report.projectId).get(),
      typeof report.taskId === "string" ? db.collection("tasks").doc(report.taskId).get() : Promise.resolve(null),
    ]);
    if (!project.exists || project.data()?.isDeleted === true) return;
    const data = project.data();
    const status = report.status;
    const recipients = status === "pending_supervisor" ? projectPeople(data, "supervisorId", "supervisorIds")
      : status === "pending_manager" ? projectPeople(data, "managerId", "managerIds")
        : status === "pending_admin" ? projectPeople(data, "createdBy", "__none__") : [];
    const type = status === "pending_supervisor" ? "progressPendingSupervisor"
      : status === "pending_manager" ? "progressPendingManager" : "progressPendingAdmin";
    const taskTitle = stringValue(task?.data()?.title, 160) ?? "una tarea";
    const batch = db.batch();
    for (const userId of recipients) {
      batch.set(db.collection("notifications").doc(`progress_${event.params.reportId}_${userId}`), {
        userId, type,
        title: "Avance pendiente de revisión",
        message: `Se registró un avance en ${taskTitle}.`,
        entityType: "taskProgressReport", entityId: event.params.reportId,
        projectId: report.projectId,
        isRead: false, readAt: null, createdAt: FieldValue.serverTimestamp(),
        createdBySystem: true,
        metadata: {taskId: typeof report.taskId === "string" ? report.taskId : null},
      });
    }
    if (recipients.length > 0) await batch.commit();
  },
);

/**
 * Al eliminar o restaurar una obra (isDeleted) se recalculan las vistas de
 * trabajador de todas sus tareas: se borran al eliminar y vuelven al restaurar.
 */
export const syncWorkerTaskViewsOnProjectDeletion = onDocumentUpdated(
  {document: "projects/{projectId}", region},
  async (event) => {
    const before = event.data?.before.data()?.isDeleted === true;
    const after = event.data?.after.data()?.isDeleted === true;
    if (before === after) return;
    const tasks = await getFirestore().collection("tasks")
      .where("projectId", "==", event.params.projectId).get();
    for (const task of tasks.docs) {
      await syncWorkerTaskViews(task.id, task.data());
    }
  },
);

/**
 * One-page repair for tasks created before worker_task_views existed.  It is
 * intentionally callable only by an active admin: clients cannot create or
 * alter projections, and deployment does not silently expand Firestore reads.
 * Invoke it repeatedly with the returned cursor until `nextTaskId` is null.
 */
export const backfillWorkerTaskViews = onCall({region}, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Sign in first.");
  await activeAdmin(request.auth.uid);
  const input = request.data as Record<string, unknown> | undefined;
  const requestedLimit = input?.limit;
  const limit = typeof requestedLimit === "number" && Number.isInteger(requestedLimit)
    ? Math.min(Math.max(requestedLimit, 1), 100) : 50;
  const cursor = typeof input?.startAfterTaskId === "string" && input.startAfterTaskId.length > 0
    ? input.startAfterTaskId : null;
  let query = getFirestore().collection("tasks")
    .orderBy(FieldPath.documentId()).limit(limit);
  if (cursor) query = query.startAfter(cursor);
  const tasks = await query.get();
  for (const task of tasks.docs) {
    await syncWorkerTaskViews(task.id, task.data());
  }
  return {
    processed: tasks.size,
    nextTaskId: tasks.size === limit ? tasks.docs.at(-1)?.id ?? null : null,
  };
});

// Scoped directory used by manager/supervisor assignment screens. It contains
// no email, activation controls or global role-management data.
export const syncProjectAssignableUserOnWrite = onDocumentWritten(
  {document: "project_members/{membershipId}", region},
  async (event) => {
    const after = event.data?.after;
    const db = getFirestore();
    if (!after?.exists) {
      await db.collection("project_assignable_users").doc(event.params.membershipId).delete();
      return;
    }
    const membership = after.data();
    if (!membership) return;
    const projectId = membership.projectId;
    const userId = membership.userId;
    if (typeof projectId !== "string" || typeof userId !== "string") return;
    const user = await db.collection("users").doc(userId).get();
    if (!user.exists) return;
    const profile = user.data()!;
    await db.collection("project_assignable_users").doc(event.params.membershipId).set({
      projectId, userId, projectRole: membership.projectRole ?? null,
      isActive: membership.isActive === true,
      displayName: typeof profile.fullName === "string" ? profile.fullName : "Usuario",
      updatedAt: FieldValue.serverTimestamp(),
    });
  },
);

/**
 * Minimal staff directory. Full `users` profiles (email, phone, audit data)
 * are readable only by their owner and Admin, but Gestor/Supervisor need
 * names, roles and active state to assign tasks, operational tasks and team
 * members. This projection carries exactly that and nothing else.
 */
async function syncUserDirectory(uid: string, data?: Record<string, unknown>) {
  const reference = getFirestore().collection("user_directory").doc(uid);
  if (!data) {
    await reference.delete();
    return;
  }
  await reference.set({
    uid,
    fullName: typeof data.fullName === "string" && data.fullName.trim().length > 0
      ? data.fullName.trim() : "Usuario",
    role: typeof data.role === "string" && managedRoles.has(data.role) ? data.role : null,
    isActive: data.isActive === true,
    updatedAt: FieldValue.serverTimestamp(),
  });
}

export const syncUserDirectoryOnWrite = onDocumentWritten(
  {document: "users/{userId}", region},
  async (event) => syncUserDirectory(event.params.userId, event.data?.after.exists
    ? event.data.after.data() : undefined),
);

/**
 * One-time repair for profiles created before `user_directory` existed.
 * Active admin only; the user base is small, so one call processes everything.
 */
export const backfillUserDirectory = onCall({region}, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Sign in first.");
  await activeAdmin(request.auth.uid);
  const users = await getFirestore().collection("users").get();
  for (const user of users.docs) {
    await syncUserDirectory(user.id, user.data());
  }
  return {processed: users.size};
});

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
  // Las tareas de obras eliminadas (borrado lógico) no generan recordatorios.
  const deletedProjects = new Map<string, boolean>();
  async function projectDeleted(projectId: unknown): Promise<boolean> {
    if (typeof projectId !== "string" || projectId.length === 0) return false;
    if (!deletedProjects.has(projectId)) {
      const project = await db.collection("projects").doc(projectId).get();
      deletedProjects.set(projectId, project.data()?.isDeleted === true);
    }
    return deletedProjects.get(projectId)!;
  }
  for (const snapshot of query.docs) {
    const data = snapshot.data();
    const due = timestampDate(data.dueDate);
    if (!due || isTerminalDeadlineStatus(data.status, source)) continue;
    if (await projectDeleted(data.projectId)) continue;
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

const managedRoles = new Set(["admin", "manager", "supervisor", "worker", "client"]);

function managedRole(value: unknown): string {
  const role = requiredString(value, "role", 32);
  if (!managedRoles.has(role)) throw new HttpsError("invalid-argument", "Invalid role.");
  return role;
}

function managedEmail(value: unknown): string {
  const email = requiredString(value, "email", 320).toLowerCase();
  // Firebase Authentication will perform its own definitive validation. This
  // inexpensive guard makes malformed callable payloads fail consistently.
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
    throw new HttpsError("invalid-argument", "Invalid email.");
  }
  return email;
}

async function activeAdmin(uid: string) {
  const profile = await getFirestore().collection("users").doc(uid).get();
  if (!profile.exists || profile.data()?.isActive !== true || profile.data()?.role !== "admin") {
    throw new HttpsError("permission-denied", "Only an active administrator can manage users.");
  }
  return profile;
}

async function activeMemberships(uid: string) {
  return getFirestore().collection("project_members")
    .where("userId", "==", uid).where("isActive", "==", true).get();
}

async function assertNotLastActiveAdmin(uid: string, current: Record<string, unknown>) {
  if (current.role !== "admin" || current.isActive !== true) return;
  const admins = await getFirestore().collection("users")
    .where("role", "==", "admin").where("isActive", "==", true).limit(2).get();
  if (admins.docs.length <= 1 && admins.docs[0]?.id === uid) {
    throw new HttpsError("failed-precondition", "The last active administrator cannot be changed.");
  }
}

async function auditAdminOperation(
  actorId: string, targetUserId: string, operation: string, metadata: Record<string, unknown> = {},
) {
  await getFirestore().collection("admin_audit_events").add({
    actorId, targetUserId, operation, metadata,
    createdAt: FieldValue.serverTimestamp(),
  });
}

/**
 * Administrative account creation deliberately never signs a new user into
 * the administrator's device. There is no transactional-email provider in
 * this project: a password-reset link is generated but never returned or
 * persisted, and the audit explicitly records that external delivery is
 * pending. Configure an email provider before presenting this as an invite.
 */
export const createManagedUser = onCall({region}, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Sign in first.");
  await activeAdmin(request.auth.uid);
  const data = request.data as Record<string, unknown>;
  const requestId = requiredString(data.requestId, "requestId", 180);
  const fullName = requiredString(data.fullName, "fullName", 160);
  const email = managedEmail(data.email);
  const role = managedRole(data.role);
  const phoneNumber = optionalText(data.phoneNumber, "phoneNumber", 40);
  const db = getFirestore();
  const receipt = db.collection("admin_user_operations").doc(requestId);
  const prior = await receipt.get();
  if (prior.exists) {
    const previous = prior.data();
    if (previous?.actorId !== request.auth.uid || previous?.email !== email) {
      throw new HttpsError("permission-denied", "Invalid idempotency request.");
    }
    if (typeof previous?.targetUserId === "string") return {uid: previous.targetUserId, repeated: true};
    // A failed attempt was fully compensated (Auth account deleted/disabled),
    // so the same request may be retried instead of being stuck forever.
    if (previous?.status !== "failed") {
      throw new HttpsError("aborted", "The previous request is still being processed.");
    }
  }
  await receipt.set({actorId: request.auth.uid, email, operation: "createUser", status: "processing", createdAt: FieldValue.serverTimestamp()});
  let authUserId: string | null = null;
  let profileCreated = false;
  try {
    try {
      const existing = await getAuth().getUserByEmail(email);
      throw new HttpsError("already-exists", `An account already exists (${existing.uid}).`);
    } catch (error) {
      if (error instanceof HttpsError ||
          (error as {code?: string}).code !== "auth/user-not-found") throw error;
    }
    const authUser = await getAuth().createUser({email, displayName: fullName, disabled: false});
    authUserId = authUser.uid;
    await getAuth().setCustomUserClaims(authUser.uid, {role, isActive: true});
    // Validates that an initial-password link can be generated. It is neither
    // logged nor returned because this codebase has no mail delivery service.
    await getAuth().generatePasswordResetLink(email);
    const now = FieldValue.serverTimestamp();
    await db.runTransaction(async (transaction) => {
      const currentReceipt = await transaction.get(receipt);
      if (!currentReceipt.exists || currentReceipt.data()?.actorId !== request.auth!.uid) {
        throw new HttpsError("aborted", "The operation receipt is no longer valid.");
      }
      transaction.create(db.collection("users").doc(authUser.uid), {
        uid: authUser.uid, fullName, email, role, isActive: true, phoneNumber,
        createdAt: now, updatedAt: now, createdBy: request.auth!.uid,
      });
      transaction.update(receipt, {targetUserId: authUser.uid, status: "completed", updatedAt: now});
    });
    profileCreated = true;
    try {
      await auditAdminOperation(request.auth.uid, authUser.uid, "user_created", {role, invitationDelivery: "firebase_auth_email_from_app"});
    } catch (auditError) {
      logger.error("Created managed user without audit event", {uid: authUser.uid, auditError});
    }
    return {uid: authUser.uid, invitationDelivery: "firebase_auth_email_from_app"};
  } catch (error) {
    if (authUserId !== null && !profileCreated) {
      // Compensate a Firestore failure so a newly created Auth account cannot
      // remain usable without its authorization profile. If deletion itself
      // fails, disable the account as the safe fallback.
      try { await getAuth().deleteUser(authUserId); } catch (_) {
        await getAuth().updateUser(authUserId, {disabled: true});
      }
    }
    await receipt.set({status: "failed", failedAt: FieldValue.serverTimestamp()}, {merge: true});
    throw error;
  }
});

export const updateManagedUser = onCall({region}, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Sign in first.");
  await activeAdmin(request.auth.uid);
  const data = request.data as Record<string, unknown>;
  const uid = requiredString(data.uid, "uid", 128);
  const fullName = requiredString(data.fullName, "fullName", 160);
  const phoneNumber = optionalText(data.phoneNumber, "phoneNumber", 40);
  const db = getFirestore();
  const target = await db.collection("users").doc(uid).get();
  if (!target.exists) throw new HttpsError("not-found", "User not found.");
  const current = target.data()!;
  const nextRole = data.role === undefined ? current.role : managedRole(data.role);
  if (uid === request.auth.uid && nextRole !== current.role) {
    throw new HttpsError("failed-precondition", "Administrators cannot change their own role.");
  }
  if (nextRole !== current.role) {
    await assertNotLastActiveAdmin(uid, current);
    const memberships = await activeMemberships(uid);
    if (memberships.docs.some((member) => member.data().projectRole !== nextRole)) {
      throw new HttpsError("failed-precondition", "Resolve incompatible project assignments before changing the role.");
    }
  }
  await target.ref.update({fullName, phoneNumber, role: nextRole, updatedAt: FieldValue.serverTimestamp()});
  if (nextRole !== current.role) {
    try {
      await getAuth().setCustomUserClaims(uid, {role: nextRole, isActive: current.isActive === true});
    } catch (claimError) {
      // Firestore is the authorization source for this app. Keep the completed
      // update usable if an optional claim refresh is temporarily unavailable.
      logger.error("Could not refresh managed-user claims", {uid, claimError});
    }
  }
  await auditAdminOperation(request.auth.uid, uid, nextRole === current.role ? "user_updated" : "role_changed", {role: nextRole});
  return {uid};
});

export const setManagedUserActive = onCall({region}, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Sign in first.");
  await activeAdmin(request.auth.uid);
  const data = request.data as Record<string, unknown>;
  const uid = requiredString(data.uid, "uid", 128);
  if (typeof data.isActive !== "boolean") throw new HttpsError("invalid-argument", "Invalid active state.");
  const isActive = data.isActive;
  if (uid === request.auth.uid && !isActive) throw new HttpsError("failed-precondition", "Administrators cannot deactivate themselves.");
  const db = getFirestore(); const target = await db.collection("users").doc(uid).get();
  if (!target.exists) throw new HttpsError("not-found", "User not found.");
  const current = target.data()!;
  if (!isActive) await assertNotLastActiveAdmin(uid, current);
  // Disable Auth first: should Firestore fail, authorization is still denied.
  await getAuth().updateUser(uid, {disabled: !isActive});
  if (!isActive) await getAuth().revokeRefreshTokens(uid);
  const batch = db.batch();
  batch.update(target.ref, {isActive, updatedAt: FieldValue.serverTimestamp()});
  if (!isActive) {
    // Preserve membership documents as history, but make them ineffective.
    // Reactivation intentionally does not restore assignments automatically.
    const memberships = await activeMemberships(uid);
    memberships.docs.forEach((membership) => batch.update(membership.ref, {
      isActive: false, deactivatedAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(),
    }));
    const devices = await target.ref.collection("devices").where("isActive", "==", true).get();
    devices.docs.forEach((device) => batch.update(device.ref, {isActive: false, invalidatedAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp()}));
  }
  await batch.commit();
  try {
    await getAuth().setCustomUserClaims(uid, {role: current.role, isActive});
  } catch (claimError) {
    logger.error("Could not refresh managed-user active claim", {uid, claimError});
  }
  await auditAdminOperation(request.auth.uid, uid, isActive ? "user_reactivated" : "user_deactivated", {
    assignmentsDeactivated: !isActive,
  });
  return {uid, isActive};
});

export const requestManagedUserPasswordReset = onCall({region}, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Sign in first.");
  await activeAdmin(request.auth.uid);
  const uid = requiredString((request.data as Record<string, unknown>).uid, "uid", 128);
  const target = await getFirestore().collection("users").doc(uid).get();
  if (!target.exists || target.data()?.isActive !== true) throw new HttpsError("failed-precondition", "The account is not active.");
  const email = managedEmail(target.data()?.email);
  await getAuth().generatePasswordResetLink(email);
  await auditAdminOperation(request.auth.uid, uid, "password_reset_requested", {delivery: "firebase_auth_email_from_app"});
  return {delivery: "firebase_auth_email_from_app"};
});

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
