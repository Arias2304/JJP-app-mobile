import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../firebase_options.dart';

/// False means that Firebase could not be initialized on this launch.
final firebaseAvailableProvider = Provider<bool>((_) => true);

/// Emuladores locales de Firebase para probar sin tocar el proyecto real.
/// Solo en debug y solo si se pide explícitamente:
///   flutter run --dart-define=USE_FIREBASE_EMULATORS=true
/// (ver docs/emuladores.md). El APK de QA y `flutter run` normal usan el
/// proyecto real.
abstract final class FirebaseEmulators {
  static const requested = bool.fromEnvironment('USE_FIREBASE_EMULATORS');
  /// 10.0.2.2 es el computador visto desde el emulador de Android.
  static const host = String.fromEnvironment('FIREBASE_EMULATOR_HOST',
      defaultValue: '10.0.2.2');
  /// Proyecto `demo-`: el SDK no puede alcanzar recursos reales con él.
  static const projectId = 'demo-jjp-local';
  static bool get enabled => kDebugMode && requested;
  static bool _connected = false;

  static FirebaseOptions options(FirebaseOptions real) => enabled
      ? real.copyWith(
          projectId: projectId, storageBucket: '$projectId.appspot.com')
      : real;

  static Future<void> connect() async {
    if (!enabled || _connected) return;
    _connected = true;
    await FirebaseAuth.instance.useAuthEmulator(host, 9099);
    FirebaseFirestore.instance.useFirestoreEmulator(host, 8085);
    await FirebaseStorage.instance.useStorageEmulator(host, 9199);
    FirebaseFunctions.instanceFor(region: 'southamerica-east1')
        .useFunctionsEmulator(host, 5001);
    debugPrint('JJP emuladores: proyecto '
        '${Firebase.app().options.projectId} en $host');
  }
}

abstract final class FirebaseBootstrap {
  /// Código del último fallo al iniciar Firebase (sin mensajes internos ni
  /// datos del usuario), para mostrarlo en pantalla y poder diagnosticarlo.
  static String? lastErrorCode;

  /// Reintenta unas veces: un fallo del canal nativo justo al abrir la app
  /// (por ejemplo tras instalar una actualización) suele ser transitorio.
  static Future<bool> initialize({int attempts = 3}) async {
    for (var attempt = 1; attempt <= attempts; attempt++) {
      try {
        await Firebase.initializeApp(
          options: FirebaseEmulators.options(
              DefaultFirebaseOptions.currentPlatform),
        );
        await FirebaseEmulators.connect();
        lastErrorCode = null;
        return true;
      } on FirebaseException catch (error) {
        // Ya inicializada por el lado nativo: se puede usar.
        if (error.code == 'duplicate-app') {
          await FirebaseEmulators.connect();
          return true;
        }
        lastErrorCode = '${error.plugin}/${error.code}';
      } on PlatformException catch (error) {
        lastErrorCode = 'platform/${error.code}';
      } catch (error) {
        lastErrorCode = error.runtimeType.toString();
      }
      if (attempt < attempts) {
        await Future<void>.delayed(Duration(milliseconds: 400 * attempt));
      }
    }
    return false;
  }
}
