import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../progress_reports/domain/task_progress_report.dart';
import '../../projects/domain/project_task.dart';
import '../../users/domain/user_profile.dart';
import '../../project_timeline/domain/project_timeline_event.dart';
import '../../operational_tasks/domain/operational_task.dart';
import '../../operational_tasks/presentation/operational_task_providers.dart';
import '../../notifications/presentation/notification_providers.dart';
import '../../projects/presentation/project_providers.dart';
import '../data/dashboard_repository.dart';
import '../domain/dashboard_summary.dart';

/// Admin consulta las tareas de todas las obras: se descartan las de obras
/// eliminadas (borrado lógico), que ya no aparecen en ninguna lista y
/// dejaban contadores como "Tareas vencidas" sin nada que mostrar.
Set<String>? activeProjectIdsForAdmin(Ref ref, UserProfile actor) {
  if (actor.role != UserRole.admin) return null;
  final projects = ref.watch(projectsProvider).valueOrNull;
  return projects?.map((project) => project.id).toSet();
}

final dashboardTasksProvider =
    StreamProvider.autoDispose<List<ProjectTask>>((ref) {
  final actor = ref.watch(currentUserProvider);
  if (actor == null) return Stream.value(const []);
  final projectIds = actor.role == UserRole.worker
      ? const <String>[]
      : (ref.watch(projectsProvider).valueOrNull ?? const [])
          .map((project) => project.id)
          .toList();
  final active = activeProjectIdsForAdmin(ref, actor);
  return ref.watch(dashboardRepositoryProvider).watchTasks(actor, projectIds).map(
      (tasks) => active == null
          ? tasks
          : tasks.where((task) => active.contains(task.projectId)).toList());
});

final dashboardRecentReportsProvider =
    StreamProvider.autoDispose<List<TaskProgressReport>>((ref) {
  final actor = ref.watch(currentUserProvider);
  if (actor == null) return Stream.value(const []);
  final projectIds = actor.role == UserRole.worker
      ? const <String>[]
      : (ref.watch(projectsProvider).valueOrNull ?? const [])
          .map((project) => project.id)
          .toList();
  return ref
      .watch(dashboardRepositoryProvider)
      .watchRecentReports(actor, projectIds);
});

final dashboardPendingReportsProvider =
    StreamProvider.autoDispose<List<TaskProgressReport>>((ref) {
  final actor = ref.watch(currentUserProvider);
  if (actor == null) return Stream.value(const []);
  if (actor.role == UserRole.worker || actor.role == UserRole.client) {
    return Stream.value(const []);
  }
  final projects = ref.watch(projectsProvider).valueOrNull ?? const [];
  final active = activeProjectIdsForAdmin(ref, actor);
  return ref
      .watch(dashboardRepositoryProvider)
      .watchPendingReports(actor, projects.map((project) => project.id).toList())
      .map((reports) => active == null
          ? reports
          : reports.where((r) => active.contains(r.projectId)).toList());
});

final dashboardTimelineProvider =
    StreamProvider.autoDispose<List<ProjectTimelineEvent>>((ref) {
  final actor = ref.watch(currentUserProvider);
  if (actor == null) return Stream.value(const []);
  if (actor.role != UserRole.admin && actor.role != UserRole.manager) {
    return Stream.value(const []);
  }
  final projects = ref.watch(projectsProvider).valueOrNull ?? const [];
  return ref.watch(dashboardRepositoryProvider).watchRecentTimeline(
      actor, projects.map((project) => project.id).toList());
});

final dashboardInternalProgressProvider =
    StreamProvider.autoDispose<Map<String, num>>((ref) {
  final actor = ref.watch(currentUserProvider);
  if (actor == null) return Stream.value(const {});
  if (actor.role != UserRole.admin && actor.role != UserRole.manager) {
    return Stream.value(const {});
  }
  final projects = ref.watch(projectsProvider).valueOrNull ?? const [];
  return ref.watch(dashboardRepositoryProvider).watchInternalProgress(
      actor, projects.map((project) => project.id).toList());
});

/// Role-scoped composition; no widget queries Firestore to calculate a card.
final dashboardSummaryProvider =
    Provider.autoDispose<AsyncValue<DashboardSummary>>((ref) {
  final actor = ref.watch(currentUserProvider);
  if (actor?.role == null) return const AsyncLoading();
  final role = actor!.role!;
  final isWorker = role == UserRole.worker;
  final values = <AsyncValue<Object?>>[
    if (!isWorker) ref.watch(projectsProvider),
    ref.watch(dashboardTasksProvider),
    ref.watch(dashboardRecentReportsProvider),
    if (!isWorker) ref.watch(dashboardPendingReportsProvider),
    ref.watch(myOperationalTasksProvider),
    if (!isWorker) ref.watch(pendingOperationalReviewsProvider),
    if (!isWorker) ref.watch(dashboardTimelineProvider),
    if (!isWorker) ref.watch(dashboardInternalProgressProvider),
    ref.watch(unreadNotificationsCountProvider),
  ];
  final error = values.where((value) => value.hasError).firstOrNull;
  if (error != null) return AsyncError(error.error!, error.stackTrace!);
  if (values.any((value) => value.isLoading)) return const AsyncLoading();
  return AsyncData(DashboardSummary(
    role: role,
    projects: isWorker
        ? const []
        : ref.read(projectsProvider).valueOrNull ?? const [],
    tasks: ref.read(dashboardTasksProvider).valueOrNull ?? const [],
    reports: ref.read(dashboardRecentReportsProvider).valueOrNull ?? const [],
    pendingReports: isWorker
        ? const []
        : ref.read(dashboardPendingReportsProvider).valueOrNull ?? const [],
    operationalTasks: ref.read(myOperationalTasksProvider).valueOrNull ??
        const <OperationalTask>[],
    pendingOperationalReviews: isWorker
        ? const <OperationalTask>[]
        : ref.read(pendingOperationalReviewsProvider).valueOrNull ??
            const <OperationalTask>[],
    timeline: isWorker
        ? const []
        : ref.read(dashboardTimelineProvider).valueOrNull ?? const [],
    internalProgress: isWorker
        ? const {}
        : ref.read(dashboardInternalProgressProvider).valueOrNull ?? const {},
    unreadNotifications:
        ref.read(unreadNotificationsCountProvider).valueOrNull ?? 0,
  ));
});
