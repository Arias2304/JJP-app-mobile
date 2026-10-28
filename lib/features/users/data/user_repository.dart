import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/user_profile.dart';

abstract interface class UserRepository {
  Stream<UserProfile?> watchByUid(String uid);
  Stream<List<UserProfile>> watchActiveByRole(UserRole role);
}

class FirestoreUserRepository implements UserRepository {
  FirestoreUserRepository(this._firestore);
  final FirebaseFirestore _firestore;

  @override
  Stream<UserProfile?> watchByUid(String uid) =>
      _firestore.collection('users').doc(uid).snapshots().map(
            (document) =>
                document.exists ? UserProfile.fromFirestore(document) : null,
          );

  @override
  Stream<List<UserProfile>> watchActiveByRole(UserRole role) => _firestore
      .collection('users')
      .where('role', isEqualTo: role.value)
      .where('isActive', isEqualTo: true)
      .snapshots()
      .map((snapshot) => snapshot.docs.map(UserProfile.fromFirestore).toList());
}

final userRepositoryProvider = Provider<UserRepository>(
    (_) => FirestoreUserRepository(FirebaseFirestore.instance));
