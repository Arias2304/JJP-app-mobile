import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/errors/app_error_mapper.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loader.dart';
import '../../users/domain/user_profile.dart';
import '../domain/internal_progress.dart';
import '../domain/project.dart';
import '../domain/project_activity.dart';
import '../domain/project_objective.dart';
import '../domain/project_policy.dart';
import '../domain/project_task.dart';
import '../domain/task_objective.dart' show TaskObjectiveStatus;
import 'project_providers.dart';

/// Todas las actividades de la obra, juntando las de cada objetivo (usa la
/// misma consulta e índice que la pantalla del objetivo).
final projectAllActivitiesProvider = Provider.autoDispose
    .family<AsyncValue<List<ProjectActivity>>, String>((ref, projectId) {
  final objectives = ref.watch(projectObjectivesProvider(projectId));
  return objectives.whenData((list) => [
        for (final objective in list)
          ...ref
                  .watch(projectActivitiesProvider(
                      (objectiveId: objective.id, projectId: projectId)))
                  .valueOrNull ??
              const <ProjectActivity>[]
      ]);
});

bool _activityDone(ProjectActivity activity, num progress) =>
    progress >= 100 || activity.status == TaskObjectiveStatus.completed;

Map<String, List<ProjectTask>> _tasksByActivity(List<ProjectTask> tasks) {
  final map = <String, List<ProjectTask>>{};
  for (final task in tasks) {
    final id = task.activityId;
    if (id != null) (map[id] ??= []).add(task);
  }
  return map;
}

num _objectiveProgress(List<ProjectActivity> activities,
        Map<String, List<ProjectTask>> tasks) =>
    InternalProgressCalculation.displayProgress(activities.map((activity) => (
          weight: activity.weight,
          progress: InternalProgressCalculation.activityDisplayProgress(
              activity, tasks[activity.id] ?? const [])
        )));

String _percent(num value) => '${value.clamp(0, 100).round()} %';

/// Avance de la obra calculado con las actividades creadas:
/// "X % · N de M actividades terminadas".
class ProjectActivitiesProgressSummary extends ConsumerWidget {
  const ProjectActivitiesProgressSummary({required this.project, super.key});
  final Project project;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final objectives =
        ref.watch(projectObjectivesProvider(project.id)).valueOrNull ??
            const <ProjectObjective>[];
    final activities =
        ref.watch(projectAllActivitiesProvider(project.id)).valueOrNull ??
            const <ProjectActivity>[];
    final tasks = _tasksByActivity(
        ref.watch(projectTasksProvider(project.id)).valueOrNull ?? const []);
    final progress = InternalProgressCalculation.displayProgress(
        objectives.map((objective) => (
              weight: objective.weight,
              progress: _objectiveProgress(
                  activities
                      .where((a) => a.objectiveId == objective.id)
                      .toList(),
                  tasks)
            )));
    final done = activities
        .where((a) => _activityDone(a,
            InternalProgressCalculation.activityDisplayProgress(
                a, tasks[a.id] ?? const [])))
        .length;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 14),
      LinearProgressIndicator(
          value: progress.clamp(0, 100) / 100,
          minHeight: 10,
          borderRadius: BorderRadius.circular(8),
          backgroundColor: AppColors.soft,
          valueColor: const AlwaysStoppedAnimation(AppColors.accent)),
      const SizedBox(height: 7),
      Text(
          '${_percent(progress)} · $done de ${activities.length} actividades terminadas',
          style: const TextStyle(fontSize: 12, color: AppColors.muted)),
    ]);
  }
}

/// Objetivos (capítulos de la cotización) desplegables con sus actividades
/// y el avance de cada una. Tocar una actividad abre sus tareas y los avances
/// que reportan trabajador y supervisor.
class ProjectProgressTree extends ConsumerWidget {
  const ProjectProgressTree(
      {required this.project, required this.title, super.key});
  final Project project;
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    final objectives = ref.watch(projectObjectivesProvider(project.id));
    final tasks = _tasksByActivity(
        ref.watch(projectTasksProvider(project.id)).valueOrNull ?? const []);
    final showPercent =
        user?.role == UserRole.admin || user?.role == UserRole.manager;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
          padding: const EdgeInsets.only(top: 20, bottom: 4),
          child: Row(children: [
            Expanded(
                child: Text(title,
                    style: Theme.of(context).textTheme.titleMedium)),
            if (user != null && ProjectPolicy.canCreateObjective(user))
              TextButton.icon(
                  onPressed: () =>
                      context.push('/projects/${project.id}/objectives/new'),
                  icon: const Icon(Icons.add),
                  label: const Text('Objetivo')),
          ])),
      const Text(
          'Toca un objetivo para ver sus actividades y una actividad para ver sus tareas y avances.',
          style: TextStyle(color: AppColors.muted, fontSize: 12)),
      const SizedBox(height: 6),
      objectives.when(
          loading: () => const AppLoader(),
          error: (error, _) => Text(AppErrorMapper.message(error),
              style: const TextStyle(color: AppColors.danger)),
          data: (list) => list.isEmpty
              ? const AppCard(
                  child: Text('No hay objetivos registrados.',
                      style: TextStyle(color: AppColors.muted)))
              : Column(
                  children: list
                      .map((objective) => _ObjectiveTile(
                          project: project,
                          objective: objective,
                          tasks: tasks,
                          showPercent: showPercent))
                      .toList())),
    ]);
  }
}

class _ObjectiveTile extends ConsumerWidget {
  const _ObjectiveTile(
      {required this.project,
      required this.objective,
      required this.tasks,
      required this.showPercent});
  final Project project;
  final ProjectObjective objective;
  final Map<String, List<ProjectTask>> tasks;
  final bool showPercent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    final activities = ref.watch(projectActivitiesProvider(
        (objectiveId: objective.id, projectId: project.id)));
    final list = activities.valueOrNull ?? const <ProjectActivity>[];
    final progress = _objectiveProgress(list, tasks);
    final done = list
        .where((a) => _activityDone(a,
            InternalProgressCalculation.activityDisplayProgress(
                a, tasks[a.id] ?? const [])))
        .length;
    final canManage =
        user != null && ProjectPolicy.canManageTasks(user, project);
    final base = '/projects/${project.id}/objectives/${objective.id}';
    return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 10),
                shape: const Border(),
                collapsedShape: const Border(),
                title: Text(objective.title,
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 14)),
                subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 4),
                      Text(
                          '${showPercent ? '${_percent(progress)} · ' : ''}$done de ${list.length} actividades terminadas',
                          style: const TextStyle(
                              fontSize: 11, color: AppColors.muted)),
                      if (showPercent) ...[
                        const SizedBox(height: 5),
                        _Bar(progress),
                      ],
                    ]),
                children: [
                  if (activities.isLoading && list.isEmpty)
                    const Padding(
                        padding: EdgeInsets.all(8),
                        child: LinearProgressIndicator()),
                  if (!activities.isLoading && list.isEmpty)
                    const Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Text('No hay actividades registradas.',
                            style: TextStyle(
                                color: AppColors.muted, fontSize: 12))),
                  ...list.map((activity) => _ActivityRow(
                      activity: activity,
                      tasks: tasks[activity.id] ?? const [],
                      showPercent: showPercent,
                      onTap: () =>
                          context.push('$base/activities/${activity.id}'))),
                  Row(children: [
                    if (canManage)
                      TextButton.icon(
                          onPressed: () =>
                              context.push('$base/activities/new'),
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Actividad')),
                    const Spacer(),
                    if (user?.role == UserRole.admin)
                      TextButton(
                          onPressed: () => context.push(base),
                          child: const Text('Ver objetivo')),
                  ]),
                ])));
  }
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow(
      {required this.activity,
      required this.tasks,
      required this.showPercent,
      required this.onTap});
  final ProjectActivity activity;
  final List<ProjectTask> tasks;
  final bool showPercent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final progress =
        InternalProgressCalculation.activityDisplayProgress(activity, tasks);
    final active =
        tasks.where((task) => task.status != TaskStatus.cancelled).toList();
    final completed =
        active.where((task) => task.status == TaskStatus.completed).length;
    return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            child: Row(children: [
              Icon(
                  _activityDone(activity, progress)
                      ? Icons.check_circle
                      : Icons.radio_button_unchecked,
                  size: 20,
                  color: _activityDone(activity, progress)
                      ? AppColors.green
                      : AppColors.muted),
              const SizedBox(width: 10),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(activity.title,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 13)),
                    const SizedBox(height: 3),
                    Text(
                        '${showPercent ? '${_percent(progress)} · ' : ''}$completed de ${active.length} tareas terminadas',
                        style: const TextStyle(
                            fontSize: 11, color: AppColors.muted)),
                    if (showPercent) ...[
                      const SizedBox(height: 4),
                      _Bar(progress, height: 5),
                    ],
                  ])),
              const Icon(Icons.chevron_right, color: AppColors.muted),
            ])));
  }
}

class _Bar extends StatelessWidget {
  const _Bar(this.progress, {this.height = 6});
  final num progress;
  final double height;
  @override
  Widget build(BuildContext context) => LinearProgressIndicator(
      value: progress.clamp(0, 100) / 100,
      minHeight: height,
      borderRadius: BorderRadius.circular(8),
      backgroundColor: AppColors.soft,
      valueColor: const AlwaysStoppedAnimation(AppColors.accent));
}
