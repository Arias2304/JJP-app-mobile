// ignore_for_file: curly_braces_in_flow_control_structures

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../users/domain/user_profile.dart';
import '../../notifications/data/notification_repository.dart';
import '../../notifications/data/notification_service.dart';
import '../../notifications/domain/app_notification.dart';
import '../domain/operational_task.dart';
import '../../project_timeline/data/project_timeline_repository.dart';
import '../../project_timeline/domain/project_timeline_event.dart';

class OperationalTaskPolicy {
  static bool canAssign(UserProfile actor, UserProfile assignee) {
    if (!actor.isActive || !assignee.isActive || actor.uid == assignee.uid)
      return false;
    return switch (actor.role) {
      UserRole.admin => [UserRole.manager, UserRole.supervisor, UserRole.worker]
          .contains(assignee.role),
      UserRole.manager =>
        [UserRole.supervisor, UserRole.worker].contains(assignee.role),
      UserRole.supervisor => assignee.role == UserRole.worker,
      _ => false,
    };
  }

  static bool canStart(OperationalTask task, UserProfile actor) =>
      task.assignedTo == actor.uid &&
      task.status == OperationalTaskStatus.pending;
  static bool canSubmit(OperationalTask task, UserProfile actor) =>
      task.assignedTo == actor.uid &&
      [
        OperationalTaskStatus.pending,
        OperationalTaskStatus.inProgress,
        OperationalTaskStatus.rejected
      ].contains(task.status);
  static bool canApprove(OperationalTask task, UserProfile actor) =>
      task.assignedBy == actor.uid &&
      task.status == OperationalTaskStatus.pendingReview;
  static bool canReject(OperationalTask task, UserProfile actor) =>
      canApprove(task, actor);
  static bool canCancel(OperationalTask task, UserProfile actor) =>
      task.assignedBy == actor.uid &&
      task.status != OperationalTaskStatus.approved &&
      task.status != OperationalTaskStatus.cancelled;
}

abstract interface class OperationalTaskRepository {
  Stream<List<OperationalTask>> watchAssignedToMe(String userId);
  Stream<List<OperationalTask>> watchAssignedByMe(String userId);
  Stream<List<OperationalTask>> watchPendingMyReview(String userId);
  Stream<OperationalTask?> watchById(String id);
  Stream<List<OperationalTaskHistoryEvent>> watchHistory(String taskId);
  Future<void> createOperationalTask(
      {required OperationalTaskDraft draft,
      required UserProfile actor,
      required UserProfile assignee});
  Future<void> startTask(
      {required OperationalTask task, required UserProfile actor});
  Future<void> submitForReview(
      {required OperationalTask task,
      required UserProfile actor,
      required String completionDescription,
      required List<XFile> photos,
      void Function(int, int)? onUploadProgress});
  Future<void> approveTask(
      {required OperationalTask task,
      required UserProfile actor,
      String? comment});
  Future<void> rejectTask(
      {required OperationalTask task,
      required UserProfile actor,
      required String comment});
  Future<void> cancelTask(
      {required OperationalTask task,
      required UserProfile actor,
      String? comment});
}

class FirestoreOperationalTaskRepository implements OperationalTaskRepository {
  FirestoreOperationalTaskRepository(this._firestore, this._storage);
  final FirebaseFirestore _firestore;
  final FirebaseStorage _storage;
  NotificationService get _notifications =>
      NotificationService(FirestoreNotificationRepository(_firestore));
  Future<void> _notifySafely(Future<void> notification) async {
    try { await notification; } catch (_) {}
  }
  CollectionReference<Map<String, dynamic>> get _tasks =>
      _firestore.collection('operational_tasks');
  ProjectTimelineRepository get _timeline => FirestoreProjectTimelineRepository(_firestore);

  @override
  Stream<List<OperationalTask>> watchAssignedToMe(String userId) => _tasks
      .where('assignedTo', isEqualTo: userId)
      .orderBy('createdAt', descending: true)
      .snapshots()
      .map((snapshot) =>
          snapshot.docs.map(OperationalTask.fromFirestore).toList());

  @override
  Stream<List<OperationalTask>> watchAssignedByMe(String userId) => _tasks
      .where('assignedBy', isEqualTo: userId)
      .orderBy('createdAt', descending: true)
      .snapshots()
      .map((snapshot) =>
          snapshot.docs.map(OperationalTask.fromFirestore).toList());

  @override
  Stream<List<OperationalTask>> watchPendingMyReview(String userId) => _tasks
      .where('assignedBy', isEqualTo: userId)
      .where('status', isEqualTo: OperationalTaskStatus.pendingReview.value)
      .orderBy('createdAt', descending: true)
      .snapshots()
      .map((snapshot) =>
          snapshot.docs.map(OperationalTask.fromFirestore).toList());

  @override
  Stream<OperationalTask?> watchById(String id) => _tasks
      .doc(id)
      .snapshots()
      .map((doc) => doc.exists ? OperationalTask.fromFirestore(doc) : null);

  @override
  Stream<List<OperationalTaskHistoryEvent>> watchHistory(String taskId) =>
      _tasks
          .doc(taskId)
          .collection('history')
          .orderBy('createdAt', descending: true)
          .snapshots()
          .map((snapshot) => snapshot.docs
              .map(OperationalTaskHistoryEvent.fromFirestore)
              .toList());

  Future<void> _ensureProjectMembership(String projectId, String uid) async {
    final member = await _firestore
        .collection('project_members')
        .doc('${projectId}_$uid')
        .get();
    if (!member.exists || member.data()?['isActive'] != true) {
      throw StateError(
          'El responsable debe estar vinculado activamente a la obra.');
    }
  }

  Future<void> _ensureAssignee(OperationalTaskDraft draft, UserProfile actor,
      UserProfile assignee) async {
    final error = draft.validate();
    if (error != null) throw ArgumentError(error);
    if (!OperationalTaskPolicy.canAssign(actor, assignee)) {
      throw StateError(
          'No tienes permiso para asignar esta tarea a ese usuario.');
    }
    if (draft.assignedTo != assignee.uid ||
        draft.assignedToRole != assignee.role) {
      throw StateError('El responsable seleccionado no es válido.');
    }
    if (draft.projectId != null && draft.projectId!.isNotEmpty) {
      await _ensureProjectMembership(draft.projectId!, assignee.uid);
    }
  }

  Map<String, dynamic> _history(
          UserProfile actor, OperationalTaskHistoryAction action,
          [String? comment]) =>
      {
        'action': action.value,
        'userId': actor.uid,
        'userRole': actor.role!.value,
        'comment': comment?.trim().isEmpty ?? true ? null : comment!.trim(),
        'createdAt': FieldValue.serverTimestamp(),
      };

  @override
  Future<void> createOperationalTask(
      {required OperationalTaskDraft draft,
      required UserProfile actor,
      required UserProfile assignee}) async {
    if (actor.role == null || assignee.role == null)
      throw StateError('El usuario no tiene un rol válido.');
    await _ensureAssignee(draft, actor, assignee);
    final ref = _tasks.doc();
    final batch = _firestore.batch();
    batch.set(ref, {
      'title': draft.title.trim(),
      'description': draft.description.trim(),
      'assignedBy': actor.uid,
      'assignedByRole': actor.role!.value,
      'assignedTo': assignee.uid,
      'assignedToRole': assignee.role!.value,
      'projectId': draft.projectId?.isEmpty ?? true ? null : draft.projectId,
      'priority': draft.priority.value,
      'status': OperationalTaskStatus.pending.value,
      'scheduledStart': draft.scheduledStart == null
          ? null
          : Timestamp.fromDate(draft.scheduledStart!),
      'scheduledEnd': draft.scheduledEnd == null
          ? null
          : Timestamp.fromDate(draft.scheduledEnd!),
      'dueDate':
          draft.dueDate == null ? null : Timestamp.fromDate(draft.dueDate!),
      'requiresEvidence': draft.requiresEvidence,
      'evidence': const [],
      'completionDescription': null,
      'submittedAt': null,
      'reviewedBy': null,
      'reviewedAt': null,
      'reviewComment': null,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    batch.set(ref.collection('history').doc(),
        _history(actor, OperationalTaskHistoryAction.created));
    await batch.commit();
    // La tarea ya quedó creada: si la bitácora falla no se debe mostrar un
    // error (el usuario la volvería a crear y quedaría duplicada).
    await _notifySafely(_recordProjectEvent(
      projectId: draft.projectId, type: ProjectTimelineEventType.operationalTaskCreated,
      title: 'Tarea operativa creada', description: '${actor.fullName} asignó la tarea operativa ${draft.title.trim()}.',
      taskId: ref.id, taskTitle: draft.title.trim(), actor: actor,
    ));
    await _notifySafely(_notifications.notifyOperationalTask(
      recipientId: assignee.uid,
      taskId: ref.id,
      title: 'Nueva tarea operativa',
      message: '${actor.fullName} te asignó: ${draft.title.trim()}.',
      type: NotificationType.operationalTaskAssigned,
      projectId: draft.projectId,
    ));
  }

  Future<void> _transition(
      {required OperationalTask task,
      required UserProfile actor,
      required OperationalTaskStatus next,
      required OperationalTaskHistoryAction action,
      String? comment,
      Map<String, dynamic> extra = const {}}) async {
    await _firestore.runTransaction((transaction) async {
      final ref = _tasks.doc(task.id);
      final snapshot = await transaction.get(ref);
      if (!snapshot.exists) throw StateError('La tarea ya no existe.');
      final current = OperationalTask.fromFirestore(snapshot);
      final allowed = switch (action) {
        OperationalTaskHistoryAction.started =>
          OperationalTaskPolicy.canStart(current, actor),
        OperationalTaskHistoryAction.submitted ||
        OperationalTaskHistoryAction.resubmitted =>
          OperationalTaskPolicy.canSubmit(current, actor),
        OperationalTaskHistoryAction.approved =>
          OperationalTaskPolicy.canApprove(current, actor),
        OperationalTaskHistoryAction.rejected =>
          OperationalTaskPolicy.canReject(current, actor),
        OperationalTaskHistoryAction.cancelled =>
          OperationalTaskPolicy.canCancel(current, actor),
        _ => false,
      };
      if (!allowed)
        throw StateError(
            'La tarea cambió o no tienes permiso para esta acción.');
      transaction.update(ref, {
        'status': next.value,
        'updatedAt': FieldValue.serverTimestamp(),
        ...extra
      });
      transaction.set(
          ref.collection('history').doc(), _history(actor, action, comment));
    });
  }

  @override
  Future<void> startTask(
          {required OperationalTask task, required UserProfile actor}) =>
      _transition(
          task: task,
          actor: actor,
          next: OperationalTaskStatus.inProgress,
          action: OperationalTaskHistoryAction.started);

  Future<List<OperationalTaskEvidence>> _uploadPhotos(
      {required OperationalTask task,
      required UserProfile actor,
      required List<XFile> photos,
      void Function(int, int)? onProgress}) async {
    if (photos.length > 5)
      throw ArgumentError('Solo puedes adjuntar hasta 5 fotografías.');
    final uploaded = <OperationalTaskEvidence>[];
    try {
      for (var index = 0; index < photos.length; index++) {
        final file = photos[index];
        final extension = file.name.split('.').last.toLowerCase();
        final contentType = switch (extension) {
          'jpg' || 'jpeg' => 'image/jpeg',
          'png' => 'image/png',
          'webp' => 'image/webp',
          _ => null
        };
        if (contentType == null)
          throw ArgumentError('Solo se permiten imágenes JPG, PNG o WEBP.');
        final bytes = await file.readAsBytes();
        if (bytes.length > 10 * 1024 * 1024)
          throw ArgumentError('Cada fotografía puede pesar máximo 10 MB.');
        final name =
            'evidence_${DateTime.now().microsecondsSinceEpoch}_$index.${contentType == 'image/jpeg' ? 'jpg' : extension}';
        final path = 'operational_tasks/${task.id}/evidence/$name';
        final ref = _storage.ref(path);
        await ref.putData(
            bytes,
            SettableMetadata(
                contentType: contentType,
                customMetadata: {'createdBy': actor.uid}));
        uploaded.add(OperationalTaskEvidence(
            url: await ref.getDownloadURL(),
            storagePath: path,
            fileName: name,
            uploadedBy: actor.uid));
        onProgress?.call(index + 1, photos.length);
      }
      return uploaded;
    } catch (_) {
      for (final item in uploaded) {
        try {
          await _storage.ref(item.storagePath).delete();
        } catch (_) {}
      }
      rethrow;
    }
  }

  @override
  Future<void> submitForReview(
      {required OperationalTask task,
      required UserProfile actor,
      required String completionDescription,
      required List<XFile> photos,
      void Function(int, int)? onUploadProgress}) async {
    if (!OperationalTaskPolicy.canSubmit(task, actor))
      throw StateError('No tienes permiso para enviar esta tarea.');
    if (completionDescription.trim().isEmpty)
      throw ArgumentError('Describe el cumplimiento de la tarea.');
    if (task.requiresEvidence && task.evidence.isEmpty && photos.isEmpty)
      throw ArgumentError(
          'Debes adjuntar al menos una fotografía como evidencia.');
    final uploaded = await _uploadPhotos(
        task: task, actor: actor, photos: photos, onProgress: onUploadProgress);
    final allEvidence = [...task.evidence, ...uploaded];
    try {
      await _transition(
        task: task,
        actor: actor,
        next: OperationalTaskStatus.pendingReview,
        action: task.status == OperationalTaskStatus.rejected
            ? OperationalTaskHistoryAction.resubmitted
            : OperationalTaskHistoryAction.submitted,
        extra: {
          'completionDescription': completionDescription.trim(),
          'evidence': allEvidence.map((item) => item.toMap()).toList(),
          'submittedAt': FieldValue.serverTimestamp(),
          'reviewedBy': null,
          'reviewedAt': null,
          'reviewComment': null
        },
      );
      await _recordProjectEvent(
        projectId: task.projectId, type: ProjectTimelineEventType.operationalTaskSubmitted,
        title: 'Tarea operativa enviada', description: '${actor.fullName} envió la tarea operativa ${task.title} para revisión.',
        taskId: task.id, taskTitle: task.title, actor: actor,
      );
      await _notifySafely(_notifications.notifyOperationalTask(
        recipientId: task.assignedBy,
        taskId: task.id,
        title: 'Tarea pendiente de revisión',
        message: '${actor.fullName} envió: ${task.title}.',
        type: NotificationType.operationalTaskSubmitted,
        projectId: task.projectId,
      ));
    } catch (_) {
      for (final item in uploaded) {
        try {
          await _storage.ref(item.storagePath).delete();
        } catch (_) {}
      }
      rethrow;
    }
  }

  @override
  Future<void> approveTask(
      {required OperationalTask task,
      required UserProfile actor,
      String? comment}) async {
    await _transition(
          task: task,
          actor: actor,
          next: OperationalTaskStatus.approved,
          action: OperationalTaskHistoryAction.approved,
          comment: comment,
          extra: {
            'reviewedBy': actor.uid,
            'reviewedAt': FieldValue.serverTimestamp(),
            'reviewComment':
                comment?.trim().isEmpty ?? true ? null : comment!.trim()
          });
    await _recordProjectEvent(
      projectId: task.projectId, type: ProjectTimelineEventType.operationalTaskApproved,
      title: 'Tarea operativa aprobada', description: '${actor.fullName} aprobó la tarea operativa ${task.title}.',
      taskId: task.id, taskTitle: task.title, actor: actor,
    );
    await _notifySafely(_notifications.notifyOperationalTask(
      recipientId: task.assignedTo,
      taskId: task.id,
      title: 'Tarea operativa aprobada',
      message: 'Tu tarea "${task.title}" fue aprobada.',
      type: NotificationType.operationalTaskApproved,
      projectId: task.projectId,
    ));
  }

  @override
  Future<void> rejectTask(
      {required OperationalTask task,
      required UserProfile actor,
      required String comment}) async {
    if (comment.trim().isEmpty)
      throw ArgumentError('Indica el motivo del rechazo.');
    await _transition(
      task: task, actor: actor, next: OperationalTaskStatus.rejected,
      action: OperationalTaskHistoryAction.rejected, comment: comment,
      extra: {'reviewedBy': actor.uid, 'reviewedAt': FieldValue.serverTimestamp(),
        'reviewComment': comment.trim()},
    );
    await _recordProjectEvent(
      projectId: task.projectId, type: ProjectTimelineEventType.operationalTaskRejected,
      title: 'Tarea operativa rechazada', description: '${actor.fullName} rechazó la tarea operativa ${task.title}.',
      taskId: task.id, taskTitle: task.title, actor: actor,
    );
    await _notifySafely(_notifications.notifyOperationalTask(
      recipientId: task.assignedTo, taskId: task.id,
      title: 'Tarea operativa rechazada',
      message: 'La tarea fue rechazada: ${comment.trim()}',
      type: NotificationType.operationalTaskRejected, projectId: task.projectId,
    ));
  }

  @override
  Future<void> cancelTask(
          {required OperationalTask task,
          required UserProfile actor,
          String? comment}) =>
      _transition(
          task: task,
          actor: actor,
          next: OperationalTaskStatus.cancelled,
          action: OperationalTaskHistoryAction.cancelled,
          comment: comment);

  Future<void> _recordProjectEvent({
    required String? projectId, required ProjectTimelineEventType type,
    required String title, required String description, required String taskId,
    required String taskTitle, required UserProfile actor,
  }) async {
    if (projectId == null || projectId.isEmpty) return;
    await _timeline.recordEvent(ProjectTimelineEventDraft(
      projectId: projectId, type: type, title: title, description: description,
      entityType: TimelineEntityType.operationalTask, entityId: taskId,
      metadata: {'taskTitle': taskTitle},
      idempotencyKey: '${type.value}_$taskId',
    ), actor);
  }
}

final operationalTaskRepositoryProvider = Provider<OperationalTaskRepository>(
    (_) => FirestoreOperationalTaskRepository(
        FirebaseFirestore.instance, FirebaseStorage.instance));
