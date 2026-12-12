import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/router/app_router.dart';
import 'core/services/crash_reporting.dart';
import 'features/auth/domain/access_state.dart';
import 'core/services/firebase_bootstrap.dart';
import 'core/services/notification_navigation_service.dart';
import 'core/services/push_notification_service.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/presentation/auth_providers.dart';
import 'shared/widgets/configuration_required_page.dart';

/// Reserva el espacio de la barra de navegación de Android (botones atrás,
/// inicio, recientes) en todas las pantallas. Con pantalla completa
/// (edge-to-edge, obligatoria desde Android 15) esa barra se dibuja encima de
/// la app y tapaba el último botón de los formularios. Solo se ajusta el
/// borde inferior: arriba ya lo resuelve el AppBar.
class SystemNavigationInset extends StatelessWidget {
  const SystemNavigationInset({required this.child, super.key});
  final Widget child;
  @override
  Widget build(BuildContext context) => ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: SafeArea(
            top: false, left: false, right: false, child: child),
      );
}

class JjpApp extends ConsumerStatefulWidget {
  const JjpApp({this.onRetryFirebase, super.key});

  /// Vuelve a intentar iniciar Firebase (solo cuando falló al abrir).
  final Future<void> Function()? onRetryFirebase;

  @override
  ConsumerState<JjpApp> createState() => _JjpAppState();
}

class _JjpAppState extends ConsumerState<JjpApp> {
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  ProviderSubscription<AsyncValue<User?>>? _authSubscription;
  ProviderSubscription<AsyncValue<AccessState>>? _accessSubscription;
  bool _pushStarted = false;

  @override
  void initState() {
    super.initState();
  }

  void _startPushWhenFirebaseIsReady() {
    if (_pushStarted) return;
    _pushStarted = true;
    // Tag crash reports with UID + role (never e-mail) for the active session.
    _accessSubscription = ref.listenManual<AsyncValue<AccessState>>(
      accessStateProvider,
      (_, next) {
        final access = next.valueOrNull;
        if (access == null || access.status == AccessStatus.loading) return;
        CrashReporting.setUser(
            access.status == AccessStatus.valid ? access.user : null);
      },
      fireImmediately: true,
    );
    _authSubscription = ref.listenManual<AsyncValue<User?>>(
      authStateProvider,
      (_, next) {
        final user = next.valueOrNull;
        if (user != null) _registerDevice(user.uid);
      },
      fireImmediately: true,
    );
    _initializePush();
  }

  Future<void> _initializePush() async {
    await ref.read(pushNotificationServiceProvider).initialize(
          onForeground: (message) {
            final text = message.body ?? message.title;
            if (text != null && text.isNotEmpty) {
              _messengerKey.currentState
                  ?.showSnackBar(SnackBar(content: Text(text)));
            }
          },
          onNotificationTap: (notification) async {
            final route = NotificationNavigationService.routeFor(notification);
            if (route == null) {
              _showUnavailable();
              return;
            }
            ref.read(appRouterProvider).push(route);
          },
          onAuthenticationRequired: () =>
              ref.read(appRouterProvider).go('/login'),
          onUnavailable: _showUnavailable,
        );
  }

  Future<void> _registerDevice(String userId) async {
    try {
      await ref.read(pushNotificationServiceProvider).registerForUser(userId);
    } catch (_) {
      // FCM is an additional channel and must never block a successful login.
    }
  }

  void _showUnavailable() => _messengerKey.currentState?.showSnackBar(
        const SnackBar(
            content: Text('Esta información ya no está disponible.')),
      );

  @override
  void dispose() {
    _authSubscription?.close();
    _accessSubscription?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final firebaseAvailable = ref.watch(firebaseAvailableProvider);
    if (!firebaseAvailable) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.theme,
        builder: (context, child) => SystemNavigationInset(child: child!),
        home: ConfigurationRequiredPage(onRetry: widget.onRetryFirebase),
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _startPushWhenFirebaseIsReady();
    });
    return MaterialApp.router(
      scaffoldMessengerKey: _messengerKey,
      debugShowCheckedModeBanner: false,
      title: 'JJP Ingeniería',
      theme: AppTheme.theme,
      routerConfig: ref.watch(appRouterProvider),
      builder: (context, child) => SystemNavigationInset(child: child!),
    );
  }
}
