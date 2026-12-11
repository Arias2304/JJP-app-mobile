import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'app_exception.dart';

/// Receives a non-fatal error that should be investigated. [code] is the
/// Firebase error code when there is one (e.g. `permission-denied`).
typedef ErrorSink = void Function(
  Object error,
  StackTrace stack, {
  required String code,
  String? reason,
});

/// Central place for non-fatal error reporting. Pure Dart: it does nothing
/// until a sink is installed (Crashlytics in release builds, see
/// `CrashReporting`), so tests and debug builds never send anything.
abstract final class ErrorReporter {
  static ErrorSink? _sink;
  static final Expando<bool> _alreadyReported = Expando('errorReported');

  /// Errors that describe the user's situation, not a defect in the app:
  /// no network, wrong password, a document someone else deleted, etc.
  static const expectedCodes = {
    'network-request-failed', 'network-error', 'network-unavailable',
    'unavailable', 'deadline-exceeded', 'deadline_exceeded', 'timeout',
    'invalid-credential', 'wrong-password', 'user-not-found', 'invalid-email',
    'user-disabled', 'too-many-requests', 'not-found', 'not_found',
    'already-exists', 'already_exists', 'cancelled', 'canceled',
  };

  static void install(ErrorSink? sink) => _sink = sink;

  static String codeOf(Object error) => switch (error) {
        FirebaseAuthException value => value.code,
        FirebaseFunctionsException value => value.code,
        FirebaseException value => value.code,
        _ => '',
      }
          .toLowerCase();

  /// True for errors that are part of normal use and must not be reported.
  /// [AppException] is already a user-facing message and [ArgumentError] is
  /// form validation.
  static bool isExpected(Object error) =>
      error is AppException ||
      error is ArgumentError ||
      error is FormatException ||
      expectedCodes.contains(codeOf(error));

  /// Reports [error] once. The same error object reaches the mappers on every
  /// rebuild of an error screen; it is only sent the first time.
  static void report(Object error, [StackTrace? stack, String? reason]) {
    final sink = _sink;
    if (sink == null || isExpected(error) || !_markOnce(error)) return;
    try {
      sink(error, stack ?? StackTrace.current,
          code: codeOf(error), reason: reason);
    } catch (_) {
      // Reporting must never break the flow that is handling the error.
    }
  }

  static bool _markOnce(Object error) {
    // Expando cannot be attached to strings, numbers, booleans or records;
    // those are reported without de-duplication.
    if (error is String || error is num || error is bool || error is Record) {
      return true;
    }
    if (_alreadyReported[error] == true) return false;
    _alreadyReported[error] = true;
    return true;
  }
}
