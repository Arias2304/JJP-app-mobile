import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/services/crash_reporting.dart';
import 'core/services/firebase_bootstrap.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final firebaseAvailable = await FirebaseBootstrap.initialize();
  if (firebaseAvailable) await CrashReporting.initialize();
  runApp(
    ProviderScope(
      overrides: [
        firebaseAvailableProvider.overrideWithValue(firebaseAvailable)
      ],
      child: const JjpApp(),
    ),
  );
}
