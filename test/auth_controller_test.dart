import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jjp_ingenieria/features/auth/data/auth_repository.dart';
import 'package:jjp_ingenieria/features/auth/presentation/auth_providers.dart';

class FakeAuthRepository implements AuthRepository {
  bool signedOut = false;
  bool signInCalled = false;
  final _stream = StreamController<User?>.broadcast();
  @override
  Stream<User?> authStateChanges() => _stream.stream;
  @override
  Future<void> resetPassword(String email) async {}
  @override
  Future<void> signInWithEmailAndPassword(
      {required String email, required String password}) async {
    signInCalled = true;
  }

  @override
  Future<void> signOut() async {
    signedOut = true;
  }
}

void main() {
  test('login delega al repositorio de autenticación', () async {
    final repository = FakeAuthRepository();
    final controller = AuthController(repository);
    await controller.signIn('admin@test.com', 'secreto');
    expect(repository.signInCalled, isTrue);
    expect(controller.state.completed, isTrue);
    controller.dispose();
  });

  test('logout delega al repositorio de autenticación', () async {
    final repository = FakeAuthRepository();
    final controller = AuthController(repository);
    await controller.signOut();
    expect(repository.signedOut, isTrue);
    controller.dispose();
  });
}
