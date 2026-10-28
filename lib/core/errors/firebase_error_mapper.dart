import 'package:firebase_auth/firebase_auth.dart';

import 'app_exception.dart';

abstract final class FirebaseErrorMapper {
  static AppException auth(Object error) {
    if (error is! FirebaseAuthException) {
      return const AppException(
          'Ocurrió un error inesperado. Intenta nuevamente');
    }
    switch (error.code) {
      case 'invalid-credential':
      case 'wrong-password':
      case 'user-not-found':
        return const AppException('Correo o contraseña incorrectos');
      case 'user-disabled':
        return const AppException('Tu usuario está deshabilitado');
      case 'network-request-failed':
        return const AppException('No se pudo conectar. Intenta nuevamente');
      case 'invalid-email':
        return const AppException('Ingresa un correo válido');
      case 'too-many-requests':
        return const AppException(
            'Demasiados intentos. Intenta nuevamente más tarde');
      default:
        return const AppException(
            'No fue posible completar la operación. Intenta nuevamente');
    }
  }
}
