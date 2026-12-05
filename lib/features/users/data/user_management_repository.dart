import 'package:cloud_functions/cloud_functions.dart';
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

abstract interface class UserManagementRepository {
  Future<String> create(ManagedUserDraft draft, String requestId);
  Future<void> update(String uid, {required String fullName, String? phoneNumber, UserRole? role});
  Future<void> setActive(String uid, bool isActive);
  Future<void> resetAccess(String uid);
}

class FunctionsUserManagementRepository implements UserManagementRepository {
  FunctionsUserManagementRepository(this._functions);
  final FirebaseFunctions _functions;

  Future<Map<String, dynamic>> _call(String name, Map<String, Object?> data) async {
    final result = await _functions.httpsCallable(name).call<Map<String, dynamic>>(data);
    return result.data;
  }

  @override
  Future<String> create(ManagedUserDraft draft, String requestId) async {
    final result = await _call('createManagedUser', {...draft.toJson(), 'requestId': requestId});
    return result['uid'] as String;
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
  Future<void> resetAccess(String uid) => _call('requestManagedUserPasswordReset', {'uid': uid});
}

final userManagementRepositoryProvider = Provider<UserManagementRepository>(
  (_) => FunctionsUserManagementRepository(
      FirebaseFunctions.instanceFor(region: 'southamerica-east1')),
);
