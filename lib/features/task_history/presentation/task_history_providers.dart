import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../projects/presentation/project_providers.dart';
import '../data/task_activity_repository.dart';
import '../domain/task_activity.dart';

final taskActivityProvider = StreamProvider.autoDispose
    .family<List<TaskActivity>, String>((ref, taskId) {
  final actor = ref.watch(currentUserProvider);
  final task = ref.watch(taskProvider(taskId)).valueOrNull;
  if (actor == null || task == null || actor.role == null) {
    return Stream.value(const []);
  }
  return ref
      .watch(taskActivityRepositoryProvider)
      .watchForTask(taskId, task.projectId, actor);
});
