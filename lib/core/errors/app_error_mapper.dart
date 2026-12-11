import 'app_exception.dart';
import 'error_reporter.dart';

/// Translates infrastructure exceptions into messages that can safely be shown
/// to a user. Keep backend error details in logs, never in the interface.
/// Unexpected errors are also sent to [ErrorReporter] (Crashlytics in release).
abstract final class AppErrorMapper {
  static AppException map(Object error, [StackTrace? stack]) {
    if (error is AppException) return error;
    final ruleMessage = _businessRuleMessage(error);
    if (ruleMessage != null) return AppException(ruleMessage);
    ErrorReporter.report(error, stack);
    return AppException(_messageForCode(ErrorReporter.codeOf(error)));
  }

  static String message(Object error) => map(error).message;

  /// Los repositorios rechazan una operación con `StateError`/`ArgumentError`
  /// y un mensaje en español para el usuario ("Ya existe una obra con este
  /// número."). Esos mensajes se muestran tal cual. Se reconocen porque son
  /// oraciones terminadas en punto; los errores internos de Dart ("No
  /// element", "Bad state...") no lo son y siguen saliendo como mensaje
  /// genérico y reportándose.
  static String? _businessRuleMessage(Object error) {
    final Object? message = switch (error) {
      StateError value => value.message,
      ArgumentError value => value.message,
      _ => null,
    };
    if (message is! String) return null;
    final text = message.trim();
    return text.length > 3 && text.length <= 200 && text.endsWith('.')
        ? text
        : null;
  }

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
