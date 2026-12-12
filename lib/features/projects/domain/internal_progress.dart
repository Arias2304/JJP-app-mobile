import 'project_activity.dart';
import 'project_objective.dart';
import 'project_task.dart';

/// Result of validating a set of sibling weights. Missing legacy weights are
/// intentionally not inferred: an administrator must configure them.
class WeightValidation {
  const WeightValidation({
    required this.total,
    required this.missingWeightCount,
  });

  final num total;
  final int missingWeightCount;
  bool get isComplete => missingWeightCount == 0 && total == 100;
  bool get isUnder => !isComplete && total < 100;
  bool get isOver => total > 100;
  num get remaining => total < 100 ? 100 - total : 0;
  num get excess => total > 100 ? total - 100 : 0;
}

/// Pure formulas for HU 3.6.7. Widgets should only render these results; they
/// must never become a second source of truth for progress calculations.
abstract final class InternalProgressCalculation {
  static bool isValidWeight(num? value) => value != null && value > 0 && value <= 100;

  static WeightValidation validateWeights(Iterable<num?> weights) {
    final values = weights.toList();
    return WeightValidation(
      total: values.whereType<num>().fold<num>(0, (sum, value) => sum + value),
      missingWeightCount: values.where((value) => !isValidWeight(value)).length,
    );
  }

  static num weightedProgress(Iterable<({num? weight, num progress})> values) =>
      values.fold<num>(0, (sum, item) =>
          sum + ((item.weight ?? 0) * item.progress.clamp(0, 100) / 100));

  static num activityProgress(Iterable<ProjectTask> tasks) => weightedProgress(
      tasks.map((task) => (weight: task.weight, progress: task.progressPercentage)));

  static num objectiveProgress(Iterable<ProjectActivity> activities) =>
      weightedProgress(activities.map(
          (activity) => (weight: activity.weight, progress: activity.progressPercentage)));

  static num projectProgress(Iterable<ProjectObjective> objectives) =>
      weightedProgress(objectives.map(
          (objective) => (weight: objective.weight, progress: objective.progressPercentage)));

  /// Avance que se muestra en pantalla: ponderado si los pesos de los
  /// elementos suman 100; si faltan pesos, promedio simple de los elementos
  /// creados (para que una obra sin pesos no se quede en 0 %).
  static num displayProgress(Iterable<({num? weight, num progress})> values) {
    final items = values.toList();
    if (items.isEmpty) return 0;
    if (validateWeights(items.map((item) => item.weight)).isComplete) {
      return weightedProgress(items);
    }
    return items.fold<num>(
            0, (sum, item) => sum + item.progress.clamp(0, 100)) /
        items.length;
  }

  /// Avance de una actividad según sus tareas (sin las canceladas).
  static num activityDisplayProgress(
      ProjectActivity activity, Iterable<ProjectTask> tasks) {
    final active =
        tasks.where((task) => task.status != TaskStatus.cancelled).toList();
    if (active.isEmpty) return activity.progressPercentage;
    if (validateWeights(active.map((task) => task.weight)).isComplete) {
      return activity.progressPercentage;
    }
    return displayProgress(active.map((task) => (
          weight: task.weight,
          progress: task.status == TaskStatus.completed
              ? 100
              : task.progressPercentage
        )));
  }

  static TaskStatus taskStatus(num progress) => progress >= 100
      ? TaskStatus.completed
      : progress > 0
          ? TaskStatus.inProgress
          : TaskStatus.pending;
}
