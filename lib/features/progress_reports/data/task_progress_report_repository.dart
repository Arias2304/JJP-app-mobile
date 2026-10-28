import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../projects/domain/project_task.dart';
import '../../projects/domain/project_progress.dart';
import '../../projects/domain/task_objective.dart';
import '../../projects/domain/internal_progress.dart';
import '../../projects/data/progress_calculation_service.dart';
import '../../users/domain/user_profile.dart';
import '../../notifications/data/notification_repository.dart';
import '../../notifications/data/notification_service.dart';
import '../../notifications/domain/app_notification.dart';
import '../domain/task_progress_report.dart';
import 'progress_photo_storage_service.dart';
import '../../project_timeline/data/project_timeline_repository.dart';
import '../../project_timeline/domain/project_timeline_event.dart';

abstract interface class TaskProgressReportRepository {
  Stream<List<TaskProgressReport>> watchForTask(
      String taskId, String projectId, UserProfile actor);
  Stream<List<TaskProgressReport>> watchForWorker(String workerId);
  Stream<TaskProgressReport?> watchById(String id);
  Stream<List<TaskProgressReport>> watchPendingForReview(
      String projectId, UserRole role);
  Stream<List<TaskProgressReport>> watchApprovedForProject(String projectId);
  Future<void> approveReport({
    required String reportId,
    required UserProfile actor,
    num? newObjectiveProgress,
    String? reviewComment,
  });
  Future<void> rejectReport({
    required String reportId,
    required UserProfile actor,
    required String reviewComment,
  });
  Future<void> createReport({
    required ProjectTask task,
    required UserProfile actor,
    required String description,
    required DateTime workDate,
    required String objectiveId,
    required List<XFile> photos,
    void Function(int completed, int total)? onUploadProgress,
  });
}

class FirestoreTaskProgressReportRepository
    implements TaskProgressReportRepository {
  FirestoreTaskProgressReportRepository(this._firestore, this._photos);
  final FirebaseFirestore _firestore;
  final ProgressPhotoStorageService _photos;

  CollectionReference<Map<String, dynamic>> get _reports =>
      _firestore.collection('task_progress_reports');
  CollectionReference<Map<String, dynamic>> get _objectives =>
      _firestore.collection('task_objectives');
  CollectionReference<Map<String, dynamic>> get _tasks =>
      _firestore.collection('tasks');
  CollectionReference<Map<String, dynamic>> get _projects =>
      _firestore.collection('projects');
  CollectionReference<Map<String, dynamic>> get _activity =>
      _firestore.collection('task_activity_events');
  NotificationService get _notifications =>
      NotificationService(FirestoreNotificationRepository(_firestore));
  ProjectTimelineRepository get _timeline => FirestoreProjectTimelineRepository(_firestore);

  Future<void> _notifySafely(Future<void> notification) async {
    try { await notification; } catch (_) {}
  }

  @override
  Stream<List<TaskProgressReport>> watchForTask(
      String taskId, String projectId, UserProfile actor) {
    Query<Map<String, dynamic>> query = _reports
        .where('taskId', isEqualTo: taskId)
        .where('projectId', isEqualTo: projectId);
    if (actor.role == UserRole.worker) {
      query = query.where('createdBy', isEqualTo: actor.uid);
    }
    return query.orderBy('createdAt', descending: true).snapshots().map(
        (snapshot) =>
            snapshot.docs.map(TaskProgressReport.fromFirestore).toList());
  }

  @override
  Stream<List<TaskProgressReport>> watchForWorker(String workerId) => _reports
      .where('createdBy', isEqualTo: workerId)
      .orderBy('createdAt', descending: true)
      .snapshots()
      .map((snapshot) =>
          snapshot.docs.map(TaskProgressReport.fromFirestore).toList());

  @override
  Stream<TaskProgressReport?> watchById(String id) =>
      _reports.doc(id).snapshots().map((document) =>
          document.exists ? TaskProgressReport.fromFirestore(document) : null);

  @override
  Stream<List<TaskProgressReport>> watchPendingForReview(
          String projectId, UserRole role) =>
      _reports
          .where('projectId', isEqualTo: projectId)
          .where('status', isEqualTo: _pendingStatusFor(role))
          .orderBy('createdAt', descending: true)
          .snapshots()
          .map((snapshot) =>
              snapshot.docs.map(TaskProgressReport.fromFirestore).toList());

  @override
  Stream<List<TaskProgressReport>> watchApprovedForProject(String projectId) =>
      _reports
          .where('projectId', isEqualTo: projectId)
          .where('status', isEqualTo: TaskProgressReportStatus.approved.value)
          .orderBy('createdAt', descending: true)
          .snapshots()
          .map((snapshot) => snapshot.docs
              .map(TaskProgressReport.fromFirestore)
              .toList());

  String _pendingStatusFor(UserRole role) => switch (role) {
        UserRole.supervisor => TaskProgressReportStatus.pendingSupervisor.value,
        UserRole.manager => TaskProgressReportStatus.pendingManager.value,
        UserRole.admin => TaskProgressReportStatus.pendingAdmin.value,
        _ => throw StateError('No tienes permiso para revisar avances.'),
      };

  String _returnRoleFor(UserRole role) => switch (role) {
        UserRole.supervisor => UserRole.worker.value,
        UserRole.manager => UserRole.supervisor.value,
        UserRole.admin => UserRole.manager.value,
        _ => throw StateError('No tienes permiso para revisar avances.'),
      };

  TaskProgressReportStatus _nextStatusFor(UserRole role) => switch (role) {
        UserRole.supervisor => TaskProgressReportStatus.pendingManager,
        UserRole.manager => TaskProgressReportStatus.pendingAdmin,
        UserRole.admin => TaskProgressReportStatus.approved,
        _ => throw StateError('No tienes permiso para revisar avances.'),
      };

  void _validateReviewer(UserProfile actor, Map<String, dynamic> project) {
    if (!actor.isActive || actor.role == null) {
      throw StateError('No tienes permiso para revisar avances.');
    }
    final assigned = switch (actor.role!) {
      UserRole.admin => true,
      UserRole.supervisor => project['supervisorId'] == actor.uid,
      UserRole.manager => project['managerId'] == actor.uid,
      _ => false,
    };
    if (!assigned) {
      throw StateError('No tienes permiso para revisar avances de esta obra.');
    }
  }

  Future<void> _ensureReviewer(UserProfile actor, String projectId) async {
    final project = await _projects.doc(projectId).get();
    if (!project.exists) throw StateError('La obra ya no existe.');
    _validateReviewer(actor, project.data()!);
  }

  Future<List<TaskObjective>> _objectivesForTask(String taskId) async =>
      (await _objectives.where('taskId', isEqualTo: taskId).get())
          .docs
          .map(TaskObjective.fromFirestore)
          .toList();

  @override
  Future<void> approveReport({
    required String reportId,
    required UserProfile actor,
    num? newObjectiveProgress,
    String? reviewComment,
  }) async {
    final reportSnapshot = await _reports.doc(reportId).get();
    if (!reportSnapshot.exists) throw StateError('El reporte ya no existe.');
    final initialReport = TaskProgressReport.fromFirestore(reportSnapshot);
    final projectSnapshot = await _projects.doc(initialReport.projectId).get();
    await _ensureReviewer(actor, initialReport.projectId);
    final initialObjectives = await _objectivesForTask(initialReport.taskId);
    await _firestore.runTransaction((transaction) async {
      final reportDoc = await transaction.get(_reports.doc(reportId));
      if (!reportDoc.exists) throw StateError('El reporte ya no existe.');
      final report = TaskProgressReport.fromFirestore(reportDoc);
      final reviewerProject = await transaction.get(_projects.doc(report.projectId));
      if (!reviewerProject.exists) throw StateError('La obra ya no existe.');
      _validateReviewer(actor, reviewerProject.data()!);
      if (actor.role == null || report.status.value != _pendingStatusFor(actor.role!)) {
        throw StateError('Este reporte ya fue revisado o no te corresponde.');
      }
      if (actor.role != UserRole.admin) {
        transaction.update(reportDoc.reference, {
          'status': _nextStatusFor(actor.role!).value,
          'approvalHistory.${actor.role!.value}': {
            'role': actor.role!.value,
            'userId': actor.uid,
            'action': 'approved',
            'comment': reviewComment?.trim().isEmpty ?? true ? null : reviewComment!.trim(),
            'createdAt': FieldValue.serverTimestamp(),
          },
          'appliedObjectiveProgress': null,
          'updatedAt': FieldValue.serverTimestamp(),
        });
        return;
      }
      final objectiveDoc =
          await transaction.get(_objectives.doc(report.objectiveId));
      final taskDoc = await transaction.get(_tasks.doc(report.taskId));
      final projectDoc = await transaction.get(_projects.doc(report.projectId));
      if (!taskDoc.exists || !projectDoc.exists) {
        throw StateError('La obra, tarea u objetivo relacionado ya no existe.');
      }
      final task = ProjectTask.fromFirestore(taskDoc);
      if (task.status == TaskStatus.cancelled ||
          task.status == TaskStatus.completed) {
        throw StateError(
            'No puedes revisar un avance de una tarea finalizada o cancelada.');
      }
      // New hierarchy reports use the task's project objective ID. They apply
      // one absolute task percentage only after the admin decision; legacy
      // reports below continue to update task_objectives unchanged.
      if (task.activityId != null) {
        if (task.objectiveId != report.objectiveId ||
            task.projectId != report.projectId) {
          throw StateError('El reporte no corresponde a la tarea indicada.');
        }
        final validation = TaskProgressReviewValidation.approve(
            newProgress: newObjectiveProgress,
            currentProgress: task.progressPercentage);
        if (validation != null) throw ArgumentError(validation);
        final nextProgress = newObjectiveProgress!.clamp(0, 100);
        final nextStatus = InternalProgressCalculation.taskStatus(nextProgress);
        transaction.update(taskDoc.reference, {
          'progressPercentage': nextProgress,
          'status': nextStatus.value,
          'completedBy': nextStatus == TaskStatus.completed ? actor.uid : null,
          'completedAt': nextStatus == TaskStatus.completed
              ? FieldValue.serverTimestamp() : null,
          'updatedAt': FieldValue.serverTimestamp(),
        });
        await ProgressCalculationService(_firestore)
            .recalculateHierarchyFromTaskInTransaction(transaction, task.id,
                updatedTaskProgress: nextProgress);
        transaction.update(reportDoc.reference, {
          'status': TaskProgressReportStatus.approved.value,
          'approvalHistory.admin': {
            'role': UserRole.admin.value, 'userId': actor.uid, 'action': 'approved',
            'comment': reviewComment?.trim().isEmpty ?? true ? null : reviewComment!.trim(),
            'createdAt': FieldValue.serverTimestamp(),
          },
          'appliedObjectiveProgress': nextProgress,
          'progressApplied': true,
          'progressAppliedAt': FieldValue.serverTimestamp(),
          'progressAppliedBy': actor.uid,
          'updatedAt': FieldValue.serverTimestamp(),
        });
        return;
      }
      if (!objectiveDoc.exists) {
        throw StateError('El objetivo legado relacionado ya no existe.');
      }
      final objective = TaskObjective.fromFirestore(objectiveDoc);
      if (objective.taskId != task.id ||
          objective.projectId != report.projectId ||
          task.projectId != report.projectId) {
        throw StateError(
            'El reporte no corresponde a la tarea u objetivo indicado.');
      }
      final validation = TaskProgressReviewValidation.approve(
        newProgress: newObjectiveProgress,
        currentProgress: objective.progressPercentage,
      );
      if (validation != null) throw ArgumentError(validation);
      // Read every objective inside the transaction. The task document also
      // serializes changes from objective administration, while these reads
      // make the weighted aggregate itself part of the transaction snapshot.
      final currentObjectives = <TaskObjective>[];
      for (final initial in initialObjectives) {
        final snapshot = await transaction.get(_objectives.doc(initial.id));
        if (!snapshot.exists) {
          throw StateError('Un objetivo de la tarea ya no existe.');
        }
        currentObjectives.add(TaskObjective.fromFirestore(snapshot));
      }
      if (currentObjectives.length != task.objectivesCount) {
        throw StateError(
            'Los objetivos de la tarea cambiaron. Actualiza e intÃ©ntalo nuevamente.');
      }
      final normalizedProgress = newObjectiveProgress!.clamp(0, 100);
      final objectiveStatus =
          TaskObjectiveCalculation.deriveStatus(normalizedProgress);
      final updatedObjective = TaskObjective(
        id: objective.id,
        projectId: objective.projectId,
        taskId: objective.taskId,
        title: objective.title,
        description: objective.description,
        weight: objective.weight,
        progressPercentage: normalizedProgress,
        status: objectiveStatus,
        order: objective.order,
        createdBy: objective.createdBy,
        createdAt: objective.createdAt,
        updatedAt: objective.updatedAt,
        completedBy:
            objectiveStatus == TaskObjectiveStatus.completed ? actor.uid : null,
      );
      final objectives = currentObjectives
          .map((item) => item.id == objective.id ? updatedObjective : item)
          .toList();
      if (!currentObjectives.any((item) => item.id == objective.id)) {
        throw StateError('El objetivo ya no existe.');
      }
      final taskProgress =
          TaskObjectiveCalculation.calculateTaskProgress(objectives);
      final completed = taskProgress == 100 &&
          TaskObjectiveCalculation.hasValidSavedConfiguration(objectives);
      final taskStatus = completed
          ? TaskStatus.completed
          : taskProgress > 0
              ? TaskStatus.inProgress
              : TaskStatus.pending;
      transaction.update(objectiveDoc.reference, {
        'progressPercentage': normalizedProgress,
        'status': objectiveStatus.value,
        'completedBy':
            objectiveStatus == TaskObjectiveStatus.completed ? actor.uid : null,
        'completedAt': objectiveStatus == TaskObjectiveStatus.completed
            ? FieldValue.serverTimestamp()
            : null,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      transaction.update(taskDoc.reference, {
        'progressPercentage': taskProgress,
        'status': taskStatus.value,
        'completedBy': completed ? actor.uid : null,
        'completedAt': completed ? FieldValue.serverTimestamp() : null,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      // Project progress in this app is the completed-task aggregate. Keep it
      // in sync only when this approval closes a task; it is not recalculated
      // from partial objective percentages in this HU.
      if (completed && task.status != TaskStatus.completed) {
        final projectData = projectDoc.data()!;
        final totalTasks = projectData['totalTasks'] as int? ?? 0;
        final completedTasks = projectData['completedTasks'] as int? ?? 0;
        final nextCompletedTasks = completedTasks + 1;
        transaction.update(projectDoc.reference, {
          'completedTasks': nextCompletedTasks,
          'progressPercentage': ProjectProgress.percentage(
              completed: nextCompletedTasks, total: totalTasks),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
      transaction.update(reportDoc.reference, {
        'status': _nextStatusFor(actor.role!).value,
        'approvalHistory.${actor.role!.value}': {
          'role': actor.role!.value,
          'userId': actor.uid,
          'action': 'approved',
          'comment': reviewComment?.trim().isEmpty ?? true ? null : reviewComment!.trim(),
          'createdAt': FieldValue.serverTimestamp(),
        },
        'appliedObjectiveProgress': normalizedProgress,
        'progressApplied': true,
        'progressAppliedAt': FieldValue.serverTimestamp(),
        'progressAppliedBy': actor.uid,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      transaction.set(_activity.doc(), {
        'projectId': report.projectId,
        'taskId': report.taskId,
        'kind': 'report_approved',
        'actorId': actor.uid,
        'actorName': actor.fullName,
        'actorRole': actor.role!.label,
        'message': reviewComment?.trim() ?? '',
        'objectiveId': objective.id,
        'objectiveTitle': objective.title,
        'reportId': report.id,
        'photos': report.photos.map((photo) => photo.url).toList(),
        'objectiveBefore': objective.progressPercentage,
        'objectiveAfter': normalizedProgress,
        'taskBefore': task.progressPercentage,
        'taskAfter': taskProgress,
        'createdAt': FieldValue.serverTimestamp(),
      });
    });
    final approvalType = switch (actor.role) {
      UserRole.supervisor => ProjectTimelineEventType.progressApprovedSupervisor,
      UserRole.manager => ProjectTimelineEventType.progressApprovedManager,
      UserRole.admin => ProjectTimelineEventType.progressApprovedAdmin,
      _ => throw StateError('No tienes permiso para revisar avances.'),
    };
    await _timeline.recordEvent(ProjectTimelineEventDraft(
      projectId: initialReport.projectId, type: approvalType,
      title: 'Avance aprobado', description: '${actor.fullName} aprobó un avance.',
      entityType: TimelineEntityType.progressReport, entityId: initialReport.id,
      metadata: {'taskId': initialReport.taskId},
      idempotencyKey: 'progress_approved_${initialReport.id}_${actor.role!.value}',
    ), actor);
    // Hierarchical metrics are updated only by the final administrative
    // approval. Record one human-facing project value, never every internal
    // task/activity/objective recalculation.
    if (actor.role == UserRole.admin) {
      final metrics = await _firestore
          .collection('project_internal_metrics')
          .doc(initialReport.projectId)
          .get();
      final percentage = metrics.data()?['internalProgressPercentage'];
      if (percentage is num) {
        await _timeline.recordEvent(ProjectTimelineEventDraft(
          projectId: initialReport.projectId,
          type: ProjectTimelineEventType.internalProgressUpdated,
          title: 'Progreso interno actualizado',
          description: 'El progreso interno de la obra se actualizó al ${percentage.round()}%.',
          entityType: TimelineEntityType.project,
          entityId: initialReport.projectId,
          metadata: {'internalProgressPercentage': percentage},
          idempotencyKey: 'internal_progress_${initialReport.id}',
        ), actor);
      }
    }
    final project = projectSnapshot.data() ?? const <String, dynamic>{};
    final recipient = switch (actor.role) {
      UserRole.supervisor => project['managerId'] as String? ?? '',
      // The project creator is the explicit administrative fallback in this
      // data model; there is no per-project admin assignee.
      UserRole.manager => project['createdBy'] as String? ?? '',
      UserRole.admin => initialReport.createdBy,
      _ => '',
    };
    if (recipient.isNotEmpty) {
      final type = actor.role == UserRole.supervisor
          ? NotificationType.progressPendingManager
          : actor.role == UserRole.manager
              ? NotificationType.progressPendingAdmin
              : NotificationType.taskProgressApproved;
      await _notifySafely(_notifications.notify(
        recipientId: recipient,
        type: type,
        title: actor.role == UserRole.admin
            ? 'Tu avance fue aprobado'
            : 'Avance pendiente de tu aprobación',
        message: actor.role == UserRole.admin
            ? 'Tu avance fue aprobado.'
            : '${actor.fullName} aprobó un avance para revisión.',
        entityType: NotificationEntityType.taskProgressReport,
        entityId: initialReport.id,
        projectId: initialReport.projectId,
        metadata: {'taskId': initialReport.taskId},
      ));
    }
  }

  @override
  Future<void> rejectReport({
    required String reportId,
    required UserProfile actor,
    required String reviewComment,
  }) async {
    final validation = TaskProgressReviewValidation.reject(reviewComment);
    if (validation != null) throw ArgumentError(validation);
    final snapshot = await _reports.doc(reportId).get();
    if (!snapshot.exists) throw StateError('El reporte ya no existe.');
    final initialReport = TaskProgressReport.fromFirestore(snapshot);
    final projectSnapshot = await _projects.doc(initialReport.projectId).get();
    await _ensureReviewer(actor, initialReport.projectId);
    await _firestore.runTransaction((transaction) async {
      final reportDoc = await transaction.get(_reports.doc(reportId));
      if (!reportDoc.exists) throw StateError('El reporte ya no existe.');
      final report = TaskProgressReport.fromFirestore(reportDoc);
      final reviewerProject = await transaction.get(_projects.doc(report.projectId));
      if (!reviewerProject.exists) throw StateError('La obra ya no existe.');
      _validateReviewer(actor, reviewerProject.data()!);
      if (actor.role == null || report.status.value != _pendingStatusFor(actor.role!)) {
        throw StateError('Este reporte ya fue revisado o no te corresponde.');
      }
      transaction.update(reportDoc.reference, {
        'status': TaskProgressReportStatus.rejected.value,
        'approvalHistory.${actor.role!.value}': {
          'role': actor.role!.value,
          'userId': actor.uid,
          'action': 'rejected',
          'comment': reviewComment.trim(),
          'createdAt': FieldValue.serverTimestamp(),
        },
        'rejectedByRole': actor.role!.value,
        'rejectedBy': actor.uid,
        'rejectedAt': FieldValue.serverTimestamp(),
        'rejectionComment': reviewComment.trim(),
        'returnToRole': _returnRoleFor(actor.role!),
        'appliedObjectiveProgress': null,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      transaction.set(_activity.doc(), {
        'projectId': report.projectId,
        'taskId': report.taskId,
        'kind': 'report_rejected',
        'actorId': actor.uid,
        'actorName': actor.fullName,
        'actorRole': actor.role!.label,
        'message': reviewComment.trim(),
        'objectiveId': report.objectiveId,
        'reportId': report.id,
        'photos': report.photos.map((photo) => photo.url).toList(),
        'createdAt': FieldValue.serverTimestamp(),
      });
    });
    await _timeline.recordEvent(ProjectTimelineEventDraft(
      projectId: initialReport.projectId, type: ProjectTimelineEventType.progressRejected,
      title: 'Avance rechazado', description: '${actor.fullName} rechazó un avance.',
      entityType: TimelineEntityType.progressReport, entityId: initialReport.id,
      metadata: {'taskId': initialReport.taskId, 'reviewLevel': actor.role?.value},
      idempotencyKey: 'progress_rejected_${initialReport.id}_${actor.role!.value}',
    ), actor);
    final project = projectSnapshot.data() ?? const <String, dynamic>{};
    final recipient = switch (actor.role) {
      UserRole.supervisor => initialReport.createdBy,
      UserRole.manager => project['supervisorId'] as String? ?? '',
      UserRole.admin => project['managerId'] as String? ?? '',
      _ => '',
    };
    if (recipient.isNotEmpty) {
      await _notifySafely(_notifications.notify(
        recipientId: recipient,
        type: NotificationType.taskProgressRejected,
        title: 'Avance rechazado',
        message: 'El avance fue rechazado: ${reviewComment.trim()}',
        entityType: NotificationEntityType.taskProgressReport,
        entityId: initialReport.id,
        projectId: initialReport.projectId,
        metadata: {'taskId': initialReport.taskId},
      ));
    }
  }

  @override
  Future<void> createReport({
    required ProjectTask task,
    required UserProfile actor,
    required String description,
    required DateTime workDate,
    required String objectiveId,
    required List<XFile> photos,
    void Function(int completed, int total)? onUploadProgress,
  }) async {
    final validation = TaskProgressReportValidation.validate(
      description: description,
      workDate: workDate,
      photoCount: photos.length,
      objectiveId: objectiveId,
    );
    if (validation != null) throw ArgumentError(validation);
    final taskDoc = await _firestore.collection('tasks').doc(task.id).get();
    if (!taskDoc.exists) throw StateError('La tarea ya no está disponible.');
    final currentTask = ProjectTask.fromFirestore(taskDoc);
    if (currentTask.projectId != task.projectId) {
      throw StateError(
          'No tienes permiso para registrar avances en esta tarea.');
    }
    final membership = await _firestore
        .collection('project_members')
        .doc('${currentTask.projectId}_${actor.uid}')
        .get();
    final memberData = membership.data();
    final permission = TaskProgressReportPermission.validate(
      actor: actor,
      task: currentTask,
      isActiveProjectMember: membership.exists &&
          memberData?['isActive'] == true &&
          memberData?['projectRole'] == 'worker',
    );
    if (permission != null) throw StateError(permission);
    if (currentTask.activityId != null) {
      if (currentTask.objectiveId != objectiveId) {
        throw StateError('El reporte no corresponde al objetivo de la tarea.');
      }
    } else {
      final objectiveDoc = await _objectives.doc(objectiveId).get();
      if (!objectiveDoc.exists) {
        throw StateError('El objetivo seleccionado ya no esta disponible.');
      }
      final objective = TaskObjective.fromFirestore(objectiveDoc);
      if (objective.projectId != currentTask.projectId ||
          objective.taskId != currentTask.id ||
          objective.status == TaskObjectiveStatus.completed) {
        throw StateError('Debes seleccionar un objetivo activo de esta tarea.');
      }
    }

    final reportRef = _reports.doc();
    final uploaded = await _photos.uploadPhotos(
      projectId: currentTask.projectId,
      taskId: currentTask.id,
      reportId: reportRef.id,
      createdBy: actor.uid,
      files: photos,
      onProgress: onUploadProgress,
    );
    try {
      final report = TaskProgressReport(
        id: reportRef.id,
        projectId: currentTask.projectId,
        taskId: currentTask.id,
        objectiveId: objectiveId,
        createdBy: actor.uid,
        description: description.trim(),
        workDate: workDate,
        status: TaskProgressReportStatus.pendingSupervisor,
        photos: uploaded,
        photoCount: uploaded.length,
      );
      final batch = _firestore.batch();
      batch.set(reportRef, {
        ...report.toFirestore(),
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      batch.set(_activity.doc(), {
        'projectId': report.projectId,
        'taskId': report.taskId,
        'kind': 'report_submitted',
        'actorId': actor.uid,
        'actorName': actor.fullName,
        'actorRole': actor.role!.label,
        'message': report.description,
        'objectiveId': objectiveId,
        'reportId': report.id,
        'photos': report.photos.map((photo) => photo.url).toList(),
        'createdAt': FieldValue.serverTimestamp(),
      });
      await batch.commit();
      await _timeline.recordEvent(ProjectTimelineEventDraft(
        projectId: report.projectId, type: ProjectTimelineEventType.progressSubmitted,
        title: 'Nuevo avance registrado',
        description: '${actor.fullName} registró un nuevo avance en ${currentTask.title}.',
        entityType: TimelineEntityType.progressReport, entityId: report.id,
        metadata: {'taskId': report.taskId, 'taskTitle': currentTask.title},
        idempotencyKey: 'progress_submitted_${report.id}',
      ), actor);
      final project = await _projects.doc(currentTask.projectId).get();
      final supervisorId = project.data()?['supervisorId'] as String? ?? '';
      if (supervisorId.isNotEmpty) {
        await _notifySafely(_notifications.notify(
          recipientId: supervisorId,
          type: NotificationType.progressPendingSupervisor,
          title: 'Avance pendiente de revisión',
          message: '${actor.fullName} registró un avance en ${currentTask.title}.',
          entityType: NotificationEntityType.taskProgressReport,
          entityId: report.id,
          projectId: report.projectId,
          metadata: {'taskId': report.taskId},
        ));
      }
    } catch (_) {
      await _photos.deletePhotos(uploaded);
      rethrow;
    }
  }
}

final taskProgressReportRepositoryProvider =
    Provider<TaskProgressReportRepository>(
  (ref) => FirestoreTaskProgressReportRepository(
    FirebaseFirestore.instance,
    ref.watch(progressPhotoStorageServiceProvider),
  ),
);
