import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

abstract interface class AuthRepository {
  Stream<User?> authStateChanges();
  Future<void> signInWithEmailAndPassword(
      {required String email, required String password});
  Future<void> signOut();
  Future<void> resetPassword(String email);
}

class FirebaseAuthRepository implements AuthRepository {
  FirebaseAuthRepository(this._auth);
  final FirebaseAuth _auth;

  @override
  Stream<User?> authStateChanges() => _auth.authStateChanges();

  @override
  Future<void> signInWithEmailAndPassword(
      {required String email, required String password}) async {
    await _auth.signInWithEmailAndPassword(email: email, password: password);
  }

  @override
  Future<void> signOut() => _auth.signOut();

  @override
  Future<void> resetPassword(String email) =>
      _auth.sendPasswordResetEmail(email: email);
}

final authRepositoryProvider = Provider<AuthRepository>(
    (_) => FirebaseAuthRepository(FirebaseAuth.instance));
