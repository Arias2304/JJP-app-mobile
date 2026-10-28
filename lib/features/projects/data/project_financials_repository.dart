import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../users/domain/user_profile.dart';
import '../domain/project.dart';
import '../domain/project_financials.dart';
import '../../project_timeline/data/project_timeline_repository.dart';
import '../../project_timeline/domain/project_timeline_event.dart';

abstract interface class ProjectFinancialsRepository {
  Stream<ProjectFinancials?> watchFinancialsByProject(String projectId);
  Future<void> saveFinancials({
    required Project project,
    required num? internalBudgetAmount,
    required num? clientBudgetAmount,
    required String currency,
    required UserProfile actor,
  });
}

class FirestoreProjectFinancialsRepository
    implements ProjectFinancialsRepository {
  FirestoreProjectFinancialsRepository(this._firestore);
  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> get _financials =>
      _firestore.collection('project_financials');
  ProjectTimelineRepository get _timeline => FirestoreProjectTimelineRepository(_firestore);

  @override
  Stream<ProjectFinancials?> watchFinancialsByProject(String projectId) =>
      _financials.doc(projectId).snapshots().map(
          (doc) => doc.exists ? ProjectFinancials.fromFirestore(doc) : null);

  @override
  Future<void> saveFinancials({
    required Project project,
    required num? internalBudgetAmount,
    required num? clientBudgetAmount,
    required String currency,
    required UserProfile actor,
  }) async {
    final canManage = actor.role == UserRole.admin ||
        (actor.role == UserRole.manager && project.managerId == actor.uid);
    if (!canManage) {
      throw StateError('No tienes permiso para administrar esta información.');
    }
    final candidate = ProjectFinancials(
      projectId: project.id,
      internalBudgetAmount: internalBudgetAmount,
      clientBudgetAmount: clientBudgetAmount,
      currency: currency,
      createdBy: actor.uid,
      updatedBy: actor.uid,
    );
    final error = candidate.validate();
    if (error != null) throw ArgumentError(error);

    final ref = _financials.doc(project.id);
    final current = await ref.get();
    if (current.exists) {
      await ref.update({
        'internalBudgetAmount': internalBudgetAmount,
        'clientBudgetAmount': clientBudgetAmount,
        'currency': currency,
        'updatedBy': actor.uid,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      await _record(project, actor);
      return;
    }
    await ref.set({
      'projectId': project.id,
      'internalBudgetAmount': internalBudgetAmount,
      'clientBudgetAmount': clientBudgetAmount,
      'currency': currency,
      'createdBy': actor.uid,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedBy': actor.uid,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    await _record(project, actor);
  }

  Future<void> _record(Project project, UserProfile actor) => _timeline.recordEvent(
    ProjectTimelineEventDraft(
      projectId: project.id, type: ProjectTimelineEventType.financialsUpdated,
      title: 'Información financiera actualizada',
      description: '${actor.fullName} actualizó la información financiera de la obra.',
      entityType: TimelineEntityType.financials, entityId: project.id,
    ), actor);
}

final projectFinancialsRepositoryProvider = Provider<ProjectFinancialsRepository>(
    (_) => FirestoreProjectFinancialsRepository(FirebaseFirestore.instance));
