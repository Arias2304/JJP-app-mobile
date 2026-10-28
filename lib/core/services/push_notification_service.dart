import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/notifications/data/device_registry.dart';
import '../../features/notifications/data/notification_repository.dart';
import '../../features/notifications/domain/app_notification.dart';

enum PushPermissionStatus { authorized, denied, notDetermined }

class PushPayload {
  const PushPayload({this.title, this.body, this.data = const {}});
  final String? title;
  final String? body;
  final Map<String, String> data;
}

/// Small boundary around the Firebase plugin. It keeps token lifecycle and
/// navigation testable without a platform Firebase implementation.
abstract interface class PushMessagingGateway {
  Future<PushPermissionStatus> requestPermission();
  Future<PushPermissionStatus> permissionStatus();
  Future<String?> getToken();
  Future<PushPayload?> getInitialMessage();
  Stream<String> get onTokenRefresh;
  Stream<PushPayload> get onMessage;
  Stream<PushPayload> get onMessageOpenedApp;
}

class FirebasePushMessagingGateway implements PushMessagingGateway {
  FirebasePushMessagingGateway(this._messaging);
  final FirebaseMessaging _messaging;

  PushPermissionStatus _status(NotificationSettings settings) {
    switch (settings.authorizationStatus) {
      case AuthorizationStatus.authorized:
      case AuthorizationStatus.provisional:
        return PushPermissionStatus.authorized;
      case AuthorizationStatus.notDetermined:
        return PushPermissionStatus.notDetermined;
      case AuthorizationStatus.denied:
        return PushPermissionStatus.denied;
    }
  }

  PushPayload _payload(RemoteMessage message) => PushPayload(
        title: message.notification?.title,
        body: message.notification?.body,
        data: Map<String, String>.from(message.data),
      );

  @override
  Future<PushPermissionStatus> requestPermission() async =>
      _status(await _messaging.requestPermission());

  @override
  Future<PushPermissionStatus> permissionStatus() async =>
      _status(await _messaging.getNotificationSettings());

  @override
  Future<String?> getToken() => _messaging.getToken();

  @override
  Future<PushPayload?> getInitialMessage() async {
    final message = await _messaging.getInitialMessage();
    return message == null ? null : _payload(message);
  }

  @override
  Stream<String> get onTokenRefresh => _messaging.onTokenRefresh;
  @override
  Stream<PushPayload> get onMessage =>
      FirebaseMessaging.onMessage.map(_payload);
  @override
  Stream<PushPayload> get onMessageOpenedApp =>
      FirebaseMessaging.onMessageOpenedApp.map(_payload);
}

abstract interface class InstallationIdStore {
  Future<String> readOrCreate();
  Future<bool> permissionWasRequested();
  Future<void> markPermissionRequested();
}

class SharedPreferencesInstallationIdStore implements InstallationIdStore {
  static const _installationIdKey = 'push.installation_id';
  static const _permissionRequestedKey = 'push.permission_requested';

  Future<SharedPreferences> get _preferences => SharedPreferences.getInstance();

  @override
  Future<String> readOrCreate() async {
    final preferences = await _preferences;
    final existing = preferences.getString(_installationIdKey);
    if (existing != null && existing.isNotEmpty) return existing;
    final random = Random.secure();
    final id = '${_hex(random, 8)}-${_hex(random, 4)}-4${_hex(random, 3)}-'
        '${8 + random.nextInt(4)}${_hex(random, 3)}-${_hex(random, 12)}';
    await preferences.setString(_installationIdKey, id);
    return id;
  }

  static String _hex(Random random, int length) => List.generate(
        length,
        (_) => random.nextInt(16).toRadixString(16),
      ).join();

  @override
  Future<bool> permissionWasRequested() async =>
      (await _preferences).getBool(_permissionRequestedKey) ?? false;

  @override
  Future<void> markPermissionRequested() async =>
      (await _preferences).setBool(_permissionRequestedKey, true);
}

/// FCM adapter only. Firestore `notifications` remains the source of truth:
/// an incoming payload is resolved against that document before navigation.
class PushNotificationService {
  PushNotificationService({
    required PushMessagingGateway messaging,
    required DeviceRegistry devices,
    required NotificationRepository notifications,
    required InstallationIdStore installation,
  })  : _messaging = messaging,
        _devices = devices,
        _notifications = notifications,
        _installation = installation;

  final PushMessagingGateway _messaging;
  final DeviceRegistry _devices;
  final NotificationRepository _notifications;
  final InstallationIdStore _installation;
  StreamSubscription<String>? _tokenRefreshSubscription;
  StreamSubscription<PushPayload>? _foregroundSubscription;
  StreamSubscription<PushPayload>? _openedSubscription;
  String? _activeUserId;
  String? _installationId;
  PushPayload? _pendingTap;
  bool _initialized = false;
  void Function(PushPayload)? _onForeground;
  Future<void> Function(AppNotification)? _onNotificationTap;
  void Function()? _onAuthenticationRequired;
  void Function()? _onUnavailable;

  Future<void> initialize({
    void Function(PushPayload)? onForeground,
    Future<void> Function(AppNotification)? onNotificationTap,
    void Function()? onAuthenticationRequired,
    void Function()? onUnavailable,
  }) async {
    _onForeground = onForeground;
    _onNotificationTap = onNotificationTap;
    _onAuthenticationRequired = onAuthenticationRequired;
    _onUnavailable = onUnavailable;
    if (_initialized) return;
    _initialized = true;
    _tokenRefreshSubscription =
        _messaging.onTokenRefresh.listen(_onTokenRefresh);
    _foregroundSubscription = _messaging.onMessage.listen((message) {
      _onForeground?.call(message);
    });
    _openedSubscription = _messaging.onMessageOpenedApp.listen(_handleTap);
    final initialMessage = await _messaging.getInitialMessage();
    if (initialMessage != null) await _handleTap(initialMessage);
  }

  Future<void> registerForUser(String userId) async {
    _activeUserId = userId;
    _installationId ??= await _installation.readOrCreate();
    if (await _permissionAllowed()) {
      final token = await _messaging.getToken();
      if (token != null && token.isNotEmpty) {
        await _devices.register(
          userId: userId,
          installationId: _installationId!,
          token: token,
          platform: defaultTargetPlatform.name,
        );
      }
    }
    final pending = _pendingTap;
    _pendingTap = null;
    if (pending != null) await _handleTap(pending);
  }

  Future<bool> _permissionAllowed() async {
    if (!await _installation.permissionWasRequested()) {
      await _installation.markPermissionRequested();
      return (await _messaging.requestPermission()) ==
          PushPermissionStatus.authorized;
    }
    return (await _messaging.permissionStatus()) ==
        PushPermissionStatus.authorized;
  }

  Future<void> _onTokenRefresh(String token) async {
    final userId = _activeUserId;
    final installationId = _installationId;
    if (userId == null || installationId == null || token.isEmpty) return;
    await _devices.register(
      userId: userId,
      installationId: installationId,
      token: token,
      platform: defaultTargetPlatform.name,
    );
  }

  Future<void> deactivateCurrentUser() async {
    final userId = _activeUserId;
    final installationId = _installationId;
    if (userId != null && installationId != null) {
      await _devices.deactivate(userId: userId, installationId: installationId);
    }
    _activeUserId = null;
  }

  Future<void> _handleTap(PushPayload payload) async {
    final userId = _activeUserId;
    if (userId == null) {
      _pendingTap = payload;
      _onAuthenticationRequired?.call();
      return;
    }
    final notificationId = payload.data['notificationId'];
    if (notificationId == null || notificationId.isEmpty) {
      _onUnavailable?.call();
      return;
    }
    final notification =
        await _notifications.findForUser(notificationId, userId);
    if (notification == null) {
      _onUnavailable?.call();
      return;
    }
    await _onNotificationTap?.call(notification);
  }

  Future<void> dispose() async {
    await _tokenRefreshSubscription?.cancel();
    await _foregroundSubscription?.cancel();
    await _openedSubscription?.cancel();
  }
}

final pushNotificationServiceProvider =
    Provider<PushNotificationService>((ref) {
  final service = PushNotificationService(
    messaging: FirebasePushMessagingGateway(FirebaseMessaging.instance),
    devices: FirestoreDeviceRegistry(FirebaseFirestore.instance),
    notifications: ref.watch(notificationRepositoryProvider),
    installation: SharedPreferencesInstallationIdStore(),
  );
  ref.onDispose(service.dispose);
  return service;
});
