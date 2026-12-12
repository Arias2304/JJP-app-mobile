import 'dart:typed_data';

import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/errors/app_error_mapper.dart';
import '../../../shared/widgets/app_card.dart';
import '../../progress_reports/domain/task_progress_report.dart';
import '../../progress_reports/presentation/progress_report_providers.dart';
import '../../projects/domain/project.dart';
import '../../projects/presentation/project_providers.dart';
import '../../users/domain/user_profile.dart';
import '../data/client_project_media_repository.dart';
import '../domain/client_project_media.dart';
import 'client_project_providers.dart';

class ClientGalleryManagementSection extends ConsumerWidget {
  const ClientGalleryManagementSection({required this.project, super.key});
  final Project project;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    if (user?.role != UserRole.admin && user?.role != UserRole.manager) {
      return const SizedBox.shrink();
    }
    final published = ref.watch(adminClientGalleryProvider(project.id));
    final approved = user?.role == UserRole.admin
        ? ref.watch(approvedProgressReportsProvider(project.id))
        : null;
    final publishedPaths = published.valueOrNull
            ?.map((item) => item.publishedStoragePath)
            .toSet() ??
        const <String>{};
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 20),
      Text('Galería para el cliente',
          style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      if (user?.role == UserRole.admin) ...[
        const Text('FOTOS DISPONIBLES PARA PUBLICAR',
            style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: AppColors.muted)),
        const SizedBox(height: 7),
        approved!.when(
          loading: () => const AppCard(child: LinearProgressIndicator()),
          error: (_, __) => const AppCard(
              child: Text('No fue posible cargar las fotos aprobadas.')),
          data: (reports) {
            final candidates = reports
                .expand((report) => report.photos.map(
                    (photo) => _PhotoCandidate(report: report, photo: photo)))
                .toList();
            return candidates.isEmpty
                ? const AppCard(
                    child: Text('No hay fotografías aprobadas disponibles.'))
                : Column(
                    children: candidates
                        .map((item) => Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _AvailablePhotoCard(
                              item: item,
                              published: publishedPaths.any((path) =>
                                  path.endsWith('/${item.photo.fileName}')),
                              projectId: project.id,
                            )))
                        .toList());
          },
        ),
        const SizedBox(height: 12),
      ],
      const Text('GALERÍA PUBLICADA',
          style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: AppColors.muted)),
      const SizedBox(height: 7),
      published.when(
        loading: () => const AppCard(child: LinearProgressIndicator()),
        error: (_, __) => const AppCard(
            child: Text('No fue posible cargar la galería publicada.')),
        data: (items) => items.isEmpty
            ? const AppCard(child: Text('Aún no hay fotografías publicadas.'))
            : Wrap(
                spacing: 10,
                runSpacing: 10,
                children: items
                    .map((media) => SizedBox(
                        width: 156,
                        child: _PublishedMediaCard(
                            media: media,
                            canEdit: user?.role == UserRole.admin)))
                    .toList()),
      ),
    ]);
  }
}

class ClientGallerySection extends ConsumerWidget {
  const ClientGallerySection({required this.projectId, super.key});
  final String projectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final media = ref.watch(clientGalleryProvider(projectId));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Fotos de tu obra', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      media.when(
        loading: () =>
            const AppCard(child: Center(child: CircularProgressIndicator())),
        error: (_, __) => const AppCard(
            child: Text('No fue posible cargar las fotografías de tu obra.')),
        data: (items) => items.isEmpty
            ? const AppCard(
                child: Text('Aún no hay fotografías publicadas de tu obra.'))
            : GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: items.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    childAspectRatio: .82),
                itemBuilder: (_, index) =>
                    _ClientMediaTile(media: items[index]),
              ),
      ),
    ]);
  }
}

class _PhotoCandidate {
  const _PhotoCandidate({required this.report, required this.photo});
  final TaskProgressReport report;
  final ProgressPhoto photo;
}

class _AvailablePhotoCard extends ConsumerWidget {
  const _AvailablePhotoCard(
      {required this.item, required this.published, required this.projectId});
  final _PhotoCandidate item;
  final bool published;
  final String projectId;
  @override
  Widget build(BuildContext context, WidgetRef ref) => AppCard(
          child: Row(children: [
        SizedBox(
            width: 76,
            height: 76,
            child: StoragePhoto(path: item.photo.storagePath)),
        const SizedBox(width: 12),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(item.photo.fileName,
              style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(
              'Reporte aprobado · ${item.report.workDate.day}/${item.report.workDate.month}',
              style: const TextStyle(fontSize: 11, color: AppColors.muted)),
        ])),
        TextButton(
            onPressed: published ? null : () => _publish(context, ref),
            child: Text(published ? 'Publicada' : 'Publicar')),
      ]));

  Future<void> _publish(BuildContext context, WidgetRef ref) async {
    final title = TextEditingController();
    final description = TextEditingController();
    final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: const Text('Publicar para el cliente'),
              content: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(
                    controller: title,
                    decoration:
                        const InputDecoration(labelText: 'Título (opcional)')),
                TextField(
                    controller: description,
                    maxLines: 2,
                    decoration: const InputDecoration(
                        labelText: 'Descripción (opcional)')),
              ]),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Cancelar')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Publicar'))
              ],
            ));
    if (accepted != true) return;
    try {
      await ref.read(clientProjectMediaRepositoryProvider).publishMedia(
          projectId: projectId,
          reportId: item.report.id,
          sourceStoragePath: item.photo.storagePath,
          title: title.text,
          description: description.text,
          order: 0);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Fotografía publicada para el cliente.')));
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('No fue posible publicar la fotografía.')));
      }
    }
  }
}

class _PublishedMediaCard extends ConsumerWidget {
  const _PublishedMediaCard({required this.media, required this.canEdit});
  final ClientProjectMedia media;
  final bool canEdit;
  @override
  Widget build(BuildContext context, WidgetRef ref) => AppCard(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        AspectRatio(
            aspectRatio: 1.25,
            child: StoragePhoto(path: media.publishedStoragePath)),
        const SizedBox(height: 7),
        Text(media.title ?? 'Fotografía',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w700)),
        Text(
            media.isPublished
                ? 'Visible para el cliente'
                : 'Oculta del cliente',
            style: const TextStyle(fontSize: 11, color: AppColors.muted)),
        if (canEdit)
          Wrap(children: [
            TextButton(
                onPressed: () => _edit(context, ref),
                child: const Text('Editar')),
            TextButton(
                onPressed: media.isPublished ? () => _hide(context, ref) : null,
                child: const Text('Ocultar'))
          ]),
      ]));
  Future<void> _hide(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
              title: const Text('¿Ocultar fotografía?'),
              content: const Text(
                  'El cliente dejará de ver este contenido. La evidencia interna no será eliminada.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialog, false),
                    child: const Text('Cancelar')),
                FilledButton(
                    onPressed: () => Navigator.pop(dialog, true),
                    child: const Text('Ocultar')),
              ],
            ));
    if (confirmed != true || !context.mounted) return;
    try {
      await ref
          .read(clientProjectMediaRepositoryProvider)
          .unpublishMedia(media);
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Fotografía oculta.')));
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(AppErrorMapper.message(error))));
      }
    }
  }

  Future<void> _edit(BuildContext context, WidgetRef ref) async {
    final title = TextEditingController(text: media.title);
    final description = TextEditingController(text: media.description);
    final order = TextEditingController(text: media.order.toString());
    final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('Editar fotografía'),
                content: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(
                      controller: title,
                      decoration: const InputDecoration(labelText: 'Título')),
                  TextField(
                      controller: description,
                      decoration:
                          const InputDecoration(labelText: 'Descripción')),
                  TextField(
                      controller: order,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Orden')),
                ]),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancelar')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Guardar'))
                ]));
    if (accepted == true) {
      try {
        await ref.read(clientProjectMediaRepositoryProvider).updateMedia(media,
            title: title.text.trim(),
            description: description.text.trim(),
            order: int.tryParse(order.text) ?? media.order);
      } catch (error) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(AppErrorMapper.message(error))));
        }
      }
    }
  }
}

class _ClientMediaTile extends StatelessWidget {
  const _ClientMediaTile({required this.media});
  final ClientProjectMedia media;
  @override
  Widget build(BuildContext context) => InkWell(
      onTap: () => showDialog<void>(
          context: context, builder: (_) => _MediaViewer(media: media)),
      child: AppCard(
          padding: EdgeInsets.zero,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: StoragePhoto(path: media.publishedStoragePath)),
            Padding(
                padding: const EdgeInsets.all(9),
                child: Text(media.title ?? 'Avance de obra',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700))),
          ])));
}

class _MediaViewer extends StatelessWidget {
  const _MediaViewer({required this.media});
  final ClientProjectMedia media;
  @override
  Widget build(BuildContext context) => Dialog(
      child: SingleChildScrollView(
          child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AspectRatio(
                        aspectRatio: 1,
                        child: StoragePhoto(path: media.publishedStoragePath)),
                    const SizedBox(height: 14),
                    Text(media.title ?? 'Avance de obra',
                        style: Theme.of(context).textTheme.titleLarge),
                    if (media.description?.isNotEmpty == true)
                      Padding(
                          padding: const EdgeInsets.only(top: 7),
                          child: Text(media.description!)),
                    if (media.publishedAt != null)
                      Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Text(
                              'Publicado el ${media.publishedAt!.toDate().day}/${media.publishedAt!.toDate().month}/${media.publishedAt!.toDate().year}',
                              style: const TextStyle(
                                  fontSize: 12, color: AppColors.muted))),
                  ]))));
}

class StoragePhoto extends StatefulWidget {
  const StoragePhoto({required this.path, super.key});
  final String path;
  @override
  State<StoragePhoto> createState() => _StoragePhotoState();
}

class _StoragePhotoState extends State<StoragePhoto> {
  late Future<Uint8List?> _bytes;
  @override
  void initState() {
    super.initState();
    _bytes =
        FirebaseStorage.instance.ref(widget.path).getData(10 * 1024 * 1024);
  }

  @override
  void didUpdateWidget(StoragePhoto old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path) {
      _bytes =
          FirebaseStorage.instance.ref(widget.path).getData(10 * 1024 * 1024);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
      future: _bytes,
      builder: (_, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (!snapshot.hasData) {
          return const ColoredBox(
              color: AppColors.soft,
              child: Center(child: Icon(Icons.broken_image)));
        }
        return ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.memory(snapshot.data!,
                fit: BoxFit.cover,
                width: double.infinity,
                height: double.infinity));
      });
}
