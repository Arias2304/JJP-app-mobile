import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/services/crash_reporting.dart';
import 'core/services/firebase_bootstrap.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await _start();
}

/// Inicia Firebase y monta la app. Si Firebase falla, la pantalla de error
/// ofrece "Reintentar", que vuelve a llamar a esta función.
Future<void> _start() async {
  final firebaseAvailable = await FirebaseBootstrap.initialize();
  if (firebaseAvailable) await CrashReporting.initialize();
  runApp(
    ProviderScope(
      // Una clave nueva en cada intento descarta el estado del intento fallido.
      key: UniqueKey(),
      overrides: [
        firebaseAvailableProvider.overrideWithValue(firebaseAvailable)
      ],
      child: JjpApp(onRetryFirebase: firebaseAvailable ? null : _start),
    ),
  );
}
