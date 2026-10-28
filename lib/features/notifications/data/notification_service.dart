import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/app_notification.dart';
import 'notification_repository.dart';

/// The only application service that builds notification documents. Widgets
/// call action controllers, never Firestore notification writes directly.
class NotificationService {
  NotificationService(this._repository);
  final NotificationRepository _repository;

  Future<void> notify({
    required String recipientId,
    required NotificationType type,
    required String title,
    required String message,
    required NotificationEntityType entityType,
    required String entityId,
    String? projectId,
    Map<String, dynamic> metadata = const {},
  }) => _repository.createNotification(AppNotification(
        id: FirebaseFirestore.instance.collection('notifications').doc().id,
        userId: recipientId,
        type: type,
        title: title,
        message: message,
        entityType: entityType,
        entityId: entityId,
        projectId: projectId,
        isRead: false,
        metadata: metadata,
      ));

  Future<void> notifyTaskAssigned({
    required String workerId,
    required String taskId,
    required String projectId,
    required String taskTitle,
  }) => notify(
        recipientId: workerId,
        type: NotificationType.taskAssigned,
        title: 'Nueva tarea asignada',
        message: 'Se te asignó: $taskTitle.',
        entityType: NotificationEntityType.task,
        entityId: taskId,
        projectId: projectId,
        metadata: {'taskTitle': taskTitle},
      );

  Future<void> notifyOperationalTask({
    required String recipientId,
    required String taskId,
    required String title,
    required String message,
    required NotificationType type,
    String? projectId,
  }) => notify(
        recipientId: recipientId,
        type: type,
        title: title,
        message: message,
        entityType: NotificationEntityType.operationalTask,
        entityId: taskId,
        projectId: projectId,
      );
}

final notificationServiceProvider = Provider<NotificationService>(
  (ref) => NotificationService(ref.watch(notificationRepositoryProvider)),
);
