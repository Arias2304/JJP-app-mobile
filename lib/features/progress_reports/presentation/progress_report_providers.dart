import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/errors/app_error_mapper.dart';
import '../../client/data/client_activity_repository.dart';
import '../../client/data/client_project_media_repository.dart';
import '../../projects/domain/project.dart';
import '../../projects/domain/project_task.dart';
import '../../projects/presentation/project_providers.dart';
import '../../users/domain/user_profile.dart';
import '../data/task_progress_report_repository.dart';
import '../domain/task_progress_report.dart';

final taskProgressReportsProvider = StreamProvider.autoDispose
    .family<List<TaskProgressReport>, String>((ref, taskId) {
  final actor = ref.watch(currentUserProvider);
  final task = ref.watch(taskProvider(taskId)).valueOrNull;
  if (actor == null || task == null) return Stream.value(const []);
  return ref
      .watch(taskProgressReportRepositoryProvider)
      .watchForTask(taskId, task.projectId, actor);
});

final taskProgressReportProvider = StreamProvider.autoDispose
    .family<TaskProgressReport?, String>((ref, reportId) =>
        ref.watch(taskProgressReportRepositoryProvider).watchById(reportId));

final pendingProgressReportsProvider = StreamProvider.autoDispose
    .family<List<TaskProgressReport>, String>((ref, projectId) {
  final actor = ref.watch(currentUserProvider);
  if (actor == null ||
      (actor.role != UserRole.admin &&
          actor.role != UserRole.manager &&
          actor.role != UserRole.supervisor)) {
    return Stream.value(const []);
  }
  return ref
      .watch(taskProgressReportRepositoryProvider)
      .watchPendingForReview(projectId, actor.role!);
});

final approvedProgressReportsProvider = StreamProvider.autoDispose
    .family<List<TaskProgressReport>, String>((ref, projectId) {
  final actor = ref.watch(currentUserProvider);
  if (actor?.role != UserRole.admin) return Stream.value(const []);
  return ref
      .watch(taskProgressReportRepositoryProvider)
      .watchApprovedForProject(projectId);
});

class ReportReviewActionController extends StateNotifier<AsyncValue<void>> {
  ReportReviewActionController(this.ref) : super(const AsyncData<void>(null));
  final Ref ref;

  /// Con [clientProject] y [clientActivityId] (solo Admin), tras aprobar
  /// publica al cliente el avance de esa actividad; con [clientPhotos],
  /// también las fotos del reporte en su galería.
  Future<void> approve({
    required String reportId,
    num? progress,
    String? comment,
    Project? clientProject,
    String? clientActivityId,
    TaskProgressReport? clientPhotos,
  }) =>
      _run((actor) async {
        await ref.read(taskProgressReportRepositoryProvider).approveReport(
            reportId: reportId,
            actor: actor,
            newObjectiveProgress: progress,
            reviewComment: comment);
        if (actor.role != UserRole.admin || clientProject == null) return;
        try {
          if (clientActivityId != null) {
            await ref.read(clientActivityRepositoryProvider).publish(
                project: clientProject,
                actor: actor,
                publishProgressFor: {clientActivityId});
          }
          if (clientPhotos != null) {
            final media = ref.read(clientProjectMediaRepositoryProvider);
            for (final photo in clientPhotos.photos) {
              await media.publishMedia(
                  projectId: clientProject.id,
                  reportId: clientPhotos.id,
                  sourceStoragePath: photo.storagePath);
            }
          }
        } catch (_) {
          throw StateError('El avance quedó aprobado, pero no fue posible '
              'mostrarlo al cliente. Publícalo desde "Avance para el cliente" '
              'en la obra.');
        }
      });

  Future<void> reject({required String reportId, required String comment}) =>
      _run((actor) => ref
          .read(taskProgressReportRepositoryProvider)
          .rejectReport(
              reportId: reportId, actor: actor, reviewComment: comment));

  Future<void> _run(Future<void> Function(UserProfile actor) action) async {
    final actor = ref.read(currentUserProvider);
    if (actor == null) {
      throw StateError('Debes iniciar sesion para revisar avances.');
    }
    state = const AsyncLoading<void>();
    try {
      await action(actor);
      state = const AsyncData<void>(null);
    } catch (error, stack) {
      state = AsyncError<void>(AppErrorMapper.map(error, stack), stack);
      rethrow;
    }
  }
}

final reportReviewActionProvider =
    StateNotifierProvider<ReportReviewActionController, AsyncValue<void>>(
  (ref) => ReportReviewActionController(ref),
);

class ProgressReportActionState {
  const ProgressReportActionState({
    this.isSubmitting = false,
    this.completedUploads = 0,
    this.totalUploads = 0,
    this.error,
    this.success = false,
  });

  final bool isSubmitting;
  final int completedUploads;
  final int totalUploads;
  final String? error;
  final bool success;

  ProgressReportActionState copyWith({
    bool? isSubmitting,
    int? completedUploads,
    int? totalUploads,
    String? error,
    bool clearError = false,
    bool? success,
  }) =>
      ProgressReportActionState(
        isSubmitting: isSubmitting ?? this.isSubmitting,
        completedUploads: completedUploads ?? this.completedUploads,
        totalUploads: totalUploads ?? this.totalUploads,
        error: clearError ? null : error ?? this.error,
        success: success ?? this.success,
      );
}

class ProgressReportActionController
    extends StateNotifier<ProgressReportActionState> {
  ProgressReportActionController(this.ref)
      : super(const ProgressReportActionState());
  final Ref ref;

  Future<bool> submit({
    required ProjectTask task,
    required String description,
    required DateTime workDate,
    required String objectiveId,
    required List<XFile> photos,
  }) async {
    final actor = ref.read(currentUserProvider);
    if (actor == null) {
      state = const ProgressReportActionState(
          error: 'Debes iniciar sesión para registrar un avance.');
      return false;
    }
    state = ProgressReportActionState(
      isSubmitting: true,
      totalUploads: photos.length,
    );
    try {
      await ref.read(taskProgressReportRepositoryProvider).createReport(
            task: task,
            actor: actor,
            description: description,
            workDate: workDate,
            objectiveId: objectiveId,
            photos: photos,
            onUploadProgress: (completed, total) {
              state = state.copyWith(
                completedUploads: completed,
                totalUploads: total,
              );
            },
          );
      state = const ProgressReportActionState(success: true);
      return true;
    } catch (error) {
      state = ProgressReportActionState(error: _messageFor(error));
      return false;
    }
  }

  String _messageFor(Object error) {
    if (error is StateError) return error.message;
    if (error is ArgumentError) return 'Revisa los datos ingresados.';
    return AppErrorMapper.message(error);
  }
}

final progressReportActionProvider = StateNotifierProvider.autoDispose<
    ProgressReportActionController, ProgressReportActionState>(
  (ref) => ProgressReportActionController(ref),
);
