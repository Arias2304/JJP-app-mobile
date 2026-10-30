import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/errors/app_error_mapper.dart';
import '../../../shared/widgets/app_card.dart';
import '../../projects/domain/project.dart';
import '../../projects/domain/project_activity.dart';
import '../../projects/domain/task_objective.dart' show TaskObjectiveStatusX;
import '../../projects/presentation/project_providers.dart';
import '../../users/domain/user_profile.dart';
import '../data/client_project_repository.dart';
import '../domain/client_project_status.dart';
import 'client_project_providers.dart';

class ClientStatusPublicationCard extends ConsumerStatefulWidget {
  const ClientStatusPublicationCard({required this.project, super.key});
  final Project project;
  @override
  ConsumerState<ClientStatusPublicationCard> createState() =>
      _ClientStatusPublicationCardState();
}

class _ClientStatusPublicationCardState
    extends ConsumerState<ClientStatusPublicationCard> {
  final _progress = TextEditingController();
  final _message = TextEditingController();
  bool _initialized = false;
  bool _saving = false;

  @override
  void dispose() {
    _progress.dispose();
    _message.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final status = ref.watch(clientProjectStatusProvider(widget.project.id));
    final milestones = ref.watch(clientMilestonesProvider(widget.project.id));
    final internal =
        ref.watch(projectInternalProgressProvider(widget.project.id));
    final isAdmin = user?.role == UserRole.admin;
    final value = status.valueOrNull;
    if (!_initialized && value != null) {
      _progress.text = value.progressPercentage.toString();
      _message.text = value.progressMessage ?? '';
      _initialized = true;
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 20),
      Text('Información para el cliente',
          style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      AppCard(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
            'Progreso interno: ${internal.valueOrNull?.toStringAsFixed(0) ?? 'Sin datos'}%',
            style: const TextStyle(color: AppColors.muted, fontSize: 12)),
        const SizedBox(height: 12),
        if (isAdmin) ...[
          TextField(
            controller: _progress,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
                labelText: 'PROGRESO VISIBLE AL CLIENTE (%)'),
          ),
          const SizedBox(height: 10),
          TextField(
              controller: _message,
              maxLines: 2,
              decoration: const InputDecoration(
                  labelText: 'MENSAJE PARA EL CLIENTE (OPCIONAL)')),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _saving ? null : () => _publish(context, user!),
            child: Text(_saving ? 'Publicando...' : 'Publicar actualización'),
          ),
        ] else ...[
          Text(value?.isPublished == true
              ? 'Progreso publicado: ${value!.progressPercentage.toStringAsFixed(0)}%'
              : 'Aún no hay un avance publicado para el cliente.'),
          if (value?.progressMessage != null)
            Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(value!.progressMessage!)),
        ],
        const SizedBox(height: 14),
        const Text('ACTIVIDADES VISIBLES',
            style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: AppColors.muted)),
        milestones.when(
          loading: () => const Padding(
              padding: EdgeInsets.only(top: 8),
              child: LinearProgressIndicator()),
          error: (_, __) => const SizedBox.shrink(),
          data: (items) => items.isEmpty
              ? const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text('Aún no hay actividades publicadas.',
                      style: TextStyle(fontSize: 12)))
              : Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Column(
                      children: items
                          .map((item) => Row(children: [
                                const Icon(Icons.check,
                                    size: 16, color: AppColors.green),
                                const SizedBox(width: 5),
                                Expanded(
                                    child: Text(item.title,
                                        style: const TextStyle(fontSize: 12))),
                              ]))
                          .toList()),
                ),
        ),
      ])),
    ]);
  }

  Future<void> _publish(BuildContext context, UserProfile user) async {
    final progress = num.tryParse(_progress.text.trim());
    if (progress == null ||
        ClientProjectStatus.validateProgress(progress) != null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Ingresa un progreso válido entre 0 y 100.')));
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(clientProjectRepositoryProvider).publishStatus(
            project: widget.project,
            progressPercentage: progress,
            progressMessage: _message.text,
            actor: user,
          );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Avance publicado para el cliente.')));
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(AppErrorMapper.message(error))));
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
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
        onPressed: complete && !_saving
            ? () => _change(context, !published)
            : null,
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
        ScaffoldMessenger.of(this.context)
            .showSnackBar(SnackBar(content: Text(AppErrorMapper.message(error))));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}
