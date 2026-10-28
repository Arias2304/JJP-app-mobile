import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../users/domain/user_profile.dart';
import '../domain/project.dart';
import '../domain/project_task.dart';
import '../domain/task_objective.dart';

abstract interface class TaskObjectiveRepository {
  Stream<List<TaskObjective>> watchByTask(String taskId, String projectId);
  Future<void> createObjective({
    required Project project,
    required ProjectTask task,
    required TaskObjectiveDraft draft,
    required UserProfile actor,
  });
  Future<void> updateObjective({
    required Project project,
    required ProjectTask task,
    required TaskObjective objective,
    required TaskObjectiveDraft draft,
    required UserProfile actor,
  });
  Future<void> updateObjectiveStatus({
    required Project project,
    required ProjectTask task,
    required TaskObjective objective,
    required TaskObjectiveStatus status,
    required UserProfile actor,
  });
  Future<void> deleteObjective({
    required Project project,
    required ProjectTask task,
    required TaskObjective objective,
    required UserProfile actor,
  });
}

class FirestoreTaskObjectiveRepository implements TaskObjectiveRepository {
  FirestoreTaskObjectiveRepository(this._firestore);
  final FirebaseFirestore _firestore;
  CollectionReference<Map<String, dynamic>> get _objectives =>
      _firestore.collection('task_objectives');
  CollectionReference<Map<String, dynamic>> get _tasks =>
      _firestore.collection('tasks');
  CollectionReference<Map<String, dynamic>> get _reports =>
      _firestore.collection('task_progress_reports');

  bool _canManage(UserProfile actor, Project project) =>
      actor.role == UserRole.admin ||
      (actor.role == UserRole.supervisor && project.supervisorId == actor.uid);

  @override
  Stream<List<TaskObjective>> watchByTask(String taskId, String projectId) =>
      _objectives
          .where('taskId', isEqualTo: taskId)
          .where('projectId', isEqualTo: projectId)
          .orderBy('order')
          .snapshots()
          .map((snapshot) =>
              snapshot.docs.map(TaskObjective.fromFirestore).toList());

  void _ensureAllowed(UserProfile actor, Project project) {
    if (!_canManage(actor, project)) {
      throw StateError(
          'No tienes permiso para gestionar objetivos en esta obra.');
    }
  }

  Future<List<TaskObjective>> _currentObjectives(String taskId) async {
    // Firestore's Flutter transaction API only reads individual documents.
    // Every objective mutation also reads and writes the task document, which
    // serializes concurrent updates and causes the transaction handler to run
    // again before the aggregate is committed.
    final snapshot = await _objectives
        .where('taskId', isEqualTo: taskId)
        .orderBy('order')
        .get();
    return snapshot.docs.map(TaskObjective.fromFirestore).toList();
  }

  TaskObjective _withDraft(TaskObjective source, TaskObjectiveDraft draft) =>
      TaskObjective(
        id: source.id,
        projectId: source.projectId,
        taskId: source.taskId,
        title: draft.title.trim(),
        description: draft.description.trim(),
        weight: draft.weight,
        progressPercentage: source.progressPercentage,
        status: source.status,
        order: draft.order,
        createdBy: source.createdBy,
        createdAt: source.createdAt,
        updatedAt: source.updatedAt,
        completedBy: source.completedBy,
        completedAt: source.completedAt,
      );

  void _syncTask(
      Transaction transaction,
      DocumentReference<Map<String, dynamic>> taskRef,
      ProjectTask task,
      List<TaskObjective> objectives,
      String actorUid) {
    final progress = TaskObjectiveCalculation.calculateTaskProgress(objectives);
    var status = task.status;
    if (status == TaskStatus.completed &&
        (progress < 100 ||
            !TaskObjectiveCalculation.hasValidSavedConfiguration(objectives))) {
      status = TaskStatus.inProgress;
    } else if (status == TaskStatus.pending && progress > 0) {
      status = TaskStatus.inProgress;
    }
    if (TaskObjectiveCalculation.hasValidSavedConfiguration(objectives) &&
        progress == 100) {
      status = TaskStatus.completed;
    }
    transaction.update(taskRef, {
      'progressPercentage': progress,
      'objectivesCount': objectives.length,
      if (status != task.status) 'status': status.value,
      if (status != task.status && status != TaskStatus.completed)
        'completedAt': null,
      if (status != task.status && status != TaskStatus.completed)
        'completedBy': null,
      if (status != task.status && status == TaskStatus.completed)
        'completedAt': FieldValue.serverTimestamp(),
      if (status != task.status && status == TaskStatus.completed)
        'completedBy': actorUid,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> createObjective({
    required Project project,
    required ProjectTask task,
    required TaskObjectiveDraft draft,
    required UserProfile actor,
  }) async {
    _ensureAllowed(actor, project);
    final validation = draft.validate();
    if (validation != null) throw ArgumentError(validation);
    final objectiveRef = _objectives.doc();
    await _firestore.runTransaction((transaction) async {
      final taskDoc = await transaction.get(_tasks.doc(task.id));
      if (!taskDoc.exists) throw StateError('La tarea ya no existe.');
      final currentTask = ProjectTask.fromFirestore(taskDoc);
      final objectives = await _currentObjectives(task.id);
      final next = TaskObjective(
        id: objectiveRef.id,
        projectId: project.id,
        taskId: task.id,
        title: draft.title.trim(),
        description: draft.description.trim(),
        weight: draft.weight,
        status: TaskObjectiveStatus.pending,
        order: draft.order,
        createdBy: actor.uid,
      );
      transaction.set(objectiveRef, {
        'projectId': next.projectId,
        'taskId': next.taskId,
        'title': next.title,
        'description': next.description,
        'weight': next.weight,
        'progressPercentage': next.progressPercentage,
        'status': next.status.value,
        'order': next.order,
        'createdBy': next.createdBy,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        'completedBy': null,
        'completedAt': null,
      });
      _syncTask(transaction, _tasks.doc(task.id), currentTask,
          [...objectives, next], actor.uid);
    });
  }

  @override
  Future<void> updateObjective({
    required Project project,
    required ProjectTask task,
    required TaskObjective objective,
    required TaskObjectiveDraft draft,
    required UserProfile actor,
  }) async {
    _ensureAllowed(actor, project);
    final validation = draft.validate();
    if (validation != null) throw ArgumentError(validation);
    await _firestore.runTransaction((transaction) async {
      final taskDoc = await transaction.get(_tasks.doc(task.id));
      if (!taskDoc.exists) throw StateError('La tarea ya no existe.');
      final currentTask = ProjectTask.fromFirestore(taskDoc);
      final objectives = await _currentObjectives(task.id);
      final updated = _withDraft(objective, draft);
      final next = objectives
          .map((item) => item.id == objective.id ? updated : item)
          .toList();
      if (!objectives.any((item) => item.id == objective.id)) {
        throw StateError('El objetivo ya no existe.');
      }
      transaction.update(_objectives.doc(objective.id), {
        'title': updated.title,
        'description': updated.description,
        'weight': updated.weight,
        'order': updated.order,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      _syncTask(transaction, _tasks.doc(task.id), currentTask, next, actor.uid);
    });
  }

  @override
  Future<void> updateObjectiveStatus({
    required Project project,
    required ProjectTask task,
    required TaskObjective objective,
    required TaskObjectiveStatus status,
    required UserProfile actor,
  }) async {
    _ensureAllowed(actor, project);
    await _firestore.runTransaction((transaction) async {
      final taskDoc = await transaction.get(_tasks.doc(task.id));
      if (!taskDoc.exists) throw StateError('La tarea ya no existe.');
      final currentTask = ProjectTask.fromFirestore(taskDoc);
      final objectives = await _currentObjectives(task.id);
      final current = objectives.where((item) => item.id == objective.id);
      if (current.isEmpty) throw StateError('El objetivo ya no existe.');
      final old = current.first;
      final progress = status == TaskObjectiveStatus.completed ? 100 : 0;
      final updated = TaskObjective(
        id: old.id,
        projectId: old.projectId,
        taskId: old.taskId,
        title: old.title,
        description: old.description,
        weight: old.weight,
        progressPercentage: progress,
        status: TaskObjectiveCalculation.deriveStatus(progress),
        order: old.order,
        createdBy: old.createdBy,
        completedBy: status == TaskObjectiveStatus.completed ? actor.uid : null,
      );
      transaction.update(_objectives.doc(objective.id), {
        'progressPercentage': progress,
        'status': TaskObjectiveCalculation.deriveStatus(progress).value,
        'completedBy':
            status == TaskObjectiveStatus.completed ? actor.uid : null,
        'completedAt': status == TaskObjectiveStatus.completed
            ? FieldValue.serverTimestamp()
            : null,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      _syncTask(
          transaction,
          _tasks.doc(task.id),
          currentTask,
          objectives
              .map((item) => item.id == objective.id ? updated : item)
              .toList(),
          actor.uid);
    });
  }

  @override
  Future<void> deleteObjective({
    required Project project,
    required ProjectTask task,
    required TaskObjective objective,
    required UserProfile actor,
  }) async {
    _ensureAllowed(actor, project);
    final linkedReport = await _reports
        .where('objectiveId', isEqualTo: objective.id)
        .limit(1)
        .get();
    if (linkedReport.docs.isNotEmpty) {
      throw StateError(
          'No puedes eliminar un objetivo que ya tiene avances registrados.');
    }
    await _firestore.runTransaction((transaction) async {
      final taskDoc = await transaction.get(_tasks.doc(task.id));
      if (!taskDoc.exists) throw StateError('La tarea ya no existe.');
      final currentTask = ProjectTask.fromFirestore(taskDoc);
      final objectives = await _currentObjectives(task.id);
      if (!objectives.any((item) => item.id == objective.id)) {
        throw StateError('El objetivo ya no existe.');
      }
      transaction.delete(_objectives.doc(objective.id));
      _syncTask(
          transaction,
          _tasks.doc(task.id),
          currentTask,
          objectives.where((item) => item.id != objective.id).toList(),
          actor.uid);
    });
  }
}

final taskObjectiveRepositoryProvider = Provider<TaskObjectiveRepository>(
    (_) => FirestoreTaskObjectiveRepository(FirebaseFirestore.instance));
