import '../../operational_tasks/domain/operational_task.dart';
import '../../projects/domain/project_task.dart';

/// A read-only representation used by the calendar.  It is intentionally not
/// serialized: the source collections remain `tasks` and `operational_tasks`.
enum CalendarSourceType { projectTask, operationalTask }

enum CalendarItemTypeFilter { all, projectTasks, operationalTasks }

enum CalendarStatusFilter {
  all,
  pending,
  inProgress,
  pendingReview,
  completed,
  rejected,
  cancelled,
}

extension CalendarItemTypeFilterX on CalendarItemTypeFilter {
  String get label => switch (this) {
        CalendarItemTypeFilter.all => 'Todas',
        CalendarItemTypeFilter.projectTasks => 'Obra',
        CalendarItemTypeFilter.operationalTasks => 'Operativas',
      };
}

extension CalendarStatusFilterX on CalendarStatusFilter {
  String get label => switch (this) {
        CalendarStatusFilter.all => 'Todos',
        CalendarStatusFilter.pending => 'Pendientes',
        CalendarStatusFilter.inProgress => 'En curso',
        CalendarStatusFilter.pendingReview => 'Pendientes de revisión',
        CalendarStatusFilter.completed => 'Completadas',
        CalendarStatusFilter.rejected => 'Rechazadas',
        CalendarStatusFilter.cancelled => 'Canceladas',
      };
}

class CalendarFilters {
  const CalendarFilters({
    this.type = CalendarItemTypeFilter.all,
    this.status = CalendarStatusFilter.all,
    this.projectId,
  });

  final CalendarItemTypeFilter type;
  final CalendarStatusFilter status;
  final String? projectId;

  CalendarFilters copyWith({
    CalendarItemTypeFilter? type,
    CalendarStatusFilter? status,
    String? projectId,
    bool clearProject = false,
  }) =>
      CalendarFilters(
        type: type ?? this.type,
        status: status ?? this.status,
        projectId: clearProject ? null : projectId ?? this.projectId,
      );

  bool allows(CalendarItem item) {
    if (type == CalendarItemTypeFilter.projectTasks &&
        item.sourceType != CalendarSourceType.projectTask) {
      return false;
    }
    if (type == CalendarItemTypeFilter.operationalTasks &&
        item.sourceType != CalendarSourceType.operationalTask) {
      return false;
    }
    if (projectId != null && item.projectId != projectId) {
      return false;
    }
    return switch (status) {
      CalendarStatusFilter.all => true,
      CalendarStatusFilter.pending => item.status == 'pending',
      CalendarStatusFilter.inProgress => item.status == 'in_progress',
      CalendarStatusFilter.pendingReview => item.status == 'pending_review',
      CalendarStatusFilter.completed =>
        item.status == 'completed' || item.status == 'approved',
      CalendarStatusFilter.rejected => item.status == 'rejected',
      CalendarStatusFilter.cancelled => item.status == 'cancelled',
    };
  }
}

class CalendarItem {
  const CalendarItem({
    required this.id,
    required this.sourceType,
    required this.sourceId,
    required this.title,
    required this.description,
    required this.assignedUserIds,
    required this.priority,
    required this.status,
    this.projectId,
    this.activityId,
    this.scheduledStart,
    this.scheduledEnd,
    this.dueDate,
  });

  /// [id] is namespaced so IDs from the two Firestore collections never
  /// collide while merging streams.
  final String id, sourceId, title, description, priority, status;
  final CalendarSourceType sourceType;
  final String? projectId, activityId;
  final List<String> assignedUserIds;
  final DateTime? scheduledStart, scheduledEnd, dueDate;

  /// Scheduled time wins over due date, as specified by the calendar UX.
  DateTime? get effectiveDate => scheduledStart ?? dueDate;
  bool get hasSchedule => scheduledStart != null;
  String get sourceLabel =>
      sourceType == CalendarSourceType.projectTask ? 'OBRA' : 'OPERATIVA';

  factory CalendarItem.fromProjectTask(ProjectTask task) => CalendarItem(
        id: 'project:${task.id}',
        sourceType: CalendarSourceType.projectTask,
        sourceId: task.id,
        title: task.title,
        description: task.description,
        projectId: task.projectId,
        activityId: task.activityId,
        assignedUserIds: task.assignedUserIds,
        priority: task.priority.label,
        status: task.status.value,
        scheduledStart: task.scheduledStart?.toDate(),
        scheduledEnd: task.scheduledEnd?.toDate(),
        dueDate: task.dueDate,
      );

  factory CalendarItem.fromOperationalTask(OperationalTask task) =>
      CalendarItem(
        id: 'operational:${task.id}',
        sourceType: CalendarSourceType.operationalTask,
        sourceId: task.id,
        title: task.title,
        description: task.description,
        projectId: task.projectId,
        assignedUserIds: [task.assignedTo, task.assignedBy]
            .where((id) => id.isNotEmpty)
            .toSet()
            .toList(),
        priority: task.priority.label,
        status: task.status.value,
        scheduledStart: task.scheduledStart?.toDate(),
        scheduledEnd: task.scheduledEnd?.toDate(),
        dueDate: task.dueDate?.toDate(),
      );
}
