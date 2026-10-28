import 'package:flutter_test/flutter_test.dart';
import 'package:jjp_ingenieria/features/notifications/domain/app_notification.dart';

void main() {
  test('creates a valid typed notification payload', () {
    const notification = AppNotification(
      id: 'notification-1',
      userId: 'worker-1',
      type: NotificationType.taskAssigned,
      title: 'Nueva tarea asignada',
      message: 'Se te asignó: Instalar tomas.',
      entityType: NotificationEntityType.task,
      entityId: 'task-1',
      projectId: 'project-1',
      isRead: false,
      metadata: {'taskTitle': 'Instalar tomas'},
    );

    final data = notification.toCreateMap();
    expect(data['userId'], 'worker-1');
    expect(data['type'], 'taskAssigned');
    expect(data['entityType'], 'task');
    expect(data['isRead'], isFalse);
    expect(data['createdBySystem'], isTrue);
  });

  test('unknown persisted enum values use safe fallbacks', () {
    expect(NotificationTypeX.fromValue('future_value'),
        NotificationType.projectUpdated);
    expect(NotificationEntityTypeX.fromValue('future_value'),
        NotificationEntityType.project);
  });
}
