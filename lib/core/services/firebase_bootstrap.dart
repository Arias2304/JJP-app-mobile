import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../firebase_options.dart';

/// False means that Firebase could not be initialized on this launch.
final firebaseAvailableProvider = Provider<bool>((_) => true);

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
          options: DefaultFirebaseOptions.currentPlatform,
        );
        lastErrorCode = null;
        return true;
      } on FirebaseException catch (error) {
        // Ya inicializada por el lado nativo: se puede usar.
        if (error.code == 'duplicate-app') return true;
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
