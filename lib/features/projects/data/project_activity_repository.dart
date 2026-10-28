// ignore_for_file: curly_braces_in_flow_control_structures

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../users/domain/user_profile.dart';
import 'activity_template_repository.dart';
import '../domain/activity_template.dart';
import '../domain/project.dart';
import '../domain/project_activity.dart';
import '../domain/project_objective.dart';
import '../domain/task_objective.dart';
import '../../project_timeline/data/project_timeline_repository.dart';
import '../../project_timeline/domain/project_timeline_event.dart';

abstract interface class ProjectActivityRepository {
  Stream<List<ProjectActivity>> watchByObjective(
      String objectiveId, String projectId);
  Stream<ProjectActivity?> watchById(String id);
  Future<void> createActivity(
      {required Project project,
      required ProjectObjective objective,
      required ProjectActivityDraft draft,
      required UserProfile actor});
  Future<void> createCustomActivity(
      {required Project project,
      required ProjectObjective objective,
      required ProjectActivityDraft draft,
      required UserProfile actor});
  Future<void> createFromTemplate(
      {required Project project,
      required ProjectObjective objective,
      required ActivityTemplate template,
      required UserProfile actor});
  Future<void> addTemplatesToObjective(
      {required Project project,
      required ProjectObjective objective,
      required Iterable<String> templateIds,
      required UserProfile actor});
  Future<void> updateActivity(
      {required Project project,
      required ProjectActivity activity,
      required ProjectActivityDraft draft,
      required UserProfile actor});
}

class FirestoreProjectActivityRepository implements ProjectActivityRepository {
  FirestoreProjectActivityRepository(this._firestore);
  final FirebaseFirestore _firestore;
  CollectionReference<Map<String, dynamic>> get _activities =>
      _firestore.collection('project_activities');
  CollectionReference<Map<String, dynamic>> get _objectives =>
      _firestore.collection('project_objectives');
  ActivityTemplateRepository get _templateRepository =>
      FirestoreActivityTemplateRepository(_firestore);
  ProjectTimelineRepository get _timeline => FirestoreProjectTimelineRepository(_firestore);
  bool _canManage(UserProfile actor, Project project) =>
      actor.role == UserRole.admin ||
      (actor.role == UserRole.manager && project.managerId == actor.uid) ||
      (actor.role == UserRole.supervisor && project.supervisorId == actor.uid);
  void _allowed(UserProfile actor, Project project) {
    if (!_canManage(actor, project))
      throw StateError(
          'No tienes permiso para gestionar actividades en esta obra.');
  }

  @override
  Stream<List<ProjectActivity>> watchByObjective(
          String objectiveId, String projectId) =>
      _activities
          .where('objectiveId', isEqualTo: objectiveId)
          .where('projectId', isEqualTo: projectId)
          .orderBy('order')
          .snapshots()
          .map((s) => s.docs.map(ProjectActivity.fromFirestore).toList());
  @override
  Stream<ProjectActivity?> watchById(String id) => _activities
      .doc(id)
      .snapshots()
      .map((d) => d.exists ? ProjectActivity.fromFirestore(d) : null);
  @override
  Future<void> createActivity(
      {required Project project,
      required ProjectObjective objective,
      required ProjectActivityDraft draft,
      required UserProfile actor}) async {
    _allowed(actor, project);
    final error = draft.validate();
    if (error != null) throw ArgumentError(error);
    final weightError = draft.validateWeight();
    if (weightError != null) throw ArgumentError(weightError);
    if (objective.projectId != project.id)
      throw StateError('El objetivo no pertenece a esta obra.');
    final verified = await _objectives.doc(objective.id).get();
    if (!verified.exists || verified.data()?['projectId'] != project.id)
      throw StateError('El objetivo ya no existe o pertenece a otra obra.');
    await _create(project: project, objective: objective, draft: draft, actor: actor);
  }

  @override
  Future<void> createCustomActivity(
      {required Project project,
      required ProjectObjective objective,
      required ProjectActivityDraft draft,
      required UserProfile actor}) async {
    _allowed(actor, project);
    final error = draft.validate();
    if (error != null) throw ArgumentError(error);
    final weightError = draft.validateWeight();
    if (weightError != null) throw ArgumentError(weightError);
    if (objective.projectId != project.id) {
      throw StateError('El objetivo no pertenece a esta obra.');
    }
    final current = await _activities
        .where('projectId', isEqualTo: project.id)
        .where('objectiveId', isEqualTo: objective.id)
        .get();
    final order = current.docs
            .map((doc) => (doc.data()['order'] as num? ?? 0).toInt())
            .fold(0, (highest, value) => value > highest ? value : highest) +
        1;
    await _create(
      project: project,
      objective: objective,
      draft: ProjectActivityDraft(
          title: draft.title, description: draft.description, order: order),
      actor: actor,
    );
  }

  @override
  Future<void> createFromTemplate(
      {required Project project,
      required ProjectObjective objective,
      required ActivityTemplate template,
      required UserProfile actor}) =>
      addTemplatesToObjective(
          project: project,
          objective: objective,
          templateIds: [template.id],
          actor: actor);

  @override
  Future<void> addTemplatesToObjective(
      {required Project project,
      required ProjectObjective objective,
      required Iterable<String> templateIds,
      required UserProfile actor}) async {
    _allowed(actor, project);
    if (objective.projectId != project.id) {
      throw StateError('El objetivo no pertenece a esta obra.');
    }
    final ids = templateIds.toSet().where((id) => id.trim().isNotEmpty).toList();
    if (ids.isEmpty) throw ArgumentError('Selecciona al menos una actividad.');
    final verified = await _objectives.doc(objective.id).get();
    if (!verified.exists || verified.data()?['projectId'] != project.id) {
      throw StateError('El objetivo ya no existe o pertenece a otra obra.');
    }
    final templates = await Future.wait(ids.map(_templateRepository.getTemplateById));
    if (templates.any((template) => template == null || !template.isActive)) {
      throw StateError('Una actividad seleccionada ya no está disponible.');
    }
    final existing = await _activities
        .where('projectId', isEqualTo: project.id)
        .where('objectiveId', isEqualTo: objective.id)
        .get();
    final existingTemplateIds = existing.docs
        .map((doc) => doc.data()['templateId'] as String?)
        .whereType<String>()
        .toSet();
    final duplicated = ids.where(existingTemplateIds.contains).toList();
    if (duplicated.isNotEmpty) {
      throw StateError('Esta plantilla ya fue agregada al objetivo.');
    }
    final batch = _firestore.batch();
    final created = <({ActivityTemplate template, String id})>[];
    for (final template in templates.whereType<ActivityTemplate>()) {
      final ref = _activities.doc();
      created.add((template: template, id: ref.id));
      batch.set(ref, {
        ...ProjectActivity(
          id: ref.id,
          projectId: project.id,
          objectiveId: objective.id,
          title: template.name,
          description: template.description,
          order: template.order,
          status: TaskObjectiveStatus.pending,
          createdBy: actor.uid,
          templateId: template.id,
          weight: null,
        ).toFirestore(),
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
    for (final item in created) {
      await _timeline.recordEvent(ProjectTimelineEventDraft(
        projectId: project.id, type: ProjectTimelineEventType.activityCreated,
        title: 'Actividad agregada', description: '${actor.fullName} agregó la actividad ${item.template.name}.',
        entityType: TimelineEntityType.activity, entityId: item.id,
        metadata: {'activityTitle': item.template.name, 'objectiveTitle': objective.title},
      ), actor);
    }
  }

  Future<void> _create({
    required Project project,
    required ProjectObjective objective,
    required ProjectActivityDraft draft,
    required UserProfile actor,
  }) async {
    final ref = _activities.doc();
    await ref.set({
      ...ProjectActivity(
        id: ref.id,
        projectId: project.id,
        objectiveId: objective.id,
        title: draft.title.trim(),
        description: draft.description.trim(),
        order: draft.order,
        status: TaskObjectiveStatus.pending,
        createdBy: actor.uid,
        templateId: draft.templateId,
        weight: draft.weight,
      ).toFirestore(),
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    await _timeline.recordEvent(ProjectTimelineEventDraft(
      projectId: project.id, type: ProjectTimelineEventType.activityCreated,
      title: 'Actividad agregada', description: '${actor.fullName} agregó la actividad ${draft.title.trim()}.',
      entityType: TimelineEntityType.activity, entityId: ref.id,
      metadata: {'activityTitle': draft.title.trim(), 'objectiveTitle': objective.title},
    ), actor);
  }

  @override
  Future<void> updateActivity(
      {required Project project,
      required ProjectActivity activity,
      required ProjectActivityDraft draft,
      required UserProfile actor}) async {
    _allowed(actor, project);
    final error = draft.validate();
    if (error != null) throw ArgumentError(error);
    if (activity.projectId != project.id)
      throw StateError('La actividad no pertenece a esta obra.');
    final objective = await _objectives.doc(activity.objectiveId).get();
    if (!objective.exists || objective.data()?['projectId'] != project.id)
      throw StateError('La actividad tiene una relación inválida.');
    await _activities.doc(activity.id).update({
      'title': draft.title.trim(),
      'description': draft.description.trim(),
      'order': draft.order,
      'templateId': draft.templateId,
      if (draft.weight != null) 'weight': draft.weight,
      'updatedAt': FieldValue.serverTimestamp()
    });
    await _timeline.recordEvent(ProjectTimelineEventDraft(
      projectId: project.id, type: ProjectTimelineEventType.activityUpdated,
      title: 'Actividad actualizada', description: '${actor.fullName} actualizó la actividad ${draft.title.trim()}.',
      entityType: TimelineEntityType.activity, entityId: activity.id,
      metadata: {'activityTitle': draft.title.trim()},
    ), actor);
  }
}

final projectActivityRepositoryProvider = Provider<ProjectActivityRepository>(
    (_) => FirestoreProjectActivityRepository(FirebaseFirestore.instance));
