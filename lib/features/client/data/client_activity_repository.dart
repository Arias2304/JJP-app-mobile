import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../projects/domain/internal_progress.dart';
import '../../projects/domain/project.dart';
import '../../projects/domain/project_activity.dart';
import '../../projects/domain/project_objective.dart';
import '../../projects/domain/project_task.dart';
import '../../users/domain/user_profile.dart';
import '../domain/client_activity_progress.dart';
import 'client_project_repository.dart';

/// Avance por actividades que ve el cliente (`client_project_activities`).
/// Solo el Admin lo escribe: al aprobar un avance decide si mostrarlo, y
/// desde la obra puede publicar la estructura o el avance actual.
abstract interface class ClientActivityRepository {
  /// Lo publicado para el cliente (Admin también lo usa para comparar).
  Stream<List<ClientActivityProgress>> watchActivities(String projectId);

  /// Copia objetivos y actividades al cliente. Las actividades de
  /// [publishProgressFor] toman su avance interno actual; si [publishAll],
  /// todas. El resto conserva lo ya publicado (0 % si es nueva).
  Future<void> publish({
    required Project project,
    required UserProfile actor,
    Set<String> publishProgressFor = const {},
    bool publishAll = false,
  });
}

class FirestoreClientActivityRepository implements ClientActivityRepository {
  FirestoreClientActivityRepository(this._firestore, this._clientProjects);
  final FirebaseFirestore _firestore;
  final ClientProjectRepository _clientProjects;

  CollectionReference<Map<String, dynamic>> get _clientActivities =>
      _firestore.collection('client_project_activities');

  @override
  Stream<List<ClientActivityProgress>> watchActivities(String projectId) =>
      _clientActivities
          .where('projectId', isEqualTo: projectId)
          .where('isPublished', isEqualTo: true)
          .snapshots()
          .map((snapshot) =>
              snapshot.docs.map(ClientActivityProgress.fromFirestore).toList());

  @override
  Future<void> publish({
    required Project project,
    required UserProfile actor,
    Set<String> publishProgressFor = const {},
    bool publishAll = false,
  }) async {
    if (actor.role != UserRole.admin) {
      throw StateError(
          'Solo el administrador decide qué avance ve el cliente.');
    }
    final results = await Future.wait([
      _firestore
          .collection('project_objectives')
          .where('projectId', isEqualTo: project.id)
          .get(),
      _firestore
          .collection('project_activities')
          .where('projectId', isEqualTo: project.id)
          .get(),
      _firestore
          .collection('tasks')
          .where('projectId', isEqualTo: project.id)
          .get(),
      _clientActivities.where('projectId', isEqualTo: project.id).get(),
    ]);
    final objectives =
        results[0].docs.map(ProjectObjective.fromFirestore).toList();
    final objectiveById = {for (final item in objectives) item.id: item};
    final activities = results[1]
        .docs
        .map(ProjectActivity.fromFirestore)
        .where((activity) =>
            activity.isActive &&
            objectiveById.containsKey(activity.objectiveId))
        .toList();
    final tasksByActivity = <String, List<ProjectTask>>{};
    for (final task in results[2].docs.map(ProjectTask.fromFirestore)) {
      final id = task.activityId;
      if (id != null) (tasksByActivity[id] ??= []).add(task);
    }
    final published = {
      for (final doc in results[3].docs)
        doc.id: doc.data()['progressPercentage'] as num? ?? 0
    };
    final clientProgress = <String, num>{};
    final batch = _firestore.batch();
    for (final activity in activities) {
      final objective = objectiveById[activity.objectiveId]!;
      final update = publishAll || publishProgressFor.contains(activity.id);
      final progress = update
          ? InternalProgressCalculation.activityDisplayProgress(
                  activity, tasksByActivity[activity.id] ?? const [])
              .clamp(0, 100)
          : (published[activity.id] ?? 0);
      clientProgress[activity.id] = progress;
      batch.set(_clientActivities.doc(activity.id), {
        'projectId': project.id,
        'objectiveId': objective.id,
        'objectiveTitle': objective.title,
        'objectiveOrder': objective.order,
        'title': activity.title,
        'order': activity.order,
        'progressPercentage': progress,
        'isPublished': true,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
    // Actividades borradas o desactivadas dejan de verse.
    final current = {for (final activity in activities) activity.id};
    for (final id in published.keys.where((id) => !current.contains(id))) {
      batch.set(
          _clientActivities.doc(id),
          {'isPublished': false, 'updatedAt': FieldValue.serverTimestamp()},
          SetOptions(merge: true));
    }
    await batch.commit();
    final overall = ClientActivityGrouping.overallProgress(
      clientProgressByActivity: clientProgress,
      activities: activities
          .map((a) => (id: a.id, objectiveId: a.objectiveId, weight: a.weight))
          .toList(),
      objectives: objectives.map((o) => (id: o.id, weight: o.weight)).toList(),
    );
    await _clientProjects.publishStatus(
      project: project,
      progressPercentage: (overall.clamp(0, 100) * 10).round() / 10,
      actor: actor,
    );
  }
}

final clientActivityRepositoryProvider = Provider<ClientActivityRepository>(
  (ref) => FirestoreClientActivityRepository(
      FirebaseFirestore.instance, ref.watch(clientProjectRepositoryProvider)),
);
