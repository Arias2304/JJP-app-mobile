import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

import '../../features/users/domain/user_profile.dart';
import '../errors/error_reporter.dart';

/// Firebase Crashlytics wiring. Only release/profile builds send reports, so
/// local development and tests never pollute the dashboard.
///
/// Privacy: reports are tagged with the Firebase UID and role only — never
/// the e-mail, name or phone number.
abstract final class CrashReporting {
  static bool _enabled = false;

  static Future<void> initialize() async {
    try {
      final crashlytics = FirebaseCrashlytics.instance;
      await crashlytics.setCrashlyticsCollectionEnabled(!kDebugMode);
      if (kDebugMode) return;
      _enabled = true;

      // Uncaught Flutter framework errors (build/layout/render).
      FlutterError.onError = crashlytics.recordFlutterFatalError;
      // Uncaught asynchronous errors outside the Flutter framework.
      PlatformDispatcher.instance.onError = (error, stack) {
        crashlytics.recordError(error, stack, fatal: true);
        return true;
      };
      // Handled errors that the app turned into a friendly message.
      ErrorReporter.install((error, stack, {required code, reason}) {
        crashlytics.recordError(
          error,
          stack,
          reason: reason ?? 'Error controlado mostrado al usuario',
          information: [if (code.isNotEmpty) 'firebase_code: $code'],
        );
      });
    } catch (_) {
      // Crash reporting is diagnostic only; it must never block start-up.
      _enabled = false;
    }
  }

  /// Tags subsequent reports with the signed-in user (or clears them).
  static Future<void> setUser(UserProfile? user) async {
    if (!_enabled) return;
    try {
      final crashlytics = FirebaseCrashlytics.instance;
      await crashlytics.setUserIdentifier(user?.uid ?? '');
      await crashlytics.setCustomKey('role', user?.role?.value ?? 'signed_out');
    } catch (_) {
      // Ignore: diagnostics must not affect the session.
    }
  }
}
