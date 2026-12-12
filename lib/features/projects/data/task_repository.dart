// ignore_for_file: curly_braces_in_flow_control_structures

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../users/domain/user_profile.dart';
import '../../notifications/data/notification_repository.dart';
import '../../notifications/data/notification_service.dart';
import '../domain/project.dart';
import '../domain/project_progress.dart';
import '../domain/project_task.dart';
import '../domain/task_objective.dart';
import '../../project_timeline/data/project_timeline_repository.dart';
import '../../project_timeline/domain/project_timeline_event.dart';

abstract interface class TaskRepository {
  Stream<List<ProjectTask>> watchForProject(String projectId);
  Stream<List<ProjectTask>> watchByActivity(
      String activityId, String projectId);
  Stream<List<ProjectTask>> watchAssignedToActivity(
      String uid, String activityId, String projectId);
  Stream<ProjectTask?> watchById(String id);
  Stream<ProjectTask?> watchWorkerTask(String uid, String taskId);
  Stream<List<ProjectTask>> watchAssignedTo(String uid);
  Stream<List<ProjectTask>> watchAssignedToProject(
      String uid, String projectId);

  /// Ensures an objective/activity pair belongs to [projectId].
  Future<void> validateTaskHierarchy({
    required String projectId,
    required String objectiveId,
    required String activityId,
  });
  Future<void> create(
      {required Project project,
      required TaskDraft draft,
      required List<String> projectWorkerIds,
      required UserProfile actor});
  Future<void> updateStatus(
      {required Project project,
      required ProjectTask task,
      required TaskStatus status,
      required UserProfile actor});
  Future<void> updateTask(
      {required Project project,
      required ProjectTask task,
      required TaskDraft draft,
      required List<String> projectWorkerIds,
      required UserProfile actor});
}

class FirestoreTaskRepository implements TaskRepository {
  FirestoreTaskRepository(this._firestore);
  final FirebaseFirestore _firestore;
  NotificationService get _notifications =>
      NotificationService(FirestoreNotificationRepository(_firestore));
  CollectionReference<Map<String, dynamic>> get _tasks =>
      _firestore.collection('tasks');
  CollectionReference<Map<String, dynamic>> get _payments =>
      _firestore.collection('task_payments');
  CollectionReference<Map<String, dynamic>> get _workerTaskViews =>
      _firestore.collection('worker_task_views');
  CollectionReference<Map<String, dynamic>> get _projects =>
      _firestore.collection('projects');
  CollectionReference<Map<String, dynamic>> get _activities =>
      _firestore.collection('project_activities');
  CollectionReference<Map<String, dynamic>> get _objectives =>
      _firestore.collection('project_objectives');
  ProjectTimelineRepository get _timeline =>
      FirestoreProjectTimelineRepository(_firestore);
  bool _canManage(UserProfile actor, Project project) =>
      actor.role == UserRole.admin ||
      (actor.role == UserRole.manager && project.isManagedBy(actor.uid)) ||
      (actor.role == UserRole.supervisor && project.isSupervisedBy(actor.uid));

  @override
  Future<void> validateTaskHierarchy({
    required String projectId,
    required String objectiveId,
    required String activityId,
  }) async {
    if ([projectId, objectiveId, activityId].any((id) => id.trim().isEmpty)) {
      throw ArgumentError('La tarea debe indicar obra, objetivo y actividad.');
    }
    final docs = await Future.wait([
      _projects.doc(projectId).get(),
      _objectives.doc(objectiveId).get(),
      _activities.doc(activityId).get(),
    ]);
    final project = docs[0];
    final objective = docs[1];
    final activity = docs[2];
    if (!project.exists || !objective.exists || !activity.exists) {
      throw StateError('La obra, el objetivo o la actividad ya no existen.');
    }
    if (objective.data()?['projectId'] != projectId ||
        activity.data()?['projectId'] != projectId ||
        activity.data()?['objectiveId'] != objectiveId) {
      throw StateError('La tarea no coincide con la jerarquía de la obra.');
    }
  }

  Future<void> _validateWorkers(
      String projectId, List<String> workerIds, UserProfile actor) async {
    // Sin trabajadores es válido: la obra puede no tener equipo todavía
    // (p. ej. recién creada desde la cotización) y se asignan después.
    final ids = workerIds.toSet().toList();
    if (ids.isEmpty) return;
    if (ids.length != workerIds.length) {
      throw ArgumentError('No repitas trabajadores en la tarea.');
    }
    // Gestor/Supervisor cannot read full `users` profiles; the server-kept
    // `user_directory` holds the same role/isActive fields.
    final profiles = _firestore
        .collection(actor.role == UserRole.admin ? 'users' : 'user_directory');
    final docs = await Future.wait(ids.expand((uid) => [
          profiles.doc(uid).get(),
          _firestore
              .collection('project_members')
              .doc('${projectId}_$uid')
              .get(),
        ]));
    for (var index = 0; index < docs.length; index += 2) {
      final user = docs[index];
      final member = docs[index + 1];
      if (!user.exists ||
          user.data()?['isActive'] != true ||
          user.data()?['role'] != UserRole.worker.value ||
          !member.exists ||
          member.data()?['isActive'] != true ||
          member.data()?['projectRole'] != 'worker') {
        throw ArgumentError(
            'Solo puedes asignar trabajadores activos de la obra.');
      }
    }
  }

  @override
  Stream<List<ProjectTask>> watchForProject(String projectId) => _tasks
      .where('projectId', isEqualTo: projectId)
      .orderBy('dueDate')
      .snapshots()
      .map((s) => s.docs.map(ProjectTask.fromFirestore).toList());
  @override
  Stream<List<ProjectTask>> watchByActivity(
          String activityId, String projectId) =>
      _tasks
          .where('activityId', isEqualTo: activityId)
          .where('projectId', isEqualTo: projectId)
          .orderBy('dueDate')
          .snapshots()
          .map((s) => s.docs.map(ProjectTask.fromFirestore).toList());
  @override
  Stream<List<ProjectTask>> watchAssignedToActivity(
          String uid, String activityId, String projectId) =>
      _tasks
          .where('activityId', isEqualTo: activityId)
          .where('projectId', isEqualTo: projectId)
          .where('assignedUserIds', arrayContains: uid)
          .orderBy('dueDate')
          .snapshots()
          .map((s) => s.docs.map(ProjectTask.fromFirestore).toList());
  @override
  Stream<ProjectTask?> watchById(String id) => _tasks
      .doc(id)
      .snapshots()
      .map((d) => d.exists ? ProjectTask.fromFirestore(d) : null);
  @override
  Stream<ProjectTask?> watchWorkerTask(String uid, String taskId) =>
      _workerTaskViews
          .doc('${uid}_$taskId')
          .snapshots()
          .map((d) => d.exists ? ProjectTask.fromFirestore(d) : null);
  @override
  Stream<List<ProjectTask>> watchAssignedTo(String uid) => _workerTaskViews
      .where('workerId', isEqualTo: uid)
      .orderBy('dueDate')
      .snapshots()
      .map((s) => s.docs.map(ProjectTask.fromFirestore).toList());

  @override
  Stream<List<ProjectTask>> watchAssignedToProject(
          String uid, String projectId) =>
      _workerTaskViews
          .where('projectId', isEqualTo: projectId)
          .where('workerId', isEqualTo: uid)
          .orderBy('dueDate')
          .snapshots()
          .map((s) => s.docs.map(ProjectTask.fromFirestore).toList());

  @override
  Future<void> create(
      {required Project project,
      required TaskDraft draft,
      required List<String> projectWorkerIds,
      required UserProfile actor}) async {
    if (!_canManage(actor, project))
      throw StateError('No tienes permiso para crear tareas en esta obra.');
    if (draft.title.trim().isEmpty || draft.description.trim().isEmpty)
      throw ArgumentError('Completa los datos obligatorios de la tarea.');
    final hierarchyError = draft.validateHierarchy();
    if (hierarchyError != null) throw ArgumentError(hierarchyError);
    final scheduleError = draft.validateSchedule();
    if (scheduleError != null) throw ArgumentError(scheduleError);
    final weightError = draft.validateWeight();
    if (weightError != null) throw ArgumentError(weightError);
    if (draft.weight != null && actor.role == UserRole.supervisor) {
      throw StateError('Un supervisor no puede configurar pesos.');
    }
    if (draft.assignedUserIds.any((id) => !projectWorkerIds.contains(id)))
      throw ArgumentError(
          'Solo puedes asignar trabajadores activos de la obra.');
    await _validateWorkers(project.id, draft.assignedUserIds, actor);
    _validateAdminOnly(draft, actor);
    final taskRef = _tasks.doc();
    await _firestore.runTransaction((transaction) async {
      final projectDoc = await transaction.get(_projects.doc(project.id));
      final activityDoc =
          await transaction.get(_activities.doc(draft.activityId));
      final objectiveDoc =
          await transaction.get(_objectives.doc(draft.objectiveId));
      if (!projectDoc.exists) throw StateError('La obra ya no existe.');
      if (!activityDoc.exists || !objectiveDoc.exists) {
        throw StateError('La actividad o el objetivo ya no existen.');
      }
      final activity = activityDoc.data()!;
      final objective = objectiveDoc.data()!;
      if (activity['projectId'] != project.id ||
          activity['objectiveId'] != draft.objectiveId ||
          objective['projectId'] != project.id) {
        throw StateError('La tarea no coincide con la jerarquía de la obra.');
      }
      final data = projectDoc.data()!;
      final total = data['totalTasks'] as int? ?? 0;
      final completed = data['completedTasks'] as int? ?? 0;
      transaction.set(taskRef, {
        'projectId': project.id,
        'objectiveId': draft.objectiveId,
        'activityId': draft.activityId,
        'title': draft.title.trim(),
        'description': draft.description.trim(),
        'assignedUserIds': draft.assignedUserIds,
        'priority': draft.priority.value,
        'status': TaskStatus.pending.value,
        'dueDate': Timestamp.fromDate(draft.dueDate),
        'scheduledStart': draft.scheduledStart == null
            ? null
            : Timestamp.fromDate(draft.scheduledStart!),
        'scheduledEnd': draft.scheduledEnd == null
            ? null
            : Timestamp.fromDate(draft.scheduledEnd!),
        'completedAt': null,
        'completedBy': null,
        'progressPercentage': 0,
        if (draft.weight != null) 'weight': draft.weight,
        // task_objectives is legacy. New tasks do not create it.
        'objectivesCount': 0,
        if (actor.role == UserRole.admin) ...{
          'hiddenFromManagers': draft.hiddenFromManagers,
          'hiddenFromSupervisors': draft.hiddenFromSupervisors,
        },
        'createdBy': actor.uid,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp()
      });
      if (actor.role == UserRole.admin && draft.workerPayAmount != null)
        transaction.set(_payments.doc(taskRef.id),
            _paymentData(project.id, taskRef.id, draft, actor));
      transaction.update(_projects.doc(project.id), {
        'totalTasks': total + 1,
        'progressPercentage':
            ProjectProgress.percentage(completed: completed, total: total + 1),
        'updatedAt': FieldValue.serverTimestamp()
      });
    });
    // La tarea ya quedó creada: avisos y bitácora no deben convertir la
    // creación en un error para el usuario.
    // One document per recipient: assigning several workers intentionally
    // produces one notification for each of them.
    for (final workerId in draft.assignedUserIds.toSet()) {
      await _safely(_notifications.notifyTaskAssigned(
        workerId: workerId,
        taskId: taskRef.id,
        projectId: project.id,
        taskTitle: draft.title.trim(),
      ));
    }
    await _safely(_timeline.recordEvent(
        ProjectTimelineEventDraft(
          projectId: project.id,
          type: ProjectTimelineEventType.taskCreated,
          title: 'Tarea creada',
          description: '${actor.fullName} creó la tarea ${draft.title.trim()}.',
          entityType: TimelineEntityType.task,
          entityId: taskRef.id,
          metadata: {'taskTitle': draft.title.trim()},
        ),
        actor));
    await _safely(_timeline.recordEvent(
        ProjectTimelineEventDraft(
          projectId: project.id,
          type: ProjectTimelineEventType.taskAssigned,
          title: 'Tarea asignada',
          description:
              '${draft.title.trim()} fue asignada a ${draft.assignedUserIds.length} trabajador(es).',
          entityType: TimelineEntityType.task,
          entityId: taskRef.id,
          metadata: {
            'taskTitle': draft.title.trim(),
            'workerIds': draft.assignedUserIds
          },
        ),
        actor));
  }

  Future<void> _safely(Future<void> action) async {
    try {
      await action;
    } catch (_) {}
  }

  /// Visibilidad por rol y pago al trabajador solo los define el Admin.
  void _validateAdminOnly(TaskDraft draft, UserProfile actor) {
    if (actor.role == UserRole.admin) {
      if (draft.workerPayAmount != null && draft.workerPayAmount! < 0)
        throw ArgumentError('El pago al trabajador no puede ser negativo.');
      return;
    }
    if (draft.hiddenFromManagers || draft.hiddenFromSupervisors)
      throw StateError('Solo el administrador decide quién ve cada tarea.');
    if (draft.workerPayAmount != null)
      throw StateError('Solo el administrador registra el pago al trabajador.');
  }

  Map<String, dynamic> _paymentData(String projectId, String taskId,
          TaskDraft draft, UserProfile actor) =>
      {
        'projectId': projectId,
        'taskId': taskId,
        'activityId': draft.activityId,
        'workerPayAmount': draft.workerPayAmount,
        'updatedBy': actor.uid,
        'updatedAt': FieldValue.serverTimestamp(),
      };

  @override
  Future<void> updateStatus(
      {required Project project,
      required ProjectTask task,
      required TaskStatus status,
      required UserProfile actor}) async {
    if (!_canManage(actor, project))
      throw StateError('No tienes permiso para modificar tareas en esta obra.');
    if (status == TaskStatus.completed &&
        task.activityId == null &&
        task.progressPercentage != 100) {
      throw StateError(
          'No puedes terminar la tarea mientras sus objetivos no estén al 100%.');
    }
    if (status == TaskStatus.completed && task.activityId == null) {
      final objectives = await _firestore
          .collection('task_objectives')
          .where('taskId', isEqualTo: task.id)
          .get();
      final total = objectives.docs.fold<num>(
          0,
          (value, document) =>
              value + (document.data()['weight'] as num? ?? 0));
      if (objectives.docs.isEmpty ||
          !TaskObjectiveCalculation.isTotal100(total)) {
        throw StateError('Los objetivos de la tarea deben sumar 100%.');
      }
    }
    await _firestore.runTransaction((transaction) async {
      final projectDoc = await transaction.get(_projects.doc(project.id));
      final taskDoc = await transaction.get(_tasks.doc(task.id));
      if (!projectDoc.exists || !taskDoc.exists)
        throw StateError('La obra o tarea ya no existe.');
      final current = ProjectTask.fromFirestore(taskDoc);
      if (status == TaskStatus.completed &&
          current.activityId == null &&
          current.progressPercentage != 100) {
        throw StateError(
            'No puedes terminar la tarea mientras sus objetivos no estén al 100%.');
      }
      final data = projectDoc.data()!;
      var total = data['totalTasks'] as int? ?? 0;
      var completed = data['completedTasks'] as int? ?? 0;
      if (current.status != status) {
        if (current.status == TaskStatus.cancelled) total++;
        if (status == TaskStatus.cancelled) total--;
        if (current.status == TaskStatus.completed) completed--;
        if (status == TaskStatus.completed) completed++;
      }
      final completing = status == TaskStatus.completed;
      transaction.update(taskDoc.reference, {
        'status': status.value,
        'completedAt': completing ? FieldValue.serverTimestamp() : null,
        'completedBy': completing ? actor.uid : null,
        'updatedAt': FieldValue.serverTimestamp()
      });
      transaction.update(projectDoc.reference, {
        'totalTasks': total,
        'completedTasks': completed,
        'progressPercentage':
            ProjectProgress.percentage(completed: completed, total: total),
        'updatedAt': FieldValue.serverTimestamp()
      });
    });
    if (status == TaskStatus.completed && task.status != status) {
      await _timeline.recordEvent(
          ProjectTimelineEventDraft(
            projectId: project.id,
            type: ProjectTimelineEventType.taskCompleted,
            title: 'Tarea completada',
            description: '${actor.fullName} completó la tarea ${task.title}.',
            entityType: TimelineEntityType.task,
            entityId: task.id,
            metadata: {'taskTitle': task.title},
            idempotencyKey: 'task_completed_${task.id}',
          ),
          actor);
    }
  }

  @override
  Future<void> updateTask(
      {required Project project,
      required ProjectTask task,
      required TaskDraft draft,
      required List<String> projectWorkerIds,
      required UserProfile actor}) async {
    if (!_canManage(actor, project)) {
      throw StateError('No tienes permiso para editar tareas en esta obra.');
    }
    if (draft.title.trim().isEmpty || draft.description.trim().isEmpty) {
      throw ArgumentError('Completa los datos obligatorios de la tarea.');
    }
    if (draft.assignedUserIds.any((id) => !projectWorkerIds.contains(id))) {
      throw ArgumentError(
          'Solo puedes asignar trabajadores activos de la obra.');
    }
    final scheduleError = draft.validateSchedule();
    if (scheduleError != null) throw ArgumentError(scheduleError);
    final weightError = draft.validateWeight();
    if (weightError != null) throw ArgumentError(weightError);
    if (draft.weight != null && actor.role == UserRole.supervisor) {
      throw StateError('Un supervisor no puede configurar pesos.');
    }
    await _validateWorkers(project.id, draft.assignedUserIds, actor);
    _validateAdminOnly(draft, actor);
    if (task.activityId != null &&
        (task.objectiveId == null || task.activityId!.isEmpty)) {
      throw StateError('La tarea tiene una relación jerárquica inválida.');
    }
    // El Supervisor solo cambia el trabajador responsable (QA 2026-12-12).
    if (actor.role == UserRole.supervisor) {
      await _tasks.doc(task.id).update({
        'assignedUserIds': draft.assignedUserIds,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } else {
      await _tasks.doc(task.id).update({
        'title': draft.title.trim(),
        'description': draft.description.trim(),
        'assignedUserIds': draft.assignedUserIds,
        'priority': draft.priority.value,
        'dueDate': Timestamp.fromDate(draft.dueDate),
        'scheduledStart': draft.scheduledStart == null
            ? null
            : Timestamp.fromDate(draft.scheduledStart!),
        'scheduledEnd': draft.scheduledEnd == null
            ? null
            : Timestamp.fromDate(draft.scheduledEnd!),
        if (draft.weight != null) 'weight': draft.weight,
        if (actor.role == UserRole.admin) ...{
          'hiddenFromManagers': draft.hiddenFromManagers,
          'hiddenFromSupervisors': draft.hiddenFromSupervisors,
        },
        'updatedAt': FieldValue.serverTimestamp(),
      });
      if (actor.role == UserRole.admin) {
        final payment = _payments.doc(task.id);
        await (draft.workerPayAmount == null
            ? payment.delete()
            : payment.set(_paymentData(
                project.id,
                task.id,
                TaskDraft(
                    title: draft.title,
                    description: draft.description,
                    assignedUserIds: draft.assignedUserIds,
                    priority: draft.priority,
                    dueDate: draft.dueDate,
                    activityId: task.activityId,
                    workerPayAmount: draft.workerPayAmount),
                actor)));
      }
    }
    final assignmentChanged = task.assignedUserIds
            .toSet()
            .difference(draft.assignedUserIds.toSet())
            .isNotEmpty ||
        draft.assignedUserIds
            .toSet()
            .difference(task.assignedUserIds.toSet())
            .isNotEmpty;
    await _safely(_timeline.recordEvent(
        ProjectTimelineEventDraft(
          projectId: project.id,
          type: assignmentChanged
              ? ProjectTimelineEventType.taskAssigned
              : ProjectTimelineEventType.taskUpdated,
          title: assignmentChanged
              ? 'Asignación de tarea actualizada'
              : 'Tarea actualizada',
          description:
              '${actor.fullName} actualizó la tarea ${draft.title.trim()}.',
          entityType: TimelineEntityType.task,
          entityId: task.id,
          metadata: {'taskTitle': draft.title.trim()},
        ),
        actor));
  }
}

final taskRepositoryProvider = Provider<TaskRepository>(
    (_) => FirestoreTaskRepository(FirebaseFirestore.instance));
