import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'app_exception.dart';

/// Translates infrastructure exceptions into messages that can safely be shown
/// to a user. Keep backend error details in logs, never in the interface.
abstract final class AppErrorMapper {
  static AppException map(Object error) {
    if (error is AppException) return error;

    final code = switch (error) {
      FirebaseAuthException value => value.code,
      FirebaseFunctionsException value => value.code,
      FirebaseException value => value.code,
      _ => '',
    }.toLowerCase();

    return AppException(_messageForCode(code));
  }

  static String message(Object error) => map(error).message;

  static String _messageForCode(String code) => switch (code) {
        'permission-denied' || 'permission_denied' || 'unauthenticated' || 'unauthorized' =>
          'No tienes permisos para realizar esta acción.',
        'network-request-failed' || 'network-error' || 'unavailable' || 'network-unavailable' =>
          'No pudimos conectarnos. Revisa tu conexión e intenta de nuevo.',
        'not-found' || 'not_found' =>
          'La información ya no está disponible.',
        'already-exists' || 'already_exists' =>
          'Este registro ya existe.',
        'deadline-exceeded' || 'deadline_exceeded' || 'timeout' =>
          'La operación tardó demasiado. Intenta nuevamente.',
        'invalid-credential' || 'wrong-password' || 'user-not-found' =>
          'Correo o contraseña incorrectos.',
        'user-disabled' => 'Tu usuario está deshabilitado.',
        'invalid-email' => 'Ingresa un correo válido.',
        'too-many-requests' =>
          'Demasiados intentos. Intenta nuevamente más tarde.',
        'invalid-argument' || 'invalid_argument' =>
          'Revisa los datos ingresados e intenta nuevamente.',
        _ => 'No fue posible completar la operación. Intenta nuevamente.',
      };
}
