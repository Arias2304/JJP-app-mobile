import 'package:cloud_firestore/cloud_firestore.dart';

import '../../projects/domain/internal_progress.dart';

/// Copia para el cliente de una actividad de la obra: solo nombres, orden y
/// el avance que el Admin decidió mostrar. Nunca lleva valores, pesos ni
/// cantidades de la cotización.
class ClientActivityProgress {
  const ClientActivityProgress({
    required this.id,
    required this.projectId,
    required this.objectiveId,
    required this.objectiveTitle,
    required this.objectiveOrder,
    required this.title,
    required this.order,
    required this.progressPercentage,
    this.updatedAt,
  });

  /// Mismo ID que la actividad interna (project_activities).
  final String id, projectId, objectiveId, objectiveTitle, title;
  final int objectiveOrder, order;
  final num progressPercentage;
  final Timestamp? updatedAt;

  factory ClientActivityProgress.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const <String, dynamic>{};
    return ClientActivityProgress(
      id: doc.id,
      projectId: data['projectId'] as String? ?? '',
      objectiveId: data['objectiveId'] as String? ?? '',
      objectiveTitle: data['objectiveTitle'] as String? ?? '',
      objectiveOrder: (data['objectiveOrder'] as num? ?? 0).toInt(),
      title: data['title'] as String? ?? '',
      order: (data['order'] as num? ?? 0).toInt(),
      progressPercentage: data['progressPercentage'] as num? ?? 0,
      updatedAt: data['updatedAt'] as Timestamp?,
    );
  }
}

/// Objetivo con sus actividades tal como los ve el cliente.
class ClientObjectiveGroup {
  const ClientObjectiveGroup(this.title, this.activities);
  final String title;
  final List<ClientActivityProgress> activities;

  /// Promedio simple: el cliente no conoce los pesos internos.
  num get progress => activities.isEmpty
      ? 0
      : activities.fold<num>(0,
              (total, item) => total + item.progressPercentage.clamp(0, 100)) /
          activities.length;
}

abstract final class ClientActivityGrouping {
  static List<ClientObjectiveGroup> group(
      Iterable<ClientActivityProgress> items) {
    final sorted = items.toList()
      ..sort((a, b) {
        final byObjective = a.objectiveOrder.compareTo(b.objectiveOrder);
        if (byObjective != 0) return byObjective;
        final byObjectiveId = a.objectiveId.compareTo(b.objectiveId);
        return byObjectiveId != 0 ? byObjectiveId : a.order.compareTo(b.order);
      });
    final groups = <String, List<ClientActivityProgress>>{};
    final titles = <String, String>{};
    for (final item in sorted) {
      (groups[item.objectiveId] ??= []).add(item);
      titles[item.objectiveId] = item.objectiveTitle;
    }
    return [
      for (final entry in groups.entries)
        ClientObjectiveGroup(titles[entry.key]!, entry.value)
    ];
  }

  /// Avance general para el cliente a partir de lo publicado por actividad,
  /// ponderado con los pesos internos cuando están completos (el resultado
  /// es un solo número; los pesos no se publican).
  static num overallProgress({
    required Map<String, num> clientProgressByActivity,
    required List<({String id, String objectiveId, num? weight})> activities,
    required List<({String id, num? weight})> objectives,
  }) =>
      InternalProgressCalculation.displayProgress(objectives.map((objective) {
        final own = activities
            .where((activity) => activity.objectiveId == objective.id)
            .toList();
        return (
          weight: objective.weight,
          progress: InternalProgressCalculation.displayProgress(own.map(
              (activity) => (
                    weight: activity.weight,
                    progress: clientProgressByActivity[activity.id] ?? 0
                  ))),
        );
      }));
}
