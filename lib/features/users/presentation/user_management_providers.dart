import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_error_mapper.dart';
import '../data/user_management_repository.dart';
import '../data/user_repository.dart';
import '../domain/user_profile.dart';

final managedUsersProvider = StreamProvider.autoDispose.family<List<UserProfile>, ({UserRole? role, bool? active})>(
  (ref, filter) => ref.watch(userRepositoryProvider).watchManagedUsers(
        role: filter.role,
        isActive: filter.active,
      ),
);

class UserManagementController extends StateNotifier<AsyncValue<void>> {
  UserManagementController(this.ref) : super(const AsyncData(null));
  final Ref ref;

  Future<T?> _run<T>(Future<T> Function() operation) async {
    state = const AsyncLoading();
    try {
      final result = await operation();
      state = const AsyncData(null);
      return result;
    } catch (error, stack) {
      state = AsyncError(AppErrorMapper.map(error, stack), stack);
      return null;
    }
  }

  Future<ManagedUserCreation?> create(ManagedUserDraft draft) => _run(() =>
      ref.read(userManagementRepositoryProvider).create(draft,
          '${DateTime.now().microsecondsSinceEpoch}_${draft.email.trim().toLowerCase()}'));

  Future<bool> update(UserProfile user, {required String fullName, String? phoneNumber, UserRole? role}) async =>
      (await _run(() async {
        await ref.read(userManagementRepositoryProvider).update(
            user.uid, fullName: fullName, phoneNumber: phoneNumber, role: role);
        return true;
      })) == true;

  Future<bool> setActive(UserProfile user, bool isActive) async =>
      (await _run(() async {
        await ref.read(userManagementRepositoryProvider).setActive(user.uid, isActive);
        return true;
      })) == true;

  Future<({int users, int tasks})?> syncProjections() =>
      _run(() => ref.read(userManagementRepositoryProvider).syncProjections());

  Future<bool> resetAccess(UserProfile user) async =>
      (await _run(() async {
        await ref.read(userManagementRepositoryProvider).resetAccess(user);
        return true;
      })) == true;
}

final userManagementControllerProvider = StateNotifierProvider.autoDispose<
    UserManagementController, AsyncValue<void>>(
  (ref) => UserManagementController(ref),
);
