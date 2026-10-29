import '../../deadlines/domain/deadline_service.dart';
import '../../operational_tasks/domain/operational_task.dart';
import '../../progress_reports/domain/task_progress_report.dart';
import '../../project_timeline/domain/project_timeline_event.dart';
import '../../projects/domain/project.dart';
import '../../projects/domain/project_task.dart';
import '../../users/domain/user_profile.dart';

/// Presentation-only aggregate. It deliberately contains no financial or
/// client-published values: callers compose it exclusively from collections
/// the active role may already read.
class DashboardSummary {
  const DashboardSummary({
    required this.role,
    required this.projects,
    required this.tasks,
    required this.operationalTasks,
    required this.pendingOperationalReviews,
    required this.reports,
    required this.pendingReports,
    required this.timeline,
    required this.unreadNotifications,
    required this.internalProgress,
  });

  final UserRole role;
  final List<Project> projects;
  final List<ProjectTask> tasks;
  final List<OperationalTask> operationalTasks;
  final List<OperationalTask> pendingOperationalReviews;
  final List<TaskProgressReport> reports;
  final List<TaskProgressReport> pendingReports;
  final List<ProjectTimelineEvent> timeline;
  final int unreadNotifications;
  /// Available only to Admin/Gestor; never populated for Supervisor/Worker.
  final Map<String, num> internalProgress;

  List<Project> get activeProjects => projects
      .where((project) => project.status != ProjectStatus.completed)
      .toList();
  List<ProjectTask> get openTasks => tasks
      .where((task) => task.status != TaskStatus.completed && task.status != TaskStatus.cancelled)
      .toList();
  List<ProjectTask> get overdueTasks => _withDeadline(DeadlineStatus.overdue);
  List<ProjectTask> get dueTodayTasks => _withDeadline(DeadlineStatus.dueToday);
  List<OperationalTask> get activeOperationalTasks => operationalTasks
      .where((task) =>
          task.status != OperationalTaskStatus.approved &&
          task.status != OperationalTaskStatus.cancelled)
      .toList();
  List<ProjectTask> get upcomingTasks {
    final items = openTasks.toList()
      ..sort((a, b) => _taskStart(a).compareTo(_taskStart(b)));
    return items.take(5).toList();
  }
  int get averageInternalProgress {
    if (internalProgress.isEmpty) return 0;
    final values = activeProjects
        .map((project) => internalProgress[project.id])
        .whereType<num>()
        .toList();
    if (values.isEmpty) return 0;
    return (values.fold<num>(0, (total, value) => total + value) / values.length).round();
  }
  int get reportsInReview => reports
      .where((report) => report.status != TaskProgressReportStatus.approved)
      .length;

  List<ProjectTask> _withDeadline(DeadlineStatus expected) => openTasks.where((task) =>
      DeadlineService.getDeadlineStatus(
        dueDate: task.dueDate,
        status: task.status.value,
        taskType: DeadlineTaskType.projectTask,
      ) == expected).toList();

  static DateTime _taskStart(ProjectTask task) =>
      task.scheduledStart?.toDate() ?? task.dueDate;
}

class DashboardAttention {
  const DashboardAttention({required this.project, required this.message, required this.overdue});
  final Project project;
  final String message;
  final int overdue;
}

List<DashboardAttention> dashboardAttention(DashboardSummary summary) {
  if (summary.role != UserRole.admin && summary.role != UserRole.manager) return const [];
  final entries = <DashboardAttention>[];
  for (final project in summary.activeProjects) {
    final overdue = summary.overdueTasks.where((task) => task.projectId == project.id).length;
    final pending = summary.pendingReports.where((report) => report.projectId == project.id).length;
    if (overdue > 0 || pending > 0 || project.managerId.isEmpty) {
      final message = overdue > 0
          ? '$overdue tarea${overdue == 1 ? '' : 's'} vencida${overdue == 1 ? '' : 's'}'
          : pending > 0
              ? '$pending avance${pending == 1 ? '' : 's'} pendiente${pending == 1 ? '' : 's'}'
              : 'Sin gestor asignado';
      entries.add(DashboardAttention(project: project, message: message, overdue: overdue));
    }
  }
  entries.sort((a, b) => b.overdue.compareTo(a.overdue));
  return entries.take(5).toList();
}
