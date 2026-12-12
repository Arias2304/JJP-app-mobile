import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_error_state.dart';
import '../domain/project_timeline_event.dart';
import '../data/project_timeline_repository.dart';
import 'project_timeline_providers.dart';

/// Historial de la obra, plegado por defecto (QA 2026-12-12). Los eventos
/// solo se consultan cuando se despliega.
class ProjectTimelineSection extends StatelessWidget {
  const ProjectTimelineSection({required this.projectId, super.key});
  final String projectId;

  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(top: 20),
      child: AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 12),
              shape: const Border(),
              collapsedShape: const Border(),
              leading: const Icon(Icons.history),
              title: Text('Historial',
                  style: Theme.of(context).textTheme.titleMedium),
              subtitle: const Text('Toca para ver los eventos de la obra',
                  style: TextStyle(fontSize: 11, color: AppColors.muted)),
              children: [_TimelineBody(projectId: projectId)])));
}

class _TimelineBody extends ConsumerWidget {
  const _TimelineBody({required this.projectId});
  final String projectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(timelineFilterProvider(projectId));
    final events = ref.watch(projectTimelineProvider(projectId));
    final extra = ref.watch(timelineExtraEventsProvider(projectId));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(
        children: TimelineFilter.values.map((item) => Padding(
          padding: const EdgeInsets.only(right: 6),
          child: ChoiceChip(
            label: Text(_filterLabel(item)), selected: filter == item,
            onSelected: (_) => ref.read(timelineFilterProvider(projectId).notifier).state = item,
          ),
        )).toList(),
      )),
      const SizedBox(height: 8),
      events.when(
        loading: () => const Center(child: Padding(padding: EdgeInsets.all(18), child: CircularProgressIndicator())),
        error: (error, _) => AppErrorState(
          error: error,
          title: 'No fue posible cargar el historial.',
          onRetry: () => ref.invalidate(projectTimelineProvider(projectId)),
        ),
        data: (firstPage) {
          final seen = firstPage.map((event) => event.id).toSet();
          final all = [...firstPage, ...extra.where((event) => !seen.contains(event.id))];
          final items = all
              .where((event) => matchesTimelineFilter(event, filter))
              .toList();
          if (items.isEmpty) {
            return const AppCard(child: Padding(
            padding: EdgeInsets.all(14), child: Text('Aún no hay eventos para esta obra.')));
          }
          String? day;
          return Column(children: [
            ...items.map((event) {
            final currentDay = _day(event.createdAt?.toDate());
            final showDay = currentDay != day;
            day = currentDay;
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (showDay) Padding(padding: const EdgeInsets.only(top: 12, bottom: 5),
                  child: Text(currentDay, style: const TextStyle(fontWeight: FontWeight.w800))),
              _TimelineItem(event: event),
            ]);
            }),
            if (firstPage.length >= 30 && firstPage.last.createdAt != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.expand_more), label: const Text('Cargar más'),
                  onPressed: () => _loadMore(ref, firstPage, extra),
                ),
              ),
          ]);
        },
      ),
    ]);
  }

  Future<void> _loadMore(WidgetRef ref, List<ProjectTimelineEvent> firstPage,
      List<ProjectTimelineEvent> extra) async {
    final cursor = (extra.isNotEmpty ? extra.last : firstPage.last).createdAt;
    if (cursor == null) return;
    final page = await ref.read(projectTimelineRepositoryProvider)
        .getNextPageAfter(projectId, cursor);
    final known = {...firstPage.map((event) => event.id), ...extra.map((event) => event.id)};
    ref.read(timelineExtraEventsProvider(projectId).notifier).state = [
      ...extra, ...page.where((event) => known.add(event.id)),
    ];
  }

  static String _filterLabel(TimelineFilter filter) => switch (filter) {
    TimelineFilter.all => 'Todos', TimelineFilter.project => 'Obra',
    TimelineFilter.tasks => 'Tareas', TimelineFilter.progress => 'Avances',
    TimelineFilter.approvals => 'Aprobaciones', TimelineFilter.client => 'Cliente',
  };
  static String _day(DateTime? date) {
    if (date == null) return 'Ahora';
    final today = DateUtils.dateOnly(DateTime.now());
    final value = DateUtils.dateOnly(date);
    if (value == today) return 'Hoy';
    if (value == today.subtract(const Duration(days: 1))) return 'Ayer';
    const months = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio',
      'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];
    return '${date.day} de ${months[date.month - 1]}';
  }
}

class _TimelineItem extends StatelessWidget {
  const _TimelineItem({required this.event});
  final ProjectTimelineEvent event;
  @override
  Widget build(BuildContext context) {
    final date = event.createdAt?.toDate();
    final time = date == null ? 'Ahora' :
        '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
    return IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(width: 42, child: Column(children: [
        Icon(_icon(event.type), color: _color(event.type), size: 21),
        Expanded(child: Container(width: 2, color: AppColors.soft)),
      ])),
      Expanded(child: Padding(padding: const EdgeInsets.only(bottom: 12), child: InkWell(
        onTap: () => _open(context, event), borderRadius: BorderRadius.circular(12),
        child: AppCard(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [Expanded(child: Text(event.title, style: const TextStyle(fontWeight: FontWeight.w800))), Text(time, style: const TextStyle(fontSize: 12, color: AppColors.muted))]),
            const SizedBox(height: 4), Text(event.description),
            const SizedBox(height: 5), Text(event.actorDisplayName, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          ],
        )),
      ))),
    ]));
  }
  static IconData _icon(ProjectTimelineEventType type) => switch (type) {
    ProjectTimelineEventType.progressRejected || ProjectTimelineEventType.operationalTaskRejected => Icons.cancel_outlined,
    ProjectTimelineEventType.progressApprovedSupervisor || ProjectTimelineEventType.progressApprovedManager || ProjectTimelineEventType.progressApprovedAdmin || ProjectTimelineEventType.operationalTaskApproved => Icons.check_circle_outline,
    ProjectTimelineEventType.progressSubmitted => Icons.camera_alt_outlined,
    ProjectTimelineEventType.clientProgressPublished || ProjectTimelineEventType.clientMilestonePublished || ProjectTimelineEventType.clientMediaPublished => Icons.visibility_outlined,
    ProjectTimelineEventType.financialsUpdated => Icons.account_balance_wallet_outlined,
    ProjectTimelineEventType.objectiveCreated => Icons.flag_outlined,
    ProjectTimelineEventType.activityCreated => Icons.construction_outlined,
    ProjectTimelineEventType.taskCreated || ProjectTimelineEventType.taskAssigned || ProjectTimelineEventType.taskCompleted => Icons.checklist_outlined,
    _ => Icons.home_outlined,
  };
  static void _open(BuildContext context, ProjectTimelineEvent event) {
    final taskId = event.metadata['taskId'] as String?;
    if (event.entityType == TimelineEntityType.operationalTask) {
      context.push('/operational-tasks/${event.entityId}');
    } else if (event.entityType == TimelineEntityType.task) {
      context.push('/projects/${event.projectId}/tasks/${event.entityId}');
    } else if (event.entityType == TimelineEntityType.progressReport && taskId != null) {
      context.push('/projects/${event.projectId}/tasks/$taskId/progress-reports/${event.entityId}');
    }
  }
  static Color _color(ProjectTimelineEventType type) => switch (type) {
    ProjectTimelineEventType.progressRejected || ProjectTimelineEventType.operationalTaskRejected => Colors.red,
    ProjectTimelineEventType.progressApprovedSupervisor || ProjectTimelineEventType.progressApprovedManager || ProjectTimelineEventType.progressApprovedAdmin || ProjectTimelineEventType.operationalTaskApproved => AppColors.green,
    _ => AppColors.accent,
  };
}
