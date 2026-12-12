import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../projects/presentation/project_providers.dart'
    show currentUserProvider;
import '../../users/domain/user_profile.dart';
import '../data/client_activity_repository.dart';
import '../data/client_project_repository.dart';
import '../data/client_project_media_repository.dart';
import '../domain/client_activity_progress.dart';
import '../domain/client_milestone.dart';
import '../domain/client_project_media.dart';
import '../domain/client_project.dart';
import '../domain/client_project_status.dart';

final clientProjectsProvider =
    StreamProvider.autoDispose<List<ClientProject>>((ref) {
  final user = ref.watch(currentUserProvider);
  if (user == null || user.role != UserRole.client) {
    return Stream.value(const []);
  }
  return ref.watch(clientProjectRepositoryProvider).watchForClient(user.uid);
});

/// Obras donde el trabajador actual está asignado (ficha básica).
final workerProjectsProvider =
    StreamProvider.autoDispose<List<ClientProject>>((ref) {
  final user = ref.watch(currentUserProvider);
  if (user == null || user.role != UserRole.worker) {
    return Stream.value(const []);
  }
  return ref.watch(clientProjectRepositoryProvider).watchForWorker(user.uid);
});

final clientProjectProvider =
    StreamProvider.autoDispose.family<ClientProject?, String>(
  (ref, projectId) =>
      ref.watch(clientProjectRepositoryProvider).watchProject(projectId),
);
final clientProjectStatusProvider =
    StreamProvider.autoDispose.family<ClientProjectStatus?, String>(
  (ref, projectId) =>
      ref.watch(clientProjectRepositoryProvider).watchStatus(projectId),
);
final clientMilestonesProvider =
    StreamProvider.autoDispose.family<List<ClientMilestone>, String>(
  (ref, projectId) => ref
      .watch(clientProjectRepositoryProvider)
      .watchPublishedMilestones(projectId),
);
final clientMilestoneProvider =
    StreamProvider.autoDispose.family<ClientMilestone?, String>(
  (ref, sourceActivityId) => ref
      .watch(clientProjectRepositoryProvider)
      .watchMilestone(sourceActivityId),
);

final clientGalleryProvider =
    StreamProvider.autoDispose.family<List<ClientProjectMedia>, String>(
  (ref, projectId) => ref
      .watch(clientProjectMediaRepositoryProvider)
      .watchPublishedMedia(projectId),
);

final adminClientGalleryProvider =
    StreamProvider.autoDispose.family<List<ClientProjectMedia>, String>(
  (ref, projectId) => ref
      .watch(clientProjectMediaRepositoryProvider)
      .watchAllMediaForAdmin(projectId),
);

/// Objetivos y actividades con el avance que el Admin publicó al cliente.
final clientActivitiesProvider =
    StreamProvider.autoDispose.family<List<ClientActivityProgress>, String>(
  (ref, projectId) =>
      ref.watch(clientActivityRepositoryProvider).watchActivities(projectId),
);
