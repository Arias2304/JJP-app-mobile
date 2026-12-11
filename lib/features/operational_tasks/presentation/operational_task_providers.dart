import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/errors/app_error_mapper.dart';
import '../../projects/presentation/project_providers.dart';
import '../../users/domain/user_profile.dart';
import '../data/operational_task_repository.dart';
import '../domain/operational_task.dart';

final myOperationalTasksProvider =
    StreamProvider.autoDispose<List<OperationalTask>>((ref) {
  final user = ref.watch(currentUserProvider);
  return user == null
      ? Stream.value(const [])
      : ref
          .watch(operationalTaskRepositoryProvider)
          .watchAssignedToMe(user.uid);
});
final assignedOperationalTasksProvider =
    StreamProvider.autoDispose<List<OperationalTask>>((ref) {
  final user = ref.watch(currentUserProvider);
  return user == null
      ? Stream.value(const [])
      : ref
          .watch(operationalTaskRepositoryProvider)
          .watchAssignedByMe(user.uid);
});
final pendingOperationalReviewsProvider =
    StreamProvider.autoDispose<List<OperationalTask>>((ref) {
  final user = ref.watch(currentUserProvider);
  return user == null
      ? Stream.value(const [])
      : ref
          .watch(operationalTaskRepositoryProvider)
          .watchPendingMyReview(user.uid);
});
final operationalTaskProvider = StreamProvider.autoDispose
    .family<OperationalTask?, String>((ref, id) =>
        ref.watch(operationalTaskRepositoryProvider).watchById(id));
final operationalTaskHistoryProvider = StreamProvider.autoDispose
    .family<List<OperationalTaskHistoryEvent>, String>((ref, id) =>
        ref.watch(operationalTaskRepositoryProvider).watchHistory(id));

class OperationalTaskActionController extends StateNotifier<AsyncValue<void>> {
  OperationalTaskActionController(this.ref) : super(const AsyncData(null));
  final Ref ref;
  UserProfile? get _actor => ref.read(currentUserProvider);

  Future<bool> _run(Future<void> Function(UserProfile actor) action) async {
    final actor = _actor;
    if (actor == null) return false;
    state = const AsyncLoading();
    try {
      await action(actor);
      state = const AsyncData(null);
      return true;
    } catch (error, stack) {
      state = AsyncError(AppErrorMapper.map(error, stack), stack);
      return false;
    }
  }

  Future<bool> create(OperationalTaskDraft draft, UserProfile assignee) =>
      _run((actor) => ref
          .read(operationalTaskRepositoryProvider)
          .createOperationalTask(
              draft: draft, actor: actor, assignee: assignee));
  Future<bool> start(OperationalTask task) => _run((actor) => ref
      .read(operationalTaskRepositoryProvider)
      .startTask(task: task, actor: actor));
  Future<bool> submit(
          OperationalTask task, String description, List<XFile> photos,
          {void Function(int, int)? onUploadProgress}) =>
      _run((actor) => ref
          .read(operationalTaskRepositoryProvider)
          .submitForReview(
              task: task,
              actor: actor,
              completionDescription: description,
              photos: photos,
              onUploadProgress: onUploadProgress));
  Future<bool> approve(OperationalTask task, [String? comment]) =>
      _run((actor) => ref
          .read(operationalTaskRepositoryProvider)
          .approveTask(task: task, actor: actor, comment: comment));
  Future<bool> reject(OperationalTask task, String comment) =>
      _run((actor) => ref
          .read(operationalTaskRepositoryProvider)
          .rejectTask(task: task, actor: actor, comment: comment));
  Future<bool> cancel(OperationalTask task, [String? comment]) =>
      _run((actor) => ref
          .read(operationalTaskRepositoryProvider)
          .cancelTask(task: task, actor: actor, comment: comment));
}

final operationalTaskActionProvider = StateNotifierProvider.autoDispose<
    OperationalTaskActionController,
    AsyncValue<void>>((ref) => OperationalTaskActionController(ref));
