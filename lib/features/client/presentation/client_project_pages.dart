import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_empty_state.dart';
import '../../../shared/widgets/app_error_state.dart';
import '../../../shared/widgets/app_loader.dart';
import '../domain/client_activity_progress.dart';
import '../domain/client_project.dart';
import '../domain/client_project_status.dart';
import 'client_project_providers.dart';
import 'client_gallery_widgets.dart';

class ClientProjectsPage extends ConsumerWidget {
  const ClientProjectsPage({required this.userName, super.key});
  final String userName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final projects = ref.watch(clientProjectsProvider);
    return ListView(
        padding: const EdgeInsets.fromLTRB(18, 22, 18, 20),
        children: [
          Text('Hola, ${_firstName(userName)}',
              style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          const SizedBox(height: 5),
          Text('Tus obras', style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 20),
          projects.when(
            loading: () => const Center(
                child: Padding(
                    padding: EdgeInsets.all(32),
                    child: CircularProgressIndicator())),
            error: (error, _) => AppErrorState(
              error: error,
              title: 'No fue posible cargar tus obras.',
              onRetry: () => ref.invalidate(clientProjectsProvider),
            ),
            data: (items) => items.isEmpty
                ? const AppEmptyState(
                    message: 'Aún no tienes una obra asignada.')
                : Column(
                    children: items
                        .map((item) => _ClientProjectCard(project: item))
                        .toList()),
          ),
        ]);
  }
}

class ClientProjectDetailPage extends ConsumerWidget {
  const ClientProjectDetailPage({required this.projectId, super.key});
  final String projectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final project = ref.watch(clientProjectProvider(projectId));
    return project.when(
      loading: () => const Scaffold(body: AppLoader()),
      error: (error, _) => Scaffold(
        body: AppErrorState(
          error: error,
          title: 'No fue posible cargar la obra.',
          onRetry: () => ref.invalidate(clientProjectProvider(projectId)),
        ),
      ),
      data: (item) => item == null
          ? const Scaffold(
              body: AppEmptyState(
                message: 'Esta información ya no está disponible.',
                icon: Icons.find_in_page_outlined,
              ),
            )
          : Scaffold(
              appBar: AppBar(title: const Text('Tu obra')),
              body: _ClientProjectDetailBody(project: item),
            ),
    );
  }
}

class _ClientProjectCard extends ConsumerWidget {
  const _ClientProjectCard({required this.project});
  final ClientProject project;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(clientProjectStatusProvider(project.id));
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: InkWell(
        onTap: () => context.push('/client/projects/${project.id}'),
        borderRadius: BorderRadius.circular(22),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
              color: AppColors.primary,
              borderRadius: BorderRadius.circular(22)),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('OBRA ${project.projectNumber}',
                style: const TextStyle(color: Colors.white70, fontSize: 11)),
            const SizedBox(height: 4),
            Text(project.name,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800)),
            const SizedBox(height: 5),
            Text('${project.complexName} · ${project.city}',
                style: const TextStyle(color: Colors.white70, fontSize: 12)),
            const SizedBox(height: 15),
            status.when(
              loading: () =>
                  const LinearProgressIndicator(color: AppColors.accent),
              // An unpublished document is intentionally denied by rules, so
              // it shares the same friendly state as a missing document.
              error: (_, __) => const Text(
                  'Estamos preparando la información de avance de tu obra.',
                  style: TextStyle(color: Colors.white70, fontSize: 12)),
              data: (published) => published?.isPublished == true
                  ? _PublishedProgress(status: published!, compact: true)
                  : const Text(
                      'Estamos preparando la información de avance de tu obra.',
                      style: TextStyle(color: Colors.white70, fontSize: 12)),
            ),
            const SizedBox(height: 12),
            const Text('Ver detalle de la obra ›',
                style: TextStyle(color: Colors.white, fontSize: 11)),
          ]),
        ),
      ),
    );
  }
}

class _ClientProjectDetailBody extends ConsumerWidget {
  const _ClientProjectDetailBody({required this.project});
  final ClientProject project;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(clientProjectStatusProvider(project.id));
    final milestones = ref.watch(clientMilestonesProvider(project.id));
    final activities = ref.watch(clientActivitiesProvider(project.id));
    return ListView(padding: const EdgeInsets.all(18), children: [
      AppCard(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(project.name, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 7),
        _InfoRow('Conjunto', project.complexName),
        _InfoRow('Ciudad', project.city),
        _InfoRow('Inicio', _date(project.startDate)),
        _InfoRow('Entrega estimada', _date(project.estimatedEndDate)),
      ])),
      const SizedBox(height: 20),
      status.when(
        loading: () => const AppLoader(),
        error: (_, __) => const AppCard(
            child: Text(
                'Estamos preparando la información de avance de tu obra.')),
        data: (published) => published?.isPublished == true
            ? AppCard(
                child: _PublishedProgress(status: published!, compact: false))
            : const AppCard(
                child: Text(
                    'Estamos preparando la información de avance de tu obra.')),
      ),
      const SizedBox(height: 22),
      Text('Avance por actividades',
          style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      activities.when(
        loading: () => const AppLoader(),
        error: (error, _) => const AppCard(
            child: Text('No fue posible cargar el avance de las actividades.')),
        data: (items) => items.isEmpty
            ? const AppCard(
                child: Text(
                    'Pronto verás aquí el avance de cada actividad de tu obra.'))
            : Column(
                children: ClientActivityGrouping.group(items)
                    .map((group) => _ClientObjectiveCard(group: group))
                    .toList()),
      ),
      const SizedBox(height: 22),
      ClientGallerySection(projectId: project.id),
      // Hitos publicados con el modelo anterior: se muestran solo si existen.
      milestones.maybeWhen(
        data: (items) => items.isEmpty
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsets.only(top: 22),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Actividades terminadas',
                          style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 8),
                      AppCard(
                          child: Column(
                              children: items
                                  .map((item) => ListTile(
                                        contentPadding: EdgeInsets.zero,
                                        leading: const Icon(Icons.check_circle,
                                            color: AppColors.green),
                                        title: Text(item.title),
                                        subtitle: item.description == null ||
                                                item.description!.isEmpty
                                            ? null
                                            : Text(item.description!),
                                      ))
                                  .toList())),
                    ])),
        orElse: () => const SizedBox.shrink(),
      ),
    ]);
  }
}

/// Un objetivo con la barra de cada actividad (solo porcentajes).
class _ClientObjectiveCard extends StatelessWidget {
  const _ClientObjectiveCard({required this.group});
  final ClientObjectiveGroup group;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: AppCard(
          child: Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: EdgeInsets.zero,
              title: Text(group.title,
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(children: [
                  Expanded(child: _Bar(progress: group.progress, height: 8)),
                  const SizedBox(width: 8),
                  Text('${group.progress.clamp(0, 100).round()} %',
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w700)),
                ]),
              ),
              children: group.activities
                  .map((item) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(children: [
                                Expanded(
                                    child: Text(item.title,
                                        style: const TextStyle(fontSize: 13))),
                                Text(
                                    '${item.progressPercentage.clamp(0, 100).round()} %',
                                    style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700)),
                              ]),
                              const SizedBox(height: 4),
                              _Bar(
                                  progress: item.progressPercentage, height: 6),
                            ]),
                      ))
                  .toList(),
            ),
          ),
        ),
      );
}

class _Bar extends StatelessWidget {
  const _Bar({required this.progress, required this.height});
  final num progress;
  final double height;
  @override
  Widget build(BuildContext context) => LinearProgressIndicator(
        value: progress.clamp(0, 100) / 100,
        minHeight: height,
        borderRadius: BorderRadius.circular(8),
        backgroundColor: AppColors.soft,
        valueColor: const AlwaysStoppedAnimation(AppColors.accent),
      );
}

class _PublishedProgress extends StatelessWidget {
  const _PublishedProgress({required this.status, required this.compact});
  final ClientProjectStatus status;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final percentage = status.progressPercentage;
    final headline = percentage == 0
        ? 'Tu obra está comenzando'
        : percentage == 100
            ? '¡Tu obra está lista!'
            : 'Tu obra lleva ${percentage.toStringAsFixed(0)}%';
    final foreground = compact ? Colors.white : AppColors.ink;
    final muted = compact ? Colors.white70 : AppColors.muted;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(headline,
          style: TextStyle(
              fontWeight: FontWeight.w800,
              color: foreground,
              fontSize: compact ? 16 : 20)),
      const SizedBox(height: 9),
      LinearProgressIndicator(
        value: percentage / 100,
        minHeight: compact ? 8 : 10,
        borderRadius: BorderRadius.circular(9),
        backgroundColor: compact ? Colors.white24 : AppColors.soft,
        valueColor: const AlwaysStoppedAnimation(AppColors.accent),
      ),
      if (!compact) ...[
        const SizedBox(height: 12),
        Text('${percentage.toStringAsFixed(0)}%',
            style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800)),
      ],
      if (status.progressMessage != null &&
          status.progressMessage!.isNotEmpty) ...[
        const SizedBox(height: 10),
        Text(status.progressMessage!, style: TextStyle(color: muted)),
      ],
      if (status.updatedAt != null) ...[
        const SizedBox(height: 10),
        Text('Última actualización: ${_date(status.updatedAt!.toDate())}',
            style: TextStyle(fontSize: 11, color: muted)),
      ],
    ]);
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 7),
        child: Row(children: [
          SizedBox(
              width: 125,
              child: Text(label,
                  style:
                      const TextStyle(color: AppColors.muted, fontSize: 12))),
          Expanded(
              child: Text(value,
                  style: const TextStyle(fontWeight: FontWeight.w700))),
        ]),
      );
}

String _firstName(String name) =>
    name.trim().split(RegExp(r'\s+')).firstOrNull ?? 'Cliente';
String _date(DateTime value) => '${value.day}/${value.month}/${value.year}';
