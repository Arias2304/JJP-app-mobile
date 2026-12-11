import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/firebase_error_mapper.dart';
import '../../../core/services/push_notification_service.dart';
import '../../users/data/user_repository.dart';
import '../data/auth_repository.dart';
import '../domain/access_state.dart';

final authStateProvider = StreamProvider(
    (ref) => ref.watch(authRepositoryProvider).authStateChanges());

/// Se reconstruye en cada cambio de sesión: al cambiar de usuario se cancela
/// el listener del perfil anterior y se abre el del nuevo. (Antes se usaba
/// `asyncExpand`, que espera a que el stream del perfil termine —un snapshot
/// de Firestore nunca termina— y dejaba la app pegada al primer usuario hasta
/// reiniciarla.)
final accessStateProvider = StreamProvider<AccessState>((ref) {
  final auth = ref.watch(authStateProvider);
  return auth.when(
    loading: () => Stream.value(const AccessState.loading()),
    error: (_, __) => Stream.value(const AccessState.unavailable()),
    data: (authUser) {
      if (authUser == null) return Stream.value(const AccessState.signedOut());
      return ref
          .watch(userRepositoryProvider)
          .watchByUid(authUser.uid)
          .map(accessForProfile)
          // A transient Firestore error (most commonly the listener changing
          // during sign-out or a network interruption) is not an authorization
          // decision.  Keep it distinct from an inactive/missing profile.
          .transform(StreamTransformer.fromHandlers(
            handleError: (error, stackTrace, sink) =>
                sink.add(const AccessState.unavailable()),
          ));
    },
  );
});

class AuthActionState {
  const AuthActionState(
      {this.isLoading = false, this.error, this.completed = false});
  final bool isLoading;
  final String? error;
  final bool completed;

  AuthActionState copyWith({bool? isLoading, String? error, bool? completed}) =>
      AuthActionState(
        isLoading: isLoading ?? this.isLoading,
        error: error,
        completed: completed ?? this.completed,
      );
}

class AuthController extends StateNotifier<AuthActionState> {
  AuthController(this._repository, {Future<void> Function()? beforeSignOut})
      : _beforeSignOut = beforeSignOut,
        super(const AuthActionState());
  final AuthRepository _repository;
  final Future<void> Function()? _beforeSignOut;

  Future<bool> signIn(String email, String password) async {
    state = const AuthActionState(isLoading: true);
    try {
      await _repository.signInWithEmailAndPassword(
          email: email.trim(), password: password);
      state = const AuthActionState(completed: true);
      return true;
    } catch (error) {
      state = AuthActionState(error: FirebaseErrorMapper.auth(error).message);
      return false;
    }
  }

  Future<bool> resetPassword(String email) async {
    state = const AuthActionState(isLoading: true);
    try {
      await _repository.resetPassword(email.trim());
      state = const AuthActionState(completed: true);
      return true;
    } catch (error) {
      state = AuthActionState(error: FirebaseErrorMapper.auth(error).message);
      return false;
    }
  }

  Future<void> signOut() async {
    // Device deactivation is best-effort.  It must run while authenticated,
    // but a connectivity/rules error in that auxiliary write must never leave
    // an authenticated user trapped in the application.
    try {
      await _beforeSignOut?.call();
    } catch (_) {
      // Firebase Auth sign-out below remains the authoritative operation.
    } finally {
      await _repository.signOut();
    }
  }
}

final authControllerProvider =
    StateNotifierProvider.autoDispose<AuthController, AuthActionState>(
  (ref) => AuthController(
    ref.watch(authRepositoryProvider),
    beforeSignOut:
        ref.watch(pushNotificationServiceProvider).deactivateCurrentUser,
  ),
);
