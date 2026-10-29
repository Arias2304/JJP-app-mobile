import 'package:flutter_test/flutter_test.dart';
import 'package:jjp_ingenieria/features/dashboard/domain/dashboard_summary.dart';
import 'package:jjp_ingenieria/features/projects/domain/project.dart';
import 'package:jjp_ingenieria/features/projects/domain/project_task.dart';
import 'package:jjp_ingenieria/features/users/domain/user_profile.dart';

void main() {
  final now = DateTime.now();

  Project project(String id, {ProjectStatus status = ProjectStatus.started, String managerId = 'manager'}) => Project(
        id: id, projectNumber: id, name: 'Obra $id', complexName: 'Conjunto', address: 'Calle', city: 'Bogotá',
        startDate: now, estimatedEndDate: now.add(const Duration(days: 30)), managerId: managerId,
        supervisorId: 'supervisor', clientIds: const [], status: status, totalTasks: 0,
        completedTasks: 0, progressPercentage: 0, createdBy: 'admin',
      );

  ProjectTask task(String id, String projectId, DateTime dueDate, {TaskStatus status = TaskStatus.pending}) => ProjectTask(
        id: id, projectId: projectId, title: id, description: '', assignedUserIds: const ['worker'],
        priority: TaskPriority.medium, status: status, dueDate: dueDate, createdBy: 'admin',
      );

  DashboardSummary summary({required UserRole role, List<Project>? projects, List<ProjectTask>? tasks, Map<String, num>? progress}) => DashboardSummary(
        role: role, projects: projects ?? const [], tasks: tasks ?? const [], operationalTasks: const [],
        pendingOperationalReviews: const [], reports: const [], pendingReports: const [], timeline: const [],
        unreadNotifications: 0, internalProgress: progress ?? const {},
      );

  test('excludes completed projects and averages only safe internal metrics', () {
    final result = summary(
      role: UserRole.admin,
      projects: [project('a'), project('b'), project('done', status: ProjectStatus.completed)],
      progress: const {'a': 50, 'b': 70, 'done': 90},
    );
    expect(result.activeProjects.map((item) => item.id), ['a', 'b']);
    expect(result.averageInternalProgress, 60);
  });

  test('derives overdue and due-today through the shared deadline service', () {
    final result = summary(
      role: UserRole.worker,
      tasks: [
        task('old', 'a', now.subtract(const Duration(days: 1))),
        task('today', 'a', now.add(const Duration(hours: 2))),
        task('done', 'a', now.subtract(const Duration(days: 2)), status: TaskStatus.completed),
      ],
    );
    expect(result.overdueTasks.map((item) => item.id), ['old']);
    expect(result.dueTodayTasks.map((item) => item.id), ['today']);
  });

  test('does not expose internal progress in a supervisor summary', () {
    final result = summary(role: UserRole.supervisor, projects: [project('a')]);
    expect(result.internalProgress, isEmpty);
    expect(result.averageInternalProgress, 0);
  });
}
