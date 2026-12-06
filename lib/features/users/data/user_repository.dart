import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/user_profile.dart';

abstract interface class UserRepository {
  Stream<UserProfile?> watchByUid(String uid);
  Stream<List<UserProfile>> watchActiveByRole(UserRole role);

  /// Same as [watchActiveByRole] but over the minimal `user_directory`
  /// projection, readable by Gestor and Supervisor.
  Stream<List<UserProfile>> watchDirectoryActiveByRole(UserRole role);
  Stream<List<UserProfile>> watchAssignableForProject(
      String projectId, UserRole role);
  Stream<List<UserProfile>> watchManagedUsers({
    UserRole? role,
    bool? isActive,
    int limit = 50,
  });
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

  @override
  Stream<List<UserProfile>> watchDirectoryActiveByRole(UserRole role) =>
      _firestore
          .collection('user_directory')
          .where('role', isEqualTo: role.value)
          .where('isActive', isEqualTo: true)
          .snapshots()
          .map((snapshot) =>
              snapshot.docs.map(UserProfile.fromDirectory).toList());

  @override
  Stream<List<UserProfile>> watchAssignableForProject(
          String projectId, UserRole role) =>
      _firestore
          .collection('project_assignable_users')
          .where('projectId', isEqualTo: projectId)
          .where('projectRole', isEqualTo: role.value)
          .where('isActive', isEqualTo: true)
          .snapshots()
          .map((snapshot) => snapshot.docs
              .map((document) {
                final data = document.data();
                return UserProfile(
                  uid: data['userId'] as String? ?? '',
                  fullName: data['displayName'] as String? ?? 'Usuario',
                  email: '',
                  role: role,
                  isActive: data['isActive'] == true,
                );
              })
              .where((profile) => profile.uid.isNotEmpty)
              .toList());

  @override
  Stream<List<UserProfile>> watchManagedUsers({
    UserRole? role,
    bool? isActive,
    int limit = 50,
  }) {
    Query<Map<String, dynamic>> query = _firestore.collection('users');
    if (role != null) query = query.where('role', isEqualTo: role.value);
    if (isActive != null) query = query.where('isActive', isEqualTo: isActive);
    // The bounded page keeps the administration view from downloading every
    // profile. Text filtering is deliberately local to these loaded results.
    return query.orderBy('fullName').limit(limit).snapshots().map(
        (snapshot) => snapshot.docs.map(UserProfile.fromFirestore).toList());
  }
}

final userRepositoryProvider = Provider<UserRepository>(
    (_) => FirestoreUserRepository(FirebaseFirestore.instance));
