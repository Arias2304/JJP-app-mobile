import 'package:cloud_firestore/cloud_firestore.dart';

/// A device belongs to a user session, never to a globally shared `fcmToken`
/// field. The document ID is a locally persisted, non-identifying installation
/// ID, so the same user can have several active devices.
abstract interface class DeviceRegistry {
  Future<void> register({
    required String userId,
    required String installationId,
    required String token,
    required String platform,
  });

  Future<void> deactivate({
    required String userId,
    required String installationId,
  });
}

class FirestoreDeviceRegistry implements DeviceRegistry {
  FirestoreDeviceRegistry(this._firestore);
  final FirebaseFirestore _firestore;

  DocumentReference<Map<String, dynamic>> _device(
    String userId,
    String installationId,
  ) =>
      _firestore
          .collection('users')
          .doc(userId)
          .collection('devices')
          .doc(installationId);

  @override
  Future<void> register({
    required String userId,
    required String installationId,
    required String token,
    required String platform,
  }) async {
    final device = _device(userId, installationId);
    await _firestore.runTransaction((transaction) async {
      final current = await transaction.get(device);
      transaction.set(
          device,
          {
            'token': token,
            'platform': platform,
            'deviceId': installationId,
            'isActive': true,
            'updatedAt': FieldValue.serverTimestamp(),
            'lastSeenAt': FieldValue.serverTimestamp(),
            if (!current.exists) 'createdAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true));
    });
  }

  @override
  Future<void> deactivate({
    required String userId,
    required String installationId,
  }) async {
    final device = _device(userId, installationId);
    // A user who denied permission never receives a device document; logout
    // must still succeed in that legitimate case.
    if (!(await device.get()).exists) return;
    await device.update({
      'isActive': false,
      'updatedAt': FieldValue.serverTimestamp(),
      'lastSeenAt': FieldValue.serverTimestamp(),
    });
  }
}
