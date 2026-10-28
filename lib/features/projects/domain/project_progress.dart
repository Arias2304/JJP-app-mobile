// ignore_for_file: curly_braces_in_flow_control_structures

import 'project_task.dart';

abstract final class ProjectProgress {
  static int percentage({required int completed, required int total}) =>
      total == 0 ? 0 : ((completed / total) * 100).round();

  static ({int total, int completed, int percentage}) afterStatusChange(
      {required int total,
      required int completed,
      required TaskStatus from,
      required TaskStatus to}) {
    if (from == to)
      return (
        total: total,
        completed: completed,
        percentage: percentage(completed: completed, total: total)
      );
    var nextTotal = total;
    var nextCompleted = completed;
    if (from == TaskStatus.cancelled) nextTotal++;
    if (to == TaskStatus.cancelled) nextTotal--;
    if (from == TaskStatus.completed) nextCompleted--;
    if (to == TaskStatus.completed) nextCompleted++;
    return (
      total: nextTotal,
      completed: nextCompleted,
      percentage: percentage(completed: nextCompleted, total: nextTotal)
    );
  }
}
