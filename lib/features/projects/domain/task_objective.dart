import 'package:cloud_firestore/cloud_firestore.dart';

enum TaskObjectiveStatus { pending, inProgress, completed }

extension TaskObjectiveStatusX on TaskObjectiveStatus {
  String get value =>
      this == TaskObjectiveStatus.inProgress ? 'in_progress' : name;
  String get label => switch (this) {
        TaskObjectiveStatus.pending => 'Pendiente',
        TaskObjectiveStatus.inProgress => 'En proceso',
        TaskObjectiveStatus.completed => 'Completado',
      };
  static TaskObjectiveStatus fromValue(Object? value) => switch (value) {
        'in_progress' => TaskObjectiveStatus.inProgress,
        'completed' => TaskObjectiveStatus.completed,
        _ => TaskObjectiveStatus.pending,
      };
}

/// A concrete, weighted milestone of a task. Objectives are physically
/// deleted in Sprint 3 because there are no downstream references yet.
class TaskObjective {
  const TaskObjective({
    required this.id,
    required this.projectId,
    required this.taskId,
    required this.title,
    required this.description,
    required this.weight,
    this.progressPercentage = 0,
    required this.status,
    required this.order,
    required this.createdBy,
    this.createdAt,
    this.updatedAt,
    this.completedBy,
    this.completedAt,
  });

  final String id, projectId, taskId, title, description, createdBy;
  final num weight;
  final num progressPercentage;
  final int order;
  final TaskObjectiveStatus status;
  final Timestamp? createdAt, updatedAt, completedAt;
  final String? completedBy;

  factory TaskObjective.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data()!;
    return TaskObjective(
      id: doc.id,
      projectId: data['projectId'] as String? ?? '',
      taskId: data['taskId'] as String? ?? '',
      title: data['title'] as String? ?? '',
      description: data['description'] as String? ?? '',
      weight: data['weight'] as num? ?? 0,
      progressPercentage: (data['progressPercentage'] as num? ??
              (data['status'] == 'completed' ? 100 : 0))
          .clamp(0, 100),
      // The percentage is authoritative. This also safely migrates old docs.
      status: TaskObjectiveCalculation.deriveStatus(
          data['progressPercentage'] as num? ??
              (data['status'] == 'completed' ? 100 : 0)),
      order: data['order'] as int? ?? 0,
      createdBy: data['createdBy'] as String? ?? '',
      createdAt: data['createdAt'] as Timestamp?,
      updatedAt: data['updatedAt'] as Timestamp?,
      completedBy: data['completedBy'] as String?,
      completedAt: data['completedAt'] as Timestamp?,
    );
  }
}

class TaskObjectiveDraft {
  const TaskObjectiveDraft({
    required this.title,
    required this.description,
    required this.weight,
    required this.order,
  });
  final String title, description;
  final num weight;
  final int order;

  String? validate() {
    if (title.trim().isEmpty) return 'Cada objetivo debe tener un título.';
    if (weight <= 0 || weight > 100) {
      return 'El peso de cada objetivo debe estar entre 1 y 100.';
    }
    if (order < 1) return 'El orden del objetivo debe ser mayor que cero.';
    return null;
  }
}

abstract final class TaskObjectiveCalculation {
  static num totalWeight(Iterable<TaskObjectiveDraft> objectives) =>
      objectives.fold<num>(0, (total, objective) => total + objective.weight);
  static num totalSavedWeight(Iterable<TaskObjective> objectives) =>
      objectives.fold<num>(0, (total, objective) => total + objective.weight);
  static bool isTotal100(num total) => (total - 100).abs() < 0.000001;
  static bool hasValidConfiguration(Iterable<TaskObjectiveDraft> objectives) =>
      objectives.isNotEmpty && isTotal100(totalWeight(objectives));
  static bool hasValidSavedConfiguration(Iterable<TaskObjective> objectives) =>
      objectives.isNotEmpty && isTotal100(totalSavedWeight(objectives));
  static TaskObjectiveStatus deriveStatus(num progressPercentage) {
    final progress = progressPercentage.clamp(0, 100);
    if (progress == 100) return TaskObjectiveStatus.completed;
    if (progress > 0) return TaskObjectiveStatus.inProgress;
    return TaskObjectiveStatus.pending;
  }

  static num calculateObjectiveContribution(
          num weight, num progressPercentage) =>
      weight * progressPercentage.clamp(0, 100) / 100;

  static num
      calculateTaskProgress(Iterable<TaskObjective> objectives) =>
          objectives
              .fold<num>(
                  0,
                  (total, objective) =>
                      total +
                      calculateObjectiveContribution(
                          objective.weight, objective.progressPercentage))
              .clamp(0, 100);

  static num progress(Iterable<TaskObjective> objectives) =>
      calculateTaskProgress(objectives);
}
