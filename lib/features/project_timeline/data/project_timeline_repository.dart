import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../users/domain/user_profile.dart';
import '../domain/project_timeline_event.dart';

class ProjectTimelineEventDraft {
  const ProjectTimelineEventDraft({
    required this.projectId, required this.type, required this.title,
    required this.description, required this.entityType, required this.entityId,
    this.metadata = const {}, this.visibility = TimelineVisibility.adminManager,
    this.systemGenerated = false, this.idempotencyKey,
  });
  final String projectId, title, description, entityId;
  final ProjectTimelineEventType type;
  final TimelineEntityType entityType;
  final Map<String, dynamic> metadata;
  final TimelineVisibility visibility;
  final bool systemGenerated;
  final String? idempotencyKey;
}

abstract interface class ProjectTimelineRepository {
  Stream<List<ProjectTimelineEvent>> watchFirstPage(String projectId, {int limit = 30});
  Future<List<ProjectTimelineEvent>> getNextPage(String projectId,
      DocumentSnapshot<Map<String, dynamic>> cursor, {int limit = 30});
  Future<List<ProjectTimelineEvent>> getNextPageAfter(String projectId,
      Timestamp cursor, {int limit = 30});
  Future<void> recordEvent(ProjectTimelineEventDraft event, UserProfile? actor);
}

class FirestoreProjectTimelineRepository implements ProjectTimelineRepository {
  FirestoreProjectTimelineRepository(this._firestore);
  final FirebaseFirestore _firestore;
  CollectionReference<Map<String, dynamic>> get _events =>
      _firestore.collection('project_timeline_events');

  Query<Map<String, dynamic>> _query(String projectId, int limit) => _events
      .where('projectId', isEqualTo: projectId)
      .orderBy('createdAt', descending: true).limit(limit);

  @override
  Stream<List<ProjectTimelineEvent>> watchFirstPage(String projectId, {int limit = 30}) =>
      _query(projectId, limit).snapshots().map((snapshot) =>
          snapshot.docs.map(ProjectTimelineEvent.fromFirestore).toList());

  @override
  Future<List<ProjectTimelineEvent>> getNextPage(String projectId,
      DocumentSnapshot<Map<String, dynamic>> cursor, {int limit = 30}) async {
    final snapshot = await _query(projectId, limit).startAfterDocument(cursor).get();
    return snapshot.docs.map(ProjectTimelineEvent.fromFirestore).toList();
  }

  @override
  Future<List<ProjectTimelineEvent>> getNextPageAfter(String projectId,
      Timestamp cursor, {int limit = 30}) async {
    final snapshot = await _query(projectId, limit).startAfter([cursor]).get();
    return snapshot.docs.map(ProjectTimelineEvent.fromFirestore).toList();
  }

  @override
  Future<void> recordEvent(ProjectTimelineEventDraft event, UserProfile? actor) async {
    final ref = event.idempotencyKey == null
        ? _events.doc() : _events.doc(event.idempotencyKey);
    // Deterministic document IDs make retries idempotent without mutating
    // existing audit entries.
    final data = {
      'projectId': event.projectId, 'type': event.type.value,
      'actorId': actor?.uid, 'actorRole': actor?.role?.value ?? 'system',
      'actorDisplayName': actor?.fullName ?? 'Sistema', 'title': event.title,
      'description': event.description, 'entityType': event.entityType.value,
      'entityId': event.entityId, 'createdAt': FieldValue.serverTimestamp(),
      'metadata': event.metadata, 'visibility': event.visibility.value,
      'systemGenerated': event.systemGenerated,
    };
    // Security rules accept creates only. Deterministic IDs are supplied by
    // state transitions, so a retry can never produce a second entry; a
    // duplicate write is rejected rather than overwriting the audit record.
    await ref.set(data);
  }
}

final projectTimelineRepositoryProvider = Provider<ProjectTimelineRepository>(
  (_) => FirestoreProjectTimelineRepository(FirebaseFirestore.instance),
);
