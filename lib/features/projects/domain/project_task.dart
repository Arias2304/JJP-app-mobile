import 'package:cloud_firestore/cloud_firestore.dart';

import 'task_objective.dart';

/// Valor de `UserRole.value` ('manager', 'supervisor'...). Se usa texto para
/// no acoplar el modelo de tarea al de usuarios.
typedef UserRoleName = String;

enum TaskPriority { high, medium, low }

enum TaskStatus { pending, inProgress, completed, cancelled }

extension TaskPriorityX on TaskPriority {
  String get value => name;
  String get label => switch (this) {
        TaskPriority.high => 'Alta',
        TaskPriority.medium => 'Media',
        TaskPriority.low => 'Baja'
      };
  static TaskPriority fromValue(Object? value) => switch (value) {
        'high' => TaskPriority.high,
        'low' => TaskPriority.low,
        _ => TaskPriority.medium
      };
}

extension TaskStatusX on TaskStatus {
  String get value =>
      switch (this) { TaskStatus.inProgress => 'in_progress', _ => name };
  String get label => switch (this) {
        TaskStatus.pending => 'Pendiente',
        TaskStatus.inProgress => 'En proceso',
        TaskStatus.completed => 'Terminada',
        TaskStatus.cancelled => 'Cancelada'
      };
  static TaskStatus fromValue(Object? value) => switch (value) {
        'in_progress' => TaskStatus.inProgress,
        'completed' => TaskStatus.completed,
        'cancelled' => TaskStatus.cancelled,
        _ => TaskStatus.pending
      };
}

class ProjectTask {
  const ProjectTask(
      {required this.id,
      required this.projectId,
      this.objectiveId,
      this.activityId,
      required this.title,
      required this.description,
      required this.assignedUserIds,
      required this.priority,
      required this.status,
      required this.dueDate,
      required this.createdBy,
      this.scheduledStart,
      this.scheduledEnd,
      this.progressPercentage = 0,
      this.weight,
      this.objectivesCount = 0,
      this.completedAt,
      this.completedBy,
      this.createdAt,
      this.updatedAt,
      this.projectName,
      this.projectNumber,
      this.objectiveTitle,
      this.activityTitle,
      this.hiddenFromManagers = false,
      this.hiddenFromSupervisors = false});
  final String id, projectId, title, description, createdBy;

  /// Null only for tasks created before HU 3.6.1.
  final String? objectiveId, activityId;
  final num progressPercentage;
  /// Null marks a legacy task with a weight pending configuration.
  final num? weight;
  final int objectivesCount;
  final List<String> assignedUserIds;
  final TaskPriority priority;
  final TaskStatus status;
  final DateTime dueDate;
  /// Optional execution window. It is deliberately separate from [dueDate].
  final Timestamp? scheduledStart, scheduledEnd;
  final Timestamp? completedAt, createdAt, updatedAt;
  final String? completedBy;
  /// Present only in the worker-safe task projection.
  final String? projectName, projectNumber, objectiveTitle, activityTitle;
  bool get isActive => status != TaskStatus.cancelled;

  /// Visibilidad que decide el Admin por tarea. Por defecto la ven todos los
  /// gestores y supervisores de la obra.
  final bool hiddenFromManagers, hiddenFromSupervisors;

  /// Si [role] ve la tarea. Admin siempre; el trabajador ve las suyas por su
  /// propia proyección.
  bool visibleTo(UserRoleName? role) => switch (role) {
        'manager' => !hiddenFromManagers,
        'supervisor' => !hiddenFromSupervisors,
        _ => true,
      };

  factory ProjectTask.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data()!;
    return ProjectTask(
        // worker_task_views use `{workerId}_{taskId}` as their document ID so
        // that every worker receives an isolated projection.  Navigation must
        // still use the original task ID; otherwise a second read would look
        // for `{workerId}_{workerId}_{taskId}` and fail.
        id: data['taskId'] as String? ?? doc.id,
        projectId: data['projectId'] as String? ?? '',
        objectiveId: data['objectiveId'] as String?,
        activityId: data['activityId'] as String?,
        title: data['title'] as String? ?? '',
        description: data['description'] as String? ?? '',
        assignedUserIds:
            List<String>.from(data['assignedUserIds'] as List? ?? const []),
        priority: TaskPriorityX.fromValue(data['priority']),
        status: TaskStatusX.fromValue(data['status']),
        dueDate: (data['dueDate'] as Timestamp?)?.toDate() ?? DateTime.now(),
        scheduledStart: data['scheduledStart'] as Timestamp?,
        scheduledEnd: data['scheduledEnd'] as Timestamp?,
        completedAt: data['completedAt'] as Timestamp?,
        completedBy: data['completedBy'] as String?,
        progressPercentage: data['progressPercentage'] as num? ?? 0,
        weight: (data['weight'] as num?)?.clamp(0, 100),
        objectivesCount: data['objectivesCount'] as int? ?? 0,
        createdBy: data['createdBy'] as String? ?? '',
        projectName: data['projectName'] as String?,
        projectNumber: data['projectNumber'] as String?,
        objectiveTitle: data['objectiveTitle'] as String?,
        activityTitle: data['activityTitle'] as String?,
        hiddenFromManagers: data['hiddenFromManagers'] as bool? ?? false,
        hiddenFromSupervisors: data['hiddenFromSupervisors'] as bool? ?? false,
        createdAt: data['createdAt'] as Timestamp?,
        updatedAt: data['updatedAt'] as Timestamp?);
  }

  Map<String, dynamic> toFirestore() => {
        'projectId': projectId,
        if (objectiveId != null) 'objectiveId': objectiveId,
        if (activityId != null) 'activityId': activityId,
        'title': title,
        'description': description,
        'assignedUserIds': assignedUserIds,
        'priority': priority.value,
        'status': status.value,
        'dueDate': Timestamp.fromDate(dueDate),
        'scheduledStart': scheduledStart,
        'scheduledEnd': scheduledEnd,
        'completedAt': completedAt,
        'completedBy': completedBy,
        'progressPercentage': progressPercentage,
        if (weight != null) 'weight': weight,
        'objectivesCount': objectivesCount,
        'createdBy': createdBy,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      };
}

class TaskDraft {
  const TaskDraft(
      {required this.title,
      required this.description,
      required this.assignedUserIds,
      required this.priority,
      required this.dueDate,
      this.scheduledStart,
      this.scheduledEnd,
      this.objectives = const [],
      this.objectiveId,
      this.activityId,
      this.weight,
      this.hiddenFromManagers = false,
      this.hiddenFromSupervisors = false,
      this.workerPayAmount});
  final String title, description;
  /// Solo Admin puede ocultar una tarea a gestores o supervisores.
  final bool hiddenFromManagers, hiddenFromSupervisors;

  /// Valor que se le paga al trabajador por la tarea (opcional, solo Admin).
  /// Se guarda aparte, en `task_payments`, porque Gestor y Supervisor leen
  /// las tareas.
  final num? workerPayAmount;
  final List<String> assignedUserIds;
  final TaskPriority priority;
  final DateTime dueDate;
  final DateTime? scheduledStart, scheduledEnd;
  final List<TaskObjectiveDraft> objectives;
  final String? objectiveId, activityId;
  final num? weight;

  String? validateHierarchy() {
    if (objectiveId == null || objectiveId!.isEmpty) {
      return 'La tarea debe pertenecer a un objetivo.';
    }
    if (activityId == null || activityId!.isEmpty) {
      return 'La tarea debe pertenecer a una actividad.';
    }
    return null;
  }

  String? validateSchedule() {
    if (scheduledStart != null &&
        scheduledEnd != null &&
        scheduledEnd!.isBefore(scheduledStart!)) {
      return 'La hora de fin no puede ser anterior a la hora de inicio.';
    }
    if (scheduledStart != null && dueDate.isBefore(scheduledStart!)) {
      return 'La fecha límite no puede ser anterior al inicio programado.';
    }
    return null;
  }

  String? validateWeight() =>
      weight != null && (weight! <= 0 || weight! > 100)
          ? 'El peso debe ser mayor que 0 y menor o igual a 100.'
          : null;

  String? validateObjectives() {
    if (objectives.isEmpty) return 'La tarea debe tener al menos un objetivo.';
    for (final objective in objectives) {
      final error = objective.validate();
      if (error != null) return error;
    }
    if (!TaskObjectiveCalculation.hasValidConfiguration(objectives)) {
      return 'Los objetivos de la tarea deben sumar 100%.';
    }
    return null;
  }
}
