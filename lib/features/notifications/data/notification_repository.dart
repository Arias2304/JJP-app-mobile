import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/app_notification.dart';

abstract interface class NotificationRepository {
  Stream<List<AppNotification>> watchForUser(String userId, {int limit = 20});
  Stream<int> watchUnreadCount(String userId);
  Future<void> createNotification(AppNotification notification);
  Future<AppNotification?> findForUser(String notificationId, String userId);
  Future<void> markAsRead(String notificationId);
  Future<void> markAllAsRead(String userId);
}

class FirestoreNotificationRepository implements NotificationRepository {
  FirestoreNotificationRepository(this._firestore);
  final FirebaseFirestore _firestore;
  CollectionReference<Map<String, dynamic>> get _notifications =>
      _firestore.collection('notifications');

  @override
  Stream<List<AppNotification>> watchForUser(String userId, {int limit = 20}) =>
      _notifications
          .where('userId', isEqualTo: userId)
          .orderBy('createdAt', descending: true)
          .limit(limit)
          .snapshots()
          .map((snapshot) =>
              snapshot.docs.map(AppNotification.fromFirestore).toList());

  @override
  Stream<int> watchUnreadCount(String userId) => _notifications
      .where('userId', isEqualTo: userId)
      .where('isRead', isEqualTo: false)
      .snapshots()
      .map((snapshot) => snapshot.size);

  @override
  Future<void> createNotification(AppNotification notification) =>
      _notifications.doc(notification.id).set(notification.toCreateMap());

  @override
  Future<AppNotification?> findForUser(
      String notificationId, String userId) async {
    final document = await _notifications.doc(notificationId).get();
    final data = document.data();
    if (!document.exists || data?['userId'] != userId) return null;
    return AppNotification.fromFirestore(document);
  }

  @override
  Future<void> markAsRead(String notificationId) => _notifications
      .doc(notificationId)
      .update({'isRead': true, 'readAt': FieldValue.serverTimestamp()});

  @override
  Future<void> markAllAsRead(String userId) async {
    final unread = await _notifications
        .where('userId', isEqualTo: userId)
        .where('isRead', isEqualTo: false)
        .get();
    final batch = _firestore.batch();
    for (final document in unread.docs) {
      batch.update(document.reference,
          {'isRead': true, 'readAt': FieldValue.serverTimestamp()});
    }
    if (unread.docs.isNotEmpty) await batch.commit();
  }
}

final notificationRepositoryProvider = Provider<NotificationRepository>(
  (_) => FirestoreNotificationRepository(FirebaseFirestore.instance),
);
