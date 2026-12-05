import '../../operational_tasks/domain/operational_task.dart';
import '../../projects/domain/project_task.dart';
import '../../deadlines/domain/deadline_service.dart';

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

enum CalendarDeadlineFilter { all, overdue, dueToday, upcoming }

extension CalendarDeadlineFilterX on CalendarDeadlineFilter {
  String get label => switch (this) {
        CalendarDeadlineFilter.all => 'Todas',
        CalendarDeadlineFilter.overdue => 'Vencidas',
        CalendarDeadlineFilter.dueToday => 'Vencen hoy',
        CalendarDeadlineFilter.upcoming => 'Próximas',
      };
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
    this.deadline = CalendarDeadlineFilter.all,
    this.projectId,
  });

  final CalendarItemTypeFilter type;
  final CalendarStatusFilter status;
  final CalendarDeadlineFilter deadline;
  final String? projectId;

  CalendarFilters copyWith({
    CalendarItemTypeFilter? type,
    CalendarStatusFilter? status,
    CalendarDeadlineFilter? deadline,
    String? projectId,
    bool clearProject = false,
  }) =>
      CalendarFilters(
        type: type ?? this.type,
        status: status ?? this.status,
        deadline: deadline ?? this.deadline,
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
    final statusAllowed = switch (status) {
      CalendarStatusFilter.all => true,
      CalendarStatusFilter.pending => item.status == 'pending',
      CalendarStatusFilter.inProgress => item.status == 'in_progress',
      CalendarStatusFilter.pendingReview => item.status == 'pending_review',
      CalendarStatusFilter.completed =>
        item.status == 'completed' || item.status == 'approved',
      CalendarStatusFilter.rejected => item.status == 'rejected',
      CalendarStatusFilter.cancelled => item.status == 'cancelled',
    };
    if (!statusAllowed) return false;
    return switch (deadline) {
      CalendarDeadlineFilter.all => true,
      CalendarDeadlineFilter.overdue =>
        item.deadlineStatus == DeadlineStatus.overdue,
      CalendarDeadlineFilter.dueToday =>
        item.deadlineStatus == DeadlineStatus.dueToday,
      CalendarDeadlineFilter.upcoming =>
        item.deadlineStatus == DeadlineStatus.dueSoon ||
            item.deadlineStatus == DeadlineStatus.dueTomorrow ||
            item.deadlineStatus == DeadlineStatus.upcoming,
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
    this.projectName,
    this.activityId,
    this.scheduledStart,
    this.scheduledEnd,
    this.dueDate,
  });

  /// [id] is namespaced so IDs from the two Firestore collections never
  /// collide while merging streams.
  final String id, sourceId, title, description, priority, status;
  final CalendarSourceType sourceType;
  final String? projectId, projectName, activityId;
  final List<String> assignedUserIds;
  final DateTime? scheduledStart, scheduledEnd, dueDate;

  /// Scheduled time wins over due date, as specified by the calendar UX.
  DateTime? get effectiveDate => scheduledStart ?? dueDate;
  bool get hasSchedule => scheduledStart != null;
  String get sourceLabel =>
      sourceType == CalendarSourceType.projectTask ? 'OBRA' : 'OPERATIVA';
  DeadlineStatus get deadlineStatus => DeadlineService.getDeadlineStatus(
      dueDate: dueDate,
      status: status,
      taskType: sourceType == CalendarSourceType.projectTask
          ? DeadlineTaskType.projectTask
          : DeadlineTaskType.operationalTask);

  factory CalendarItem.fromProjectTask(ProjectTask task) => CalendarItem(
        id: 'project:${task.id}',
        sourceType: CalendarSourceType.projectTask,
        sourceId: task.id,
        title: task.title,
        description: task.description,
        projectId: task.projectId,
        projectName: task.projectName,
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
