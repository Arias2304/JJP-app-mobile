import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/internal_progress.dart';
import '../domain/project_activity.dart';
import '../domain/project_objective.dart';
import '../domain/project_task.dart';
import '../domain/task_objective.dart'
    show TaskObjectiveStatus, TaskObjectiveStatusX;

/// Single Firestore writer for hierarchical internal progress. Internal project
/// metrics are deliberately separated from `projects`: clients can read their
/// project document without receiving administrative progress.
class ProgressCalculationService {
  ProgressCalculationService(this._firestore);
  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> get _tasks =>
      _firestore.collection('tasks');
  CollectionReference<Map<String, dynamic>> get _activities =>
      _firestore.collection('project_activities');
  CollectionReference<Map<String, dynamic>> get _objectives =>
      _firestore.collection('project_objectives');
  CollectionReference<Map<String, dynamic>> get _metrics =>
      _firestore.collection('project_internal_metrics');

  TaskObjectiveStatus _aggregateStatus(num progress) => switch (progress) {
        >= 100 => TaskObjectiveStatus.completed,
        > 0 => TaskObjectiveStatus.inProgress,
        _ => TaskObjectiveStatus.pending,
      };

  Future<void> recalculateHierarchyFromTask(String taskId) =>
      _firestore.runTransaction((transaction) =>
          recalculateHierarchyFromTaskInTransaction(transaction, taskId));

  Future<void> recalculateHierarchyFromTaskInTransaction(
      Transaction transaction, String taskId,
      {num? updatedTaskProgress}) async {
    final taskDoc = await transaction.get(_tasks.doc(taskId));
    if (!taskDoc.exists) throw StateError('La tarea ya no existe.');
    final task = ProjectTask.fromFirestore(taskDoc);
    if (task.activityId == null || task.objectiveId == null) return;
    final activityDoc = await transaction.get(_activities.doc(task.activityId));
    final objectiveDoc =
        await transaction.get(_objectives.doc(task.objectiveId));
    if (!activityDoc.exists || !objectiveDoc.exists) {
      throw StateError('La jerarquia de la tarea ya no existe.');
    }
    final activity = ProjectActivity.fromFirestore(activityDoc);
    final objective = ProjectObjective.fromFirestore(objectiveDoc);
    if (activity.projectId != task.projectId ||
        activity.objectiveId != objective.id ||
        objective.projectId != task.projectId) {
      throw StateError('La tarea no pertenece a la jerarquia indicada.');
    }

    // The Flutter client transaction API only supports document reads. These
    // sibling snapshots supply the aggregate inputs; the transaction still
    // guards the task, activity and objective documents it writes.
    final taskDocs = await _tasks
        .where('projectId', isEqualTo: task.projectId)
        .where('activityId', isEqualTo: activity.id)
        .get();
    final tasks = taskDocs.docs
        .map(ProjectTask.fromFirestore)
        .map((item) => item.id == task.id && updatedTaskProgress != null
            ? ProjectTask(
                id: item.id,
                projectId: item.projectId,
                objectiveId: item.objectiveId,
                activityId: item.activityId,
                title: item.title,
                description: item.description,
                assignedUserIds: item.assignedUserIds,
                priority: item.priority,
                status:
                    InternalProgressCalculation.taskStatus(updatedTaskProgress),
                dueDate: item.dueDate,
                createdBy: item.createdBy,
                progressPercentage: updatedTaskProgress,
                weight: item.weight,
                objectivesCount: item.objectivesCount,
                scheduledStart: item.scheduledStart,
                scheduledEnd: item.scheduledEnd,
                completedAt: item.completedAt,
                completedBy: item.completedBy,
                createdAt: item.createdAt,
                updatedAt: item.updatedAt)
            : item)
        .toList();
    final activityWeights = InternalProgressCalculation.validateWeights(
        tasks.map((item) => item.weight));
    final activityProgress =
        InternalProgressCalculation.activityProgress(tasks);
    transaction.update(activityDoc.reference, {
      'progressPercentage': activityProgress,
      'status': _aggregateStatus(activityProgress).value,
      'weightConfigurationComplete': activityWeights.isComplete,
      'updatedAt': FieldValue.serverTimestamp(),
    });

    final activityDocs = await _activities
        .where('projectId', isEqualTo: task.projectId)
        .where('objectiveId', isEqualTo: objective.id)
        .get();
    final activities = activityDocs.docs
        .map(ProjectActivity.fromFirestore)
        .map((item) => item.id == activity.id
            ? ProjectActivity(
                id: item.id,
                projectId: item.projectId,
                objectiveId: item.objectiveId,
                title: item.title,
                description: item.description,
                order: item.order,
                status: _aggregateStatus(activityProgress),
                createdBy: item.createdBy,
                progressPercentage: activityProgress,
                weight: item.weight,
                templateId: item.templateId,
                isActive: item.isActive,
                createdAt: item.createdAt,
                updatedAt: item.updatedAt)
            : item)
        .toList();
    final objectiveWeights = InternalProgressCalculation.validateWeights(
        activities.map((item) => item.weight));
    final objectiveProgress =
        InternalProgressCalculation.objectiveProgress(activities);
    transaction.update(objectiveDoc.reference, {
      'progressPercentage': objectiveProgress,
      'status': _aggregateStatus(objectiveProgress).value,
      'weightConfigurationComplete': objectiveWeights.isComplete,
      'updatedAt': FieldValue.serverTimestamp(),
    });

    final objectiveDocs =
        await _objectives.where('projectId', isEqualTo: task.projectId).get();
    final objectives = objectiveDocs.docs
        .map(ProjectObjective.fromFirestore)
        .map((item) => item.id == objective.id
            ? ProjectObjective(
                id: item.id,
                projectId: item.projectId,
                title: item.title,
                description: item.description,
                order: item.order,
                status: _aggregateStatus(objectiveProgress),
                createdBy: item.createdBy,
                progressPercentage: objectiveProgress,
                weight: item.weight,
                createdAt: item.createdAt,
                updatedAt: item.updatedAt)
            : item)
        .toList();
    final projectWeights = InternalProgressCalculation.validateWeights(
        objectives.map((item) => item.weight));
    transaction.set(
        _metrics.doc(task.projectId),
        {
          'projectId': task.projectId,
          'internalProgressPercentage':
              InternalProgressCalculation.projectProgress(objectives),
          'weightConfigurationComplete': projectWeights.isComplete,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true));
  }
}

final progressCalculationServiceProvider = Provider<ProgressCalculationService>(
    (_) => ProgressCalculationService(FirebaseFirestore.instance));
