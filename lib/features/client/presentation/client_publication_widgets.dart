import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/errors/app_error_mapper.dart';
import '../../../shared/widgets/app_card.dart';
import '../../projects/domain/internal_progress.dart';
import '../../projects/domain/project.dart';
import '../../projects/domain/project_activity.dart';
import '../../projects/domain/task_objective.dart' show TaskObjectiveStatusX;
import '../../projects/domain/project_task.dart';
import '../../projects/presentation/project_progress_tree.dart'
    show projectAllActivitiesProvider;
import '../../projects/presentation/project_providers.dart';
import '../../users/domain/user_profile.dart';
import '../data/client_activity_repository.dart';
import '../data/client_project_repository.dart';
import '../domain/client_activity_progress.dart';
import 'client_project_providers.dart';

/// Lo que ve el cliente de la obra (solo Admin): los mismos objetivos y
/// actividades, sin valores, con la barra de avance que el Admin publica al
/// aprobar un avance. Reemplaza el antiguo "progreso visible" manual.
class ClientStatusPublicationCard extends ConsumerStatefulWidget {
  const ClientStatusPublicationCard({required this.project, super.key});
  final Project project;
  @override
  ConsumerState<ClientStatusPublicationCard> createState() =>
      _ClientStatusPublicationCardState();
}

class _ClientStatusPublicationCardState
    extends ConsumerState<ClientStatusPublicationCard> {
  String? _saving;

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    if (user?.role != UserRole.admin) return const SizedBox.shrink();
    final published = ref.watch(clientActivitiesProvider(widget.project.id));
    final status = ref.watch(clientProjectStatusProvider(widget.project.id));
    final internalActivities = ref
            .watch(projectAllActivitiesProvider(widget.project.id))
            .valueOrNull ??
        const <ProjectActivity>[];
    final tasks =
        ref.watch(projectTasksProvider(widget.project.id)).valueOrNull ??
            const <ProjectTask>[];
    final internal = <String, num>{
      for (final activity in internalActivities)
        activity.id: InternalProgressCalculation.activityDisplayProgress(
            activity, tasks.where((task) => task.activityId == activity.id))
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 20),
      Text('Avance para el cliente',
          style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 4),
      const Text(
          'El cliente ve estos objetivos y actividades sin valores. La barra '
          'avanza cuando apruebas un avance y eliges mostrarlo.',
          style: TextStyle(color: AppColors.muted, fontSize: 12)),
      const SizedBox(height: 8),
      AppCard(
          child: published.when(
        loading: () => const LinearProgressIndicator(),
        error: (error, _) => Text(AppErrorMapper.message(error),
            style: const TextStyle(color: AppColors.danger)),
        data: (items) {
          final groups = ClientActivityGrouping.group(items);
          return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (status.valueOrNull?.isPublished == true)
                  Text(
                      'Avance general que ve el cliente: '
                      '${status.valueOrNull!.progressPercentage.round()} %',
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                if (groups.isEmpty)
                  const Text('El cliente aún no ve las actividades de la obra.',
                      style: TextStyle(fontSize: 12)),
                for (final group in groups) ...[
                  const SizedBox(height: 12),
                  Text(group.title.toUpperCase(),
                      style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: AppColors.muted)),
                  for (final item in group.activities)
                    _ClientActivityRow(
                      item: item,
                      internal: internal[item.id],
                      saving: _saving == item.id,
                      onPublish: _saving != null
                          ? null
                          : () => _publish(context, user!,
                              key: item.id, ids: {item.id}),
                    ),
                ],
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 6, children: [
                  OutlinedButton.icon(
                    onPressed: _saving != null
                        ? null
                        : () => _publish(context, user!, key: 'sync'),
                    icon: const Icon(Icons.sync, size: 18),
                    label: Text(_saving == 'sync'
                        ? 'Actualizando...'
                        : groups.isEmpty
                            ? 'Mostrar actividades al cliente'
                            : 'Actualizar actividades'),
                  ),
                  if (groups.isNotEmpty)
                    TextButton(
                      onPressed: _saving != null
                          ? null
                          : () => _publishAll(context, user!),
                      child: Text(_saving == 'all'
                          ? 'Publicando...'
                          : 'Publicar todo el avance actual'),
                    ),
                ]),
              ]);
        },
      )),
    ]);
  }

  Future<void> _publishAll(BuildContext context, UserProfile user) async {
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
              title: const Text('¿Publicar todo el avance?'),
              content: const Text(
                  'El cliente verá el avance interno actual de todas las actividades.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialog, false),
                    child: const Text('Cancelar')),
                FilledButton(
                    onPressed: () => Navigator.pop(dialog, true),
                    child: const Text('Publicar')),
              ],
            ));
    if (confirmed != true || !context.mounted) return;
    await _publish(context, user, key: 'all', all: true);
  }

  Future<void> _publish(BuildContext context, UserProfile user,
      {required String key,
      Set<String> ids = const {},
      bool all = false}) async {
    setState(() => _saving = key);
    try {
      await ref.read(clientActivityRepositoryProvider).publish(
          project: widget.project,
          actor: user,
          publishProgressFor: ids,
          publishAll: all);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Avance para el cliente actualizado.')));
      }
    } catch (error, stack) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(AppErrorMapper.map(error, stack).message)));
      }
    } finally {
      if (mounted) setState(() => _saving = null);
    }
  }
}

class _ClientActivityRow extends StatelessWidget {
  const _ClientActivityRow(
      {required this.item,
      required this.internal,
      required this.saving,
      required this.onPublish});
  final ClientActivityProgress item;
  final num? internal;
  final bool saving;
  final VoidCallback? onPublish;

  @override
  Widget build(BuildContext context) {
    final shown = item.progressPercentage.clamp(0, 100);
    final pending = internal != null && internal!.round() != shown.round();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
              child: Text(item.title,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600))),
          Text('${shown.round()} %',
              style:
                  const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
        ]),
        const SizedBox(height: 4),
        LinearProgressIndicator(
            value: shown / 100,
            minHeight: 6,
            borderRadius: BorderRadius.circular(6),
            backgroundColor: AppColors.soft,
            valueColor: const AlwaysStoppedAnimation(AppColors.accent)),
        if (pending)
          Row(children: [
            Expanded(
                child: Text(
                    'Avance interno: ${internal!.clamp(0, 100).round()} %',
                    style:
                        const TextStyle(fontSize: 11, color: AppColors.muted))),
            TextButton(
                onPressed: onPublish,
                child: saving
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Mostrar al cliente')),
          ]),
      ]),
    );
  }
}

class ClientMilestonePublicationCard extends ConsumerStatefulWidget {
  const ClientMilestonePublicationCard(
      {required this.project, required this.activity, super.key});
  final Project project;
  final ProjectActivity activity;

  @override
  ConsumerState<ClientMilestonePublicationCard> createState() =>
      _ClientMilestonePublicationCardState();
}

class _ClientMilestonePublicationCardState
    extends ConsumerState<ClientMilestonePublicationCard> {
  bool _saving = false;

  @override
  Widget build(BuildContext context) {
    final activity = widget.activity;
    final milestone = ref.watch(clientMilestoneProvider(activity.id));
    final published = milestone.valueOrNull?.isPublished == true;
    final complete = activity.status.value == 'completed';
    return AppCard(
        child: Row(children: [
      Icon(published ? Icons.visibility : Icons.visibility_off,
          color: published ? AppColors.green : AppColors.muted),
      const SizedBox(width: 10),
      Expanded(
          child: Text(published
              ? 'Visible para el cliente'
              : 'No visible para el cliente')),
      TextButton(
        onPressed:
            complete && !_saving ? () => _change(context, !published) : null,
        child: _saving
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2))
            : Text(published ? 'Despublicar' : 'Publicar'),
      ),
    ]));
  }

  Future<void> _change(BuildContext context, bool publish) async {
    final user = ref.read(currentUserProvider);
    if (user == null || _saving) return;
    if (!publish) {
      final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
                title: const Text('¿Despublicar actividad?'),
                content: const Text(
                    'El cliente dejará de ver este contenido. La información interna no será eliminada.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dialog, false),
                      child: const Text('Cancelar')),
                  FilledButton(
                      onPressed: () => Navigator.pop(dialog, true),
                      child: const Text('Despublicar')),
                ],
              ));
      if (confirmed != true || !mounted) return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(clientProjectRepositoryProvider).setMilestonePublished(
          project: widget.project,
          activity: widget.activity,
          isPublished: publish,
          actor: user);
      if (mounted) {
        ScaffoldMessenger.of(this.context).showSnackBar(SnackBar(
            content: Text(publish
                ? 'Actividad publicada para el cliente.'
                : 'Actividad despublicada.')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(this.context).showSnackBar(
            SnackBar(content: Text(AppErrorMapper.message(error))));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}
