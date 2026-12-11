// ignore_for_file: curly_braces_in_flow_control_structures

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_exception.dart';
import '../../users/domain/user_profile.dart';
import '../domain/project_policy.dart';
import '../domain/project.dart';
import '../domain/project_objective.dart';
import '../domain/task_objective.dart';
import '../../project_timeline/data/project_timeline_repository.dart';
import '../../project_timeline/domain/project_timeline_event.dart';

abstract interface class ProjectObjectiveRepository {
  Stream<List<ProjectObjective>> watchByProject(String projectId);
  Stream<ProjectObjective?> watchById(String id);
  Future<void> createObjective(
      {required Project project,
      required ProjectObjectiveDraft draft,
      required UserProfile actor});
  Future<void> updateObjective(
      {required Project project,
      required ProjectObjective objective,
      required ProjectObjectiveDraft draft,
      required UserProfile actor});

  /// Elimina el objetivo y sus actividades. Solo Admin, y solo si el objetivo
  /// no tiene tareas (las tareas guardan reportes, fotos e historial que no
  /// deben quedar huérfanos).
  Future<void> deleteObjective(
      {required Project project,
      required ProjectObjective objective,
      required UserProfile actor});
}

class FirestoreProjectObjectiveRepository
    implements ProjectObjectiveRepository {
  FirestoreProjectObjectiveRepository(this._firestore);
  final FirebaseFirestore _firestore;
  CollectionReference<Map<String, dynamic>> get _objectives =>
      _firestore.collection('project_objectives');
  CollectionReference<Map<String, dynamic>> get _activities =>
      _firestore.collection('project_activities');
  CollectionReference<Map<String, dynamic>> get _tasks =>
      _firestore.collection('tasks');
  ProjectTimelineRepository get _timeline => FirestoreProjectTimelineRepository(_firestore);
  bool _canManage(UserProfile actor, Project project) =>
      actor.role == UserRole.admin ||
      (actor.role == UserRole.manager && project.managerId == actor.uid) ||
      (actor.role == UserRole.supervisor && project.supervisorId == actor.uid);
  void _allowed(UserProfile actor, Project project) {
    if (!_canManage(actor, project))
      throw StateError(
          'No tienes permiso para gestionar objetivos en esta obra.');
  }

  @override
  Stream<List<ProjectObjective>> watchByProject(String projectId) => _objectives
      .where('projectId', isEqualTo: projectId)
      .orderBy('order')
      .snapshots()
      .map((s) => s.docs.map(ProjectObjective.fromFirestore).toList());
  @override
  Stream<ProjectObjective?> watchById(String id) => _objectives
      .doc(id)
      .snapshots()
      .map((d) => d.exists ? ProjectObjective.fromFirestore(d) : null);
  @override
  Future<void> createObjective(
      {required Project project,
      required ProjectObjectiveDraft draft,
      required UserProfile actor}) async {
    if (!ProjectPolicy.canCreateObjective(actor)) {
      throw StateError('Solo el administrador puede crear objetivos.');
    }
    final error = draft.validate();
    if (error != null) throw ArgumentError(error);
    final weightError = draft.validateWeight();
    if (weightError != null) throw ArgumentError(weightError);
    final ref = _objectives.doc();
    await ref.set({
      ...ProjectObjective(
              id: ref.id,
              projectId: project.id,
              title: draft.title.trim(),
              description: draft.description.trim(),
              order: draft.order,
              status: TaskObjectiveStatus.pending,
              weight: draft.weight,
              createdBy: actor.uid)
          .toFirestore(),
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp()
    });
    await _timeline.recordEvent(ProjectTimelineEventDraft(
      projectId: project.id, type: ProjectTimelineEventType.objectiveCreated,
      title: 'Objetivo creado', description: '${actor.fullName} creó el objetivo ${draft.title.trim()}.',
      entityType: TimelineEntityType.objective, entityId: ref.id,
      metadata: {'objectiveTitle': draft.title.trim()},
    ), actor);
  }

  @override
  Future<void> updateObjective(
      {required Project project,
      required ProjectObjective objective,
      required ProjectObjectiveDraft draft,
      required UserProfile actor}) async {
    _allowed(actor, project);
    final error = draft.validate();
    if (error != null) throw ArgumentError(error);
    final weightError = draft.validateWeight();
    if (weightError != null) throw ArgumentError(weightError);
    if (draft.weight != null && actor.role == UserRole.supervisor) {
      throw StateError('Un supervisor no puede configurar pesos.');
    }
    if (objective.projectId != project.id)
      throw StateError('El objetivo no pertenece a esta obra.');
    await _objectives.doc(objective.id).update({
      'title': draft.title.trim(),
      'description': draft.description.trim(),
      'order': draft.order,
      if (draft.weight != null) 'weight': draft.weight,
      'updatedAt': FieldValue.serverTimestamp()
    });
    await _timeline.recordEvent(ProjectTimelineEventDraft(
      projectId: project.id, type: ProjectTimelineEventType.objectiveUpdated,
      title: 'Objetivo actualizado', description: '${actor.fullName} actualizó el objetivo ${draft.title.trim()}.',
      entityType: TimelineEntityType.objective, entityId: objective.id,
      metadata: {'objectiveTitle': draft.title.trim()},
    ), actor);
  }

  @override
  Future<void> deleteObjective(
      {required Project project,
      required ProjectObjective objective,
      required UserProfile actor}) async {
    if (!ProjectPolicy.canDeleteObjective(actor))
      throw StateError('Solo el administrador puede eliminar objetivos.');
    if (objective.projectId != project.id)
      throw StateError('El objetivo no pertenece a esta obra.');
    final tasks = await _tasks
        .where('projectId', isEqualTo: project.id)
        .where('objectiveId', isEqualTo: objective.id)
        .limit(1)
        .get();
    if (tasks.docs.isNotEmpty)
      throw const AppException(
          'El objetivo tiene tareas. Solo se pueden eliminar objetivos sin tareas.');
    final activities = await _activities
        .where('projectId', isEqualTo: project.id)
        .where('objectiveId', isEqualTo: objective.id)
        .get();
    final batch = _firestore.batch();
    for (final activity in activities.docs) {
      batch.delete(activity.reference);
    }
    batch.delete(_objectives.doc(objective.id));
    await batch.commit();
    await _timeline.recordEvent(ProjectTimelineEventDraft(
      projectId: project.id, type: ProjectTimelineEventType.objectiveUpdated,
      title: 'Objetivo eliminado',
      description: '${actor.fullName} eliminó el objetivo ${objective.title}'
          '${activities.docs.isEmpty ? '' : ' y sus ${activities.docs.length} actividades'}.',
      entityType: TimelineEntityType.objective, entityId: objective.id,
      metadata: {'objectiveTitle': objective.title},
    ), actor);
  }
}

final projectObjectiveRepositoryProvider = Provider<ProjectObjectiveRepository>(
    (_) => FirestoreProjectObjectiveRepository(FirebaseFirestore.instance));
