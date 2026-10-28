import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../firebase_options.dart';

/// False means that FlutterFire has not been configured on this installation.
final firebaseAvailableProvider = Provider<bool>((_) => true);

abstract final class FirebaseBootstrap {
  static Future<bool> initialize() async {
    try {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
      return true;
    } on FirebaseException {
      return false;
    } catch (_) {
      return false;
    }
  }
}
