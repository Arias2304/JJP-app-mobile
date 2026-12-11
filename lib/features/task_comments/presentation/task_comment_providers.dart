import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_error_mapper.dart';
import '../../projects/domain/project_task.dart';
import '../../projects/presentation/project_providers.dart';
import '../../users/domain/user_profile.dart';
import '../data/task_comment_repository.dart';
import '../domain/task_comment.dart';

final taskCommentThreadsProvider =
    StreamProvider.autoDispose.family<List<TaskComment>, String>((ref, taskId) {
  final actor = ref.watch(currentUserProvider);
  final task = ref.watch(taskProvider(taskId)).valueOrNull;
  if (actor == null ||
      task == null ||
      actor.role == null ||
      actor.role == UserRole.client) {
    return Stream.value(const []);
  }
  return ref
      .watch(taskCommentRepositoryProvider)
      .watchThreadsByTask(taskId, task.projectId, actor);
});

final taskCommentThreadProvider = StreamProvider.autoDispose
    .family<List<TaskComment>, ({String threadId, String projectId})>(
        (ref, key) {
  final actor = ref.watch(currentUserProvider);
  if (actor == null || actor.role == UserRole.client) {
    return Stream.value(const []);
  }
  return ref
      .watch(taskCommentRepositoryProvider)
      .watchThreadComments(key.threadId, key.projectId);
});

class TaskCommentActionController extends StateNotifier<AsyncValue<void>> {
  TaskCommentActionController(this.ref) : super(const AsyncData<void>(null));
  final Ref ref;

  Future<bool> createThread({
    required ProjectTask task,
    required TaskCommentType type,
    required String message,
  }) =>
      _run((actor) => ref.read(taskCommentRepositoryProvider).createThread(
          task: task, actor: actor, type: type, message: message));

  Future<bool> reply({required TaskComment root, required String message}) =>
      _run((actor) => ref
          .read(taskCommentRepositoryProvider)
          .replyToThread(root: root, actor: actor, message: message));

  Future<bool> escalate(TaskComment root) => _run((actor) => ref
      .read(taskCommentRepositoryProvider)
      .escalateThread(root: root, actor: actor));

  Future<bool> close(TaskComment root) => _run((actor) => ref
      .read(taskCommentRepositoryProvider)
      .closeThread(root: root, actor: actor));

  Future<bool> _run(Future<void> Function(UserProfile actor) action) async {
    final actor = ref.read(currentUserProvider);
    if (actor == null) return false;
    state = const AsyncLoading<void>();
    try {
      await action(actor);
      state = const AsyncData<void>(null);
      return true;
    } catch (error, stack) {
      state = AsyncError<void>(AppErrorMapper.map(error, stack), stack);
      return false;
    }
  }
}

final taskCommentActionProvider = StateNotifierProvider.autoDispose<
    TaskCommentActionController, AsyncValue<void>>(
  (ref) => TaskCommentActionController(ref),
);
