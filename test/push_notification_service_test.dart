import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:jjp_ingenieria/core/services/push_notification_service.dart';
import 'package:jjp_ingenieria/features/notifications/data/device_registry.dart';
import 'package:jjp_ingenieria/features/notifications/data/notification_repository.dart';
import 'package:jjp_ingenieria/features/notifications/domain/app_notification.dart';

class FakeMessaging implements PushMessagingGateway {
  PushPermissionStatus status = PushPermissionStatus.authorized;
  String? token = 'token-a';
  int permissionRequests = 0;
  PushPayload? initialMessage;
  final refresh = StreamController<String>.broadcast();
  final messages = StreamController<PushPayload>.broadcast();
  final opened = StreamController<PushPayload>.broadcast();

  @override
  Future<String?> getToken() async => token;
  @override
  Future<PushPayload?> getInitialMessage() async => initialMessage;
  @override
  Stream<PushPayload> get onMessage => messages.stream;
  @override
  Stream<PushPayload> get onMessageOpenedApp => opened.stream;
  @override
  Stream<String> get onTokenRefresh => refresh.stream;
  @override
  Future<PushPermissionStatus> permissionStatus() async => status;
  @override
  Future<PushPermissionStatus> requestPermission() async {
    permissionRequests++;
    return status;
  }
}

class FakeInstallation implements InstallationIdStore {
  bool requested = false;
  @override
  Future<void> markPermissionRequested() async => requested = true;
  @override
  Future<bool> permissionWasRequested() async => requested;
  @override
  Future<String> readOrCreate() async => 'installation-a';
}

class DeviceCall {
  DeviceCall(this.userId, this.installationId, this.token, this.active);
  final String userId;
  final String installationId;
  final String token;
  final bool active;
}

class FakeDevices implements DeviceRegistry {
  final calls = <DeviceCall>[];
  @override
  Future<void> deactivate(
      {required String userId, required String installationId}) async {
    calls.add(DeviceCall(userId, installationId, '', false));
  }

  @override
  Future<void> register({
    required String userId,
    required String installationId,
    required String token,
    required String platform,
  }) async =>
      calls.add(DeviceCall(userId, installationId, token, true));
}

class FakeNotifications implements NotificationRepository {
  AppNotification? notification;
  @override
  Future<void> createNotification(AppNotification notification) async {}
  @override
  Future<AppNotification?> findForUser(
          String notificationId, String userId) async =>
      notification?.id == notificationId && notification?.userId == userId
          ? notification
          : null;
  @override
  Future<void> markAllAsRead(String userId) async {}
  @override
  Future<void> markAsRead(String notificationId) async {}
  @override
  Stream<List<AppNotification>> watchForUser(String userId, {int limit = 20}) =>
      const Stream.empty();
  @override
  Stream<int> watchUnreadCount(String userId) => const Stream.empty();
}

AppNotification notification() => const AppNotification(
      id: 'notification-a',
      userId: 'worker-a',
      type: NotificationType.taskAssigned,
      title: 'Nueva tarea asignada',
      message: 'Se te asignó una tarea.',
      entityType: NotificationEntityType.task,
      entityId: 'task-a',
      projectId: 'project-a',
      isRead: false,
    );

void main() {
  late FakeMessaging messaging;
  late FakeDevices devices;
  late FakeNotifications notifications;
  late PushNotificationService service;

  setUp(() {
    messaging = FakeMessaging();
    devices = FakeDevices();
    notifications = FakeNotifications();
    service = PushNotificationService(
      messaging: messaging,
      devices: devices,
      notifications: notifications,
      installation: FakeInstallation(),
    );
  });

  tearDown(() => service.dispose());

  test('solicita permiso y registra el token por instalación tras login',
      () async {
    await service.initialize();
    await service.registerForUser('worker-a');

    expect(messaging.permissionRequests, 1);
    expect(devices.calls.single.userId, 'worker-a');
    expect(devices.calls.single.installationId, 'installation-a');
    expect(devices.calls.single.token, 'token-a');
  });

  test('actualiza el mismo dispositivo cuando FCM refresca el token', () async {
    await service.initialize();
    await service.registerForUser('worker-a');
    messaging.refresh.add('token-b');
    await Future<void>.delayed(Duration.zero);

    expect(devices.calls.last.token, 'token-b');
    expect(devices.calls.last.userId, 'worker-a');
  });

  test('logout desactiva el dispositivo del usuario actual', () async {
    await service.initialize();
    await service.registerForUser('admin-a');
    await service.deactivateCurrentUser();

    expect(devices.calls.last.active, isFalse);
    expect(devices.calls.last.userId, 'admin-a');
  });

  test('tap resuelve la notificación persistida antes de navegar', () async {
    notifications.notification = notification();
    AppNotification? navigated;
    await service.initialize(
        onNotificationTap: (item) async => navigated = item);
    await service.registerForUser('worker-a');
    messaging.opened
        .add(const PushPayload(data: {'notificationId': 'notification-a'}));
    await Future<void>.delayed(Duration.zero);

    expect(navigated?.entityId, 'task-a');
  });

  test('tap sin sesión abre login y se difiere hasta autenticar', () async {
    notifications.notification = notification();
    var requestedLogin = false;
    AppNotification? navigated;
    await service.initialize(
      onAuthenticationRequired: () => requestedLogin = true,
      onNotificationTap: (item) async => navigated = item,
    );
    messaging.opened
        .add(const PushPayload(data: {'notificationId': 'notification-a'}));
    await Future<void>.delayed(Duration.zero);
    await service.registerForUser('worker-a');

    expect(requestedLogin, isTrue);
    expect(navigated?.id, 'notification-a');
  });
}
