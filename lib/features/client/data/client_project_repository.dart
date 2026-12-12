import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../projects/domain/project.dart';
import '../../projects/domain/project_activity.dart';
import '../../projects/domain/task_objective.dart' show TaskObjectiveStatusX;
import '../../users/domain/user_profile.dart';
import '../../notifications/data/notification_repository.dart';
import '../../notifications/data/notification_service.dart';
import '../../notifications/domain/app_notification.dart';
import '../domain/client_milestone.dart';
import '../domain/client_project.dart';
import '../domain/client_project_status.dart';
import '../../project_timeline/data/project_timeline_repository.dart';
import '../../project_timeline/domain/project_timeline_event.dart';

abstract interface class ClientProjectRepository {
  Stream<List<ClientProject>> watchForClient(String userId);

  /// Obras donde [userId] es trabajador activo (ficha básica: nombre,
  /// conjunto, ciudad, fechas), aunque aún no tenga tareas.
  Stream<List<ClientProject>> watchForWorker(String userId);
  Stream<ClientProject?> watchProject(String projectId);
  Stream<ClientProjectStatus?> watchStatus(String projectId);
  Stream<List<ClientMilestone>> watchPublishedMilestones(String projectId);
  Stream<ClientMilestone?> watchMilestone(String sourceActivityId);
  Future<void> publishStatus({
    required Project project,
    required num progressPercentage,
    String? progressMessage,
    required UserProfile actor,
  });
  Future<void> setMilestonePublished({
    required Project project,
    required ProjectActivity activity,
    required bool isPublished,
    required UserProfile actor,
  });
}

class FirestoreClientProjectRepository implements ClientProjectRepository {
  FirestoreClientProjectRepository(this._firestore);
  final FirebaseFirestore _firestore;
  NotificationService get _notifications =>
      NotificationService(FirestoreNotificationRepository(_firestore));

  CollectionReference<Map<String, dynamic>> get _projects =>
      _firestore.collection('client_projects');
  CollectionReference<Map<String, dynamic>> get _members =>
      _firestore.collection('project_members');
  CollectionReference<Map<String, dynamic>> get _statuses =>
      _firestore.collection('client_project_status');
  CollectionReference<Map<String, dynamic>> get _milestones =>
      _firestore.collection('client_project_milestones');
  ProjectTimelineRepository get _timeline =>
      FirestoreProjectTimelineRepository(_firestore);

  Map<String, dynamic> _safeProject(Project project) => {
        'projectId': project.id,
        'projectNumber': project.projectNumber,
        'name': project.name,
        'complexName': project.complexName,
        'address': project.address,
        'city': project.city,
        'startDate': Timestamp.fromDate(project.startDate),
        'estimatedEndDate': Timestamp.fromDate(project.estimatedEndDate),
        'status': project.status.value,
      };

  @override
  Stream<List<ClientProject>> watchForClient(String userId) =>
      _watchMemberProjects(userId, 'client');

  @override
  Stream<List<ClientProject>> watchForWorker(String userId) =>
      _watchMemberProjects(userId, 'worker');

  Stream<List<ClientProject>> _watchMemberProjects(
          String userId, String projectRole) =>
      _members
          .where('userId', isEqualTo: userId)
          .where('projectRole', isEqualTo: projectRole)
          .where('isActive', isEqualTo: true)
          .snapshots()
          .asyncMap((members) async {
        final ids = members.docs
            .map((doc) => doc.data()['projectId'] as String? ?? '')
            .where((id) => id.isNotEmpty)
            .toList();
        // Una obra eliminada (borrado lógico) deja de ser legible para el
        // cliente; se descarta en vez de romper la lista completa.
        final docs = await Future.wait(ids.map((id) => _projects
            .doc(id)
            .get()
            .then<DocumentSnapshot<Map<String, dynamic>>?>((doc) => doc)
            .catchError((Object _) => null,
                test: (error) =>
                    error is FirebaseException &&
                    error.code == 'permission-denied')));
        final result = docs
            .whereType<DocumentSnapshot<Map<String, dynamic>>>()
            .where((doc) => doc.exists && doc.data()?['isDeleted'] != true)
            .map(ClientProject.fromFirestore)
            .toList();
        result.sort((a, b) => a.projectNumber.compareTo(b.projectNumber));
        return result;
      });

  @override
  Stream<ClientProject?> watchProject(String projectId) => _projects
      .doc(projectId)
      .snapshots()
      .map((doc) => doc.exists ? ClientProject.fromFirestore(doc) : null);

  @override
  Stream<ClientProjectStatus?> watchStatus(String projectId) => _statuses
      .doc(projectId)
      .snapshots()
      .map((doc) => doc.exists ? ClientProjectStatus.fromFirestore(doc) : null);

  @override
  Stream<List<ClientMilestone>> watchPublishedMilestones(String projectId) =>
      _milestones
          .where('projectId', isEqualTo: projectId)
          .where('isPublished', isEqualTo: true)
          .orderBy('order')
          .snapshots()
          .map((items) =>
              items.docs.map(ClientMilestone.fromFirestore).toList());

  @override
  Stream<ClientMilestone?> watchMilestone(String sourceActivityId) =>
      _milestones
          .doc(sourceActivityId)
          .snapshots()
          .map((doc) => doc.exists ? ClientMilestone.fromFirestore(doc) : null);

  @override
  Future<void> publishStatus({
    required Project project,
    required num progressPercentage,
    String? progressMessage,
    required UserProfile actor,
  }) async {
    if (actor.role != UserRole.admin) {
      throw StateError(
          'Solo el administrador puede publicar el avance del cliente.');
    }
    final error = ClientProjectStatus.validateProgress(progressPercentage);
    if (error != null) throw ArgumentError(error);
    final message = progressMessage?.trim();
    final reference = _statuses.doc(project.id);
    await _firestore.runTransaction((transaction) async {
      final current = await transaction.get(reference);
      final data = <String, dynamic>{
        'projectId': project.id,
        'progressPercentage': progressPercentage,
        'progressMessage': message == null || message.isEmpty ? null : message,
        'isPublished': true,
        'updatedBy': actor.uid,
        'updatedAt': FieldValue.serverTimestamp(),
      };
      if (!current.exists) {
        data.addAll({
          'publishedBy': actor.uid,
          'publishedAt': FieldValue.serverTimestamp(),
        });
      }
      transaction.set(reference, data, SetOptions(merge: true));
      // Existing projects are backfilled only when Admin deliberately starts
      // publishing client information; no destructive migration is required.
      transaction.set(_projects.doc(project.id), _safeProject(project),
          SetOptions(merge: true));
    });
    await _timeline.recordEvent(
        ProjectTimelineEventDraft(
          projectId: project.id,
          type: ProjectTimelineEventType.clientProgressPublished,
          title: 'Actualización publicada al cliente',
          description:
              '${actor.fullName} publicó una actualización para el cliente.',
          entityType: TimelineEntityType.clientStatus,
          entityId: project.id,
          metadata: {'clientProgressPercentage': progressPercentage},
        ),
        actor);
    for (final clientId in project.clientIds.toSet()) {
      try {
        await _notifications.notify(
          recipientId: clientId,
          type: NotificationType.clientProgressPublished,
          title: 'Actualización de tu obra',
          message: 'Hay una nueva actualización del avance de tu obra.',
          entityType: NotificationEntityType.clientProjectStatus,
          entityId: project.id,
          projectId: project.id,
          metadata: {'projectName': project.name},
        );
      } catch (_) {
        // Publishing client-visible status must not be rolled back by a
        // transient inbox write failure.
      }
    }
  }

  @override
  Future<void> setMilestonePublished({
    required Project project,
    required ProjectActivity activity,
    required bool isPublished,
    required UserProfile actor,
  }) async {
    if (actor.role != UserRole.admin) {
      throw StateError(
          'Solo el administrador puede publicar hitos para el cliente.');
    }
    if (activity.projectId != project.id) {
      throw StateError('La actividad no pertenece a esta obra.');
    }
    if (isPublished && activity.status.value != 'completed') {
      throw StateError(
          'Solo puedes publicar actividades internas completadas.');
    }
    final reference = _milestones.doc(activity.id);
    final values = <String, dynamic>{
      'projectId': project.id,
      'sourceActivityId': activity.id,
      'title': activity.title,
      'description': activity.description.isEmpty ? null : activity.description,
      'completedAt': activity.updatedAt,
      'order': activity.order,
      'isPublished': isPublished,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (isPublished) {
      values['publishedBy'] = actor.uid;
      values['publishedAt'] = FieldValue.serverTimestamp();
    }
    final batch = _firestore.batch();
    batch.set(_projects.doc(project.id), _safeProject(project),
        SetOptions(merge: true));
    batch.set(reference, values, SetOptions(merge: true));
    await batch.commit();
    if (isPublished) {
      await _timeline.recordEvent(
          ProjectTimelineEventDraft(
            projectId: project.id,
            type: ProjectTimelineEventType.clientMilestonePublished,
            title: 'Hito publicado al cliente',
            description:
                '${actor.fullName} publicó al cliente la actividad ${activity.title}.',
            entityType: TimelineEntityType.clientMilestone,
            entityId: activity.id,
            metadata: {'activityTitle': activity.title},
          ),
          actor);
    }
  }
}

final clientProjectRepositoryProvider = Provider<ClientProjectRepository>(
  (_) => FirestoreClientProjectRepository(FirebaseFirestore.instance),
);
