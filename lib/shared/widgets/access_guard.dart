import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/domain/access_state.dart';
import '../../features/auth/presentation/auth_providers.dart';
import '../../features/users/domain/user_profile.dart';
import 'app_loader.dart';

/// Botón "atrás" del sistema: si la pantalla está sobre otra, vuelve a ella
/// (comportamiento normal). Si es la primera de la pila y no es el inicio
/// (por ejemplo, una sección abierta desde el menú), vuelve al inicio en vez
/// de cerrar la app. Así la última pantalla antes de salir siempre es el
/// inicio con las obras.
class HomeBackScope extends StatelessWidget {
  const HomeBackScope({required this.home, required this.child, super.key});
  final String home;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isHome = GoRouterState.of(context).uri.path == home;
    return PopScope(
      canPop: isHome || Navigator.of(context).canPop(),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && context.mounted) context.go(home);
      },
      child: child,
    );
  }
}

class AccessGuard extends ConsumerWidget {
  const AccessGuard(
      {required this.child, this.requiredRole, this.allowedRoles, super.key});
  final Widget child;
  final UserRole? requiredRole;
  final List<UserRole>? allowedRoles;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(accessStateProvider);
    final state = access.valueOrNull;
    if (state?.status == AccessStatus.valid &&
        (requiredRole == null || state!.user!.role == requiredRole) &&
        (allowedRoles == null || allowedRoles!.contains(state!.user!.role))) {
      return HomeBackScope(home: dashboardPathFor(state!.user!.role!), child: child);
    }
    if (state?.status == AccessStatus.valid && state?.user?.role != null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_outline_rounded, size: 48),
                const SizedBox(height: 12),
                const Text('No tienes permiso para acceder a esta sección.'),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => context.go(
                    dashboardPathFor(state!.user!.role!),
                  ),
                  child: const Text('Volver al inicio'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return const AppLoader();
  }
}
