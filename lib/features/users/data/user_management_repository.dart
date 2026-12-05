import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/user_profile.dart';

class ManagedUserDraft {
  const ManagedUserDraft({
    required this.fullName,
    required this.email,
    required this.role,
    this.phoneNumber,
  });

  final String fullName;
  final String email;
  final UserRole role;
  final String? phoneNumber;

  Map<String, Object?> toJson() => {
        'fullName': fullName.trim(),
        'email': email.trim(),
        'role': role.value,
        'phoneNumber': phoneNumber?.trim(),
      };
}

/// Result of an administrative account creation. [invitationSent] is false
/// when the account exists but the password e-mail could not be sent; the
/// admin can retry with "Restablecer acceso".
typedef ManagedUserCreation = ({String uid, bool invitationSent});

abstract interface class UserManagementRepository {
  Future<ManagedUserCreation> create(ManagedUserDraft draft, String requestId);
  Future<void> update(String uid, {required String fullName, String? phoneNumber, UserRole? role});
  Future<void> setActive(String uid, bool isActive);
  Future<void> resetAccess(UserProfile user);

  /// Rebuilds the server projections (`user_directory`, `worker_task_views`)
  /// for data created before they existed. Safe to run more than once.
  Future<({int users, int tasks})> syncProjections();
}

class FunctionsUserManagementRepository implements UserManagementRepository {
  FunctionsUserManagementRepository(this._functions, this._auth);
  final FirebaseFunctions _functions;
  final FirebaseAuth _auth;

  /// Accounts are created without a password. Firebase Auth's own password
  /// e-mail lets the person define it; it does not sign anyone in or out.
  Future<void> _sendPasswordEmail(String email) async {
    await _auth.setLanguageCode('es');
    await _auth.sendPasswordResetEmail(email: email.trim().toLowerCase());
  }

  Future<Map<String, dynamic>> _call(String name, Map<String, Object?> data) async {
    final result = await _functions.httpsCallable(name).call<Map<String, dynamic>>(data);
    return result.data;
  }

  @override
  Future<ManagedUserCreation> create(
      ManagedUserDraft draft, String requestId) async {
    final result = await _call('createManagedUser', {...draft.toJson(), 'requestId': requestId});
    final uid = result['uid'] as String;
    try {
      await _sendPasswordEmail(draft.email);
      return (uid: uid, invitationSent: true);
    } catch (_) {
      return (uid: uid, invitationSent: false);
    }
  }

  @override
  Future<void> update(String uid, {required String fullName, String? phoneNumber, UserRole? role}) =>
      _call('updateManagedUser', {
        'uid': uid,
        'fullName': fullName.trim(),
        'phoneNumber': phoneNumber?.trim(),
        if (role != null) 'role': role.value,
      });

  @override
  Future<void> setActive(String uid, bool isActive) =>
      _call('setManagedUserActive', {'uid': uid, 'isActive': isActive});

  @override
  Future<({int users, int tasks})> syncProjections() async {
    final directory = await _call('backfillUserDirectory', const {});
    var tasks = 0;
    String? cursor;
    do {
      final page = await _call('backfillWorkerTaskViews', {
        'limit': 100,
        if (cursor != null) 'startAfterTaskId': cursor,
      });
      tasks += (page['processed'] as num? ?? 0).toInt();
      cursor = page['nextTaskId'] as String?;
    } while (cursor != null);
    return (users: (directory['processed'] as num? ?? 0).toInt(), tasks: tasks);
  }

  @override
  Future<void> resetAccess(UserProfile user) async {
    // The callable verifies admin + active target and writes the audit event.
    await _call('requestManagedUserPasswordReset', {'uid': user.uid});
    await _sendPasswordEmail(user.email);
  }
}

final userManagementRepositoryProvider = Provider<UserManagementRepository>(
  (_) => FunctionsUserManagementRepository(
      FirebaseFunctions.instanceFor(region: 'southamerica-east1'),
      FirebaseAuth.instance),
);
