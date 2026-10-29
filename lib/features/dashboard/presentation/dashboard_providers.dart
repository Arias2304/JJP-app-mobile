import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../progress_reports/domain/task_progress_report.dart';
import '../../projects/domain/project_task.dart';
import '../../project_timeline/domain/project_timeline_event.dart';
import '../../operational_tasks/domain/operational_task.dart';
import '../../operational_tasks/presentation/operational_task_providers.dart';
import '../../notifications/presentation/notification_providers.dart';
import '../../projects/presentation/project_providers.dart';
import '../data/dashboard_repository.dart';
import '../domain/dashboard_summary.dart';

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

final dashboardTimelineProvider =
    StreamProvider.autoDispose<List<ProjectTimelineEvent>>((ref) {
  final actor = ref.watch(currentUserProvider);
  final projects = ref.watch(projectsProvider).valueOrNull ?? const [];
  if (actor == null) return Stream.value(const []);
  return ref.watch(dashboardRepositoryProvider).watchRecentTimeline(
      actor, projects.map((project) => project.id).toList());
});

final dashboardInternalProgressProvider =
    StreamProvider.autoDispose<Map<String, num>>((ref) {
  final actor = ref.watch(currentUserProvider);
  final projects = ref.watch(projectsProvider).valueOrNull ?? const [];
  if (actor == null) return Stream.value(const {});
  return ref.watch(dashboardRepositoryProvider).watchInternalProgress(
      actor, projects.map((project) => project.id).toList());
});

/// Role-scoped composition; no widget queries Firestore to calculate a card.
final dashboardSummaryProvider = Provider.autoDispose<AsyncValue<DashboardSummary>>((ref) {
  final actor = ref.watch(currentUserProvider);
  if (actor?.role == null) return const AsyncLoading();
  final values = [
    ref.watch(projectsProvider),
    ref.watch(dashboardTasksProvider),
    ref.watch(dashboardRecentReportsProvider),
    ref.watch(dashboardPendingReportsProvider),
    ref.watch(myOperationalTasksProvider),
    ref.watch(pendingOperationalReviewsProvider),
    ref.watch(dashboardTimelineProvider),
    ref.watch(dashboardInternalProgressProvider),
    ref.watch(unreadNotificationsCountProvider),
  ];
  final error = values.where((value) => value.hasError).firstOrNull;
  if (error != null) return AsyncError(error.error!, error.stackTrace!);
  if (values.any((value) => value.isLoading)) return const AsyncLoading();
  return AsyncData(DashboardSummary(
    role: actor!.role!,
    projects: ref.read(projectsProvider).valueOrNull ?? const [],
    tasks: ref.read(dashboardTasksProvider).valueOrNull ?? const [],
    reports: ref.read(dashboardRecentReportsProvider).valueOrNull ?? const [],
    pendingReports: ref.read(dashboardPendingReportsProvider).valueOrNull ?? const [],
    operationalTasks: ref.read(myOperationalTasksProvider).valueOrNull ?? const <OperationalTask>[],
    pendingOperationalReviews: ref.read(pendingOperationalReviewsProvider).valueOrNull ?? const <OperationalTask>[],
    timeline: ref.read(dashboardTimelineProvider).valueOrNull ?? const [],
    internalProgress: ref.read(dashboardInternalProgressProvider).valueOrNull ?? const {},
    unreadNotifications: ref.read(unreadNotificationsCountProvider).valueOrNull ?? 0,
  ));
});
