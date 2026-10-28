import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../progress_reports/domain/task_progress_report.dart';
import '../../projects/domain/project_task.dart';
import '../../projects/presentation/project_providers.dart';
import '../data/dashboard_repository.dart';

final dashboardTasksProvider =
    StreamProvider.autoDispose<List<ProjectTask>>((ref) {
  final actor = ref.watch(currentUserProvider);
  final projects = ref.watch(projectsProvider).valueOrNull ?? const [];
  if (actor == null) return Stream.value(const []);
  return ref
      .watch(dashboardRepositoryProvider)
      .watchTasks(actor, projects.map((project) => project.id).toList());
});

final dashboardRecentReportsProvider =
    StreamProvider.autoDispose<List<TaskProgressReport>>((ref) {
  final actor = ref.watch(currentUserProvider);
  final projects = ref.watch(projectsProvider).valueOrNull ?? const [];
  if (actor == null) return Stream.value(const []);
  return ref.watch(dashboardRepositoryProvider).watchRecentReports(
      actor, projects.map((project) => project.id).toList());
});

final dashboardPendingReportsProvider =
    StreamProvider.autoDispose<List<TaskProgressReport>>((ref) {
  final actor = ref.watch(currentUserProvider);
  final projects = ref.watch(projectsProvider).valueOrNull ?? const [];
  if (actor == null) return Stream.value(const []);
  return ref.watch(dashboardRepositoryProvider).watchPendingReports(
      actor, projects.map((project) => project.id).toList());
});
