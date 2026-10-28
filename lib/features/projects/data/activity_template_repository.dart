import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../users/domain/user_profile.dart';
import '../domain/activity_template.dart';

abstract interface class ActivityTemplateRepository {
  Stream<List<ActivityTemplate>> watchAllTemplates();
  Stream<List<ActivityTemplate>> watchActiveTemplates();
  Future<List<ActivityTemplate>> getAllTemplates();
  Future<List<ActivityTemplate>> getActiveTemplates();
  Future<ActivityTemplate?> getTemplateById(String id);
  Future<void> createTemplate(ActivityTemplateDraft draft, UserProfile actor);
  Future<void> updateTemplate(
      ActivityTemplate template, ActivityTemplateDraft draft, UserProfile actor);
  Future<void> setTemplateActive(
      ActivityTemplate template, bool isActive, UserProfile actor);
}

class FirestoreActivityTemplateRepository implements ActivityTemplateRepository {
  FirestoreActivityTemplateRepository(this._firestore);
  final FirebaseFirestore _firestore;
  CollectionReference<Map<String, dynamic>> get _templates =>
      _firestore.collection('activity_templates');

  void _requireAdmin(UserProfile actor) {
    if (actor.role != UserRole.admin) {
      throw StateError('Solo un administrador puede gestionar el catálogo.');
    }
  }

  Stream<List<ActivityTemplate>> _watch(Query<Map<String, dynamic>> query) =>
      query.snapshots().map(
          (snapshot) => snapshot.docs.map(ActivityTemplate.fromFirestore).toList());

  Future<List<ActivityTemplate>> _get(Query<Map<String, dynamic>> query) async {
    final snapshot = await query.get();
    return snapshot.docs.map(ActivityTemplate.fromFirestore).toList();
  }

  @override
  Stream<List<ActivityTemplate>> watchAllTemplates() =>
      _watch(_templates.orderBy('order'));

  @override
  Stream<List<ActivityTemplate>> watchActiveTemplates() => _watch(
      _templates.where('isActive', isEqualTo: true).orderBy('order'));

  @override
  Future<List<ActivityTemplate>> getAllTemplates() =>
      _get(_templates.orderBy('order'));

  @override
  Future<List<ActivityTemplate>> getActiveTemplates() => _get(
      _templates.where('isActive', isEqualTo: true).orderBy('order'));

  @override
  Future<ActivityTemplate?> getTemplateById(String id) async {
    final snapshot = await _templates.doc(id).get();
    return snapshot.exists ? ActivityTemplate.fromFirestore(snapshot) : null;
  }

  @override
  Future<void> createTemplate(
      ActivityTemplateDraft draft, UserProfile actor) async {
    _requireAdmin(actor);
    final error = draft.validate();
    if (error != null) throw ArgumentError(error);
    final ref = _templates.doc();
    await ref.set({
      ...ActivityTemplate(
        id: ref.id,
        name: draft.name.trim(),
        description: draft.description.trim(),
        category: draft.normalizedCategory,
        order: draft.order,
        isActive: draft.isActive,
        createdBy: actor.uid,
      ).toFirestore(),
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> updateTemplate(ActivityTemplate template,
      ActivityTemplateDraft draft, UserProfile actor) async {
    _requireAdmin(actor);
    final error = draft.validate();
    if (error != null) throw ArgumentError(error);
    await _templates.doc(template.id).update({
      'name': draft.name.trim(),
      'description': draft.description.trim(),
      'category': draft.normalizedCategory,
      'order': draft.order,
      'isActive': draft.isActive,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> setTemplateActive(
      ActivityTemplate template, bool isActive, UserProfile actor) async {
    _requireAdmin(actor);
    await _templates.doc(template.id).update({
      'isActive': isActive,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }
}

final activityTemplateRepositoryProvider = Provider<ActivityTemplateRepository>(
    (_) => FirestoreActivityTemplateRepository(FirebaseFirestore.instance));
