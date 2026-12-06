import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../features/auth/domain/access_state.dart';
import '../../features/auth/presentation/auth_providers.dart';
import '../../features/notifications/presentation/notification_providers.dart';
import '../../features/users/domain/user_profile.dart';

/// A real, top-level destination exposed by the application.
///
/// This is deliberately separate from the router: the router remains the
/// authority for deep-link protection, while this model controls only what a
/// valid user can discover in the navigation UI.
class AppNavigationItem {
  const AppNavigationItem({
    required this.id,
    required this.label,
    required this.icon,
    required this.allowedRoles,
    required this.routeFor,
    required this.matchesLocation,
    this.labelFor,
    this.isSecondary = false,
  });

  final String id;
  final String label;
  final IconData icon;
  final Set<UserRole> allowedRoles;
  final String Function(UserRole role) routeFor;
  final bool Function(String location) matchesLocation;
  final String Function(UserRole role)? labelFor;
  final bool isSecondary;

  bool isAvailableTo(UserRole role) => allowedRoles.contains(role);
  String displayLabel(UserRole role) => labelFor?.call(role) ?? label;
}

bool _routeOrChild(String location, String route) =>
    location == route || location.startsWith('$route/');

/// The only destinations rendered by [AppNavigationDrawer].  Every route
/// below is declared in app_router.dart and is protected there with
/// [AccessGuard]; do not use this list as an authorization boundary.
final appNavigationItems = <AppNavigationItem>[
  AppNavigationItem(
    id: 'home',
    label: 'Inicio',
    icon: Icons.home_outlined,
    allowedRoles: UserRole.values.toSet(),
    routeFor: dashboardPathFor,
    matchesLocation: (location) => _routeOrChild(location, '/dashboard'),
  ),
  AppNavigationItem(
    id: 'projects',
    label: 'Obras',
    icon: Icons.apartment_outlined,
    allowedRoles: const {UserRole.admin, UserRole.manager, UserRole.supervisor},
    routeFor: (_) => '/projects',
    matchesLocation: (location) => _routeOrChild(location, '/projects'),
    labelFor: (role) => role == UserRole.admin ? 'Obras' : 'Mis obras',
  ),
  AppNavigationItem(
    id: 'users',
    label: 'Usuarios',
    icon: Icons.people_outline,
    allowedRoles: const {UserRole.admin},
    routeFor: (_) => '/admin/users',
    matchesLocation: (location) => _routeOrChild(location, '/admin/users'),
  ),
  AppNavigationItem(
    id: 'tasks',
    label: 'Tareas',
    icon: Icons.checklist_outlined,
    allowedRoles: const {UserRole.manager, UserRole.supervisor, UserRole.worker},
    routeFor: (_) => '/tasks',
    matchesLocation: (location) => _routeOrChild(location, '/tasks'),
    labelFor: (role) => role == UserRole.worker ? 'Mis tareas' : 'Tareas',
  ),
  AppNavigationItem(
    id: 'operationalTasks',
    label: 'Tareas operativas',
    icon: Icons.assignment_outlined,
    allowedRoles: const {
      UserRole.admin,
      UserRole.manager,
      UserRole.supervisor,
      UserRole.worker,
    },
    routeFor: (_) => '/operational-tasks',
    matchesLocation: (location) => _routeOrChild(location, '/operational-tasks'),
  ),
  AppNavigationItem(
    id: 'calendar',
    label: 'Calendario',
    icon: Icons.calendar_month_outlined,
    allowedRoles: const {
      UserRole.admin,
      UserRole.manager,
      UserRole.supervisor,
      UserRole.worker,
    },
    routeFor: (_) => '/calendar',
    matchesLocation: (location) => _routeOrChild(location, '/calendar'),
  ),
  AppNavigationItem(
    id: 'clientProjects',
    label: 'Mis obras',
    icon: Icons.apartment_outlined,
    allowedRoles: const {UserRole.client},
    routeFor: (_) => '/client/projects',
    matchesLocation: (location) => _routeOrChild(location, '/client/projects'),
  ),
  AppNavigationItem(
    id: 'notifications',
    label: 'Notificaciones',
    icon: Icons.notifications_outlined,
    allowedRoles: UserRole.values.toSet(),
    routeFor: (_) => '/notifications',
    matchesLocation: (location) => _routeOrChild(location, '/notifications'),
  ),
  AppNavigationItem(
    id: 'profile',
    label: 'Mi perfil',
    icon: Icons.person_outline,
    allowedRoles: UserRole.values.toSet(),
    routeFor: (_) => '/profile',
    matchesLocation: (location) => _routeOrChild(location, '/profile'),
    isSecondary: true,
  ),
];

List<AppNavigationItem> navigationItemsFor(UserRole role,
        {bool secondary = false}) =>
    appNavigationItems
        .where((item) => item.isSecondary == secondary && item.isAvailableTo(role))
        .toList(growable: false);

class AppNavigationScaffold extends StatelessWidget {
  const AppNavigationScaffold({
    required this.body,
    this.title = 'JJP Ingeniería',
    this.actions = const [],
    this.bottom,
    this.floatingActionButton,
    this.showNotifications = true,
    super.key,
  });

  final Widget body;
  final String title;
  final List<Widget> actions;
  final PreferredSizeWidget? bottom;
  final Widget? floatingActionButton;
  final bool showNotifications;

  @override
  Widget build(BuildContext context) => Scaffold(
        drawer: const AppNavigationDrawer(),
        appBar: AppBar(
          title: Text(title),
          bottom: bottom,
          actions: [
            ...actions,
            if (showNotifications) const _NotificationsButton(),
          ],
        ),
        floatingActionButton: floatingActionButton,
        body: body,
      );
}

class AppNavigationDrawer extends ConsumerWidget {
  const AppNavigationDrawer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(accessStateProvider).valueOrNull;
    final user = access?.user;
    if (access?.status != AccessStatus.valid || user?.role == null) {
      return const Drawer(child: Center(child: CircularProgressIndicator()));
    }
    final role = user!.role!;
    final location = GoRouterState.of(context).uri.path;
    final primary = navigationItemsFor(role);
    final secondary = navigationItemsFor(role, secondary: true);
    return Drawer(
      child: SafeArea(
        child: Column(children: [
          _DrawerHeader(user: user),
          Expanded(
            child: ListView(children: [
              for (final item in primary)
                _DrawerItem(item: item, role: role, location: location),
              const Divider(indent: 16, endIndent: 16),
              for (final item in secondary)
                _DrawerItem(item: item, role: role, location: location),
              ListTile(
                leading: const Icon(Icons.logout_outlined, color: AppColors.danger),
                title: const Text('Cerrar sesión',
                    style: TextStyle(
                        color: AppColors.danger, fontWeight: FontWeight.w700)),
                onTap: () async {
                  final router = GoRouter.of(context);
                  Navigator.of(context).pop();
                  await ref.read(authControllerProvider.notifier).signOut();
                  router.go('/login');
                },
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _DrawerHeader extends StatelessWidget {
  const _DrawerHeader({required this.user});
  final UserProfile user;

  @override
  Widget build(BuildContext context) {
    final initials = user.fullName
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .take(2)
        .map((part) => part[0].toUpperCase())
        .join();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 20, 16, 18),
      color: AppColors.primary,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CircleAvatar(
          backgroundColor: Colors.white24,
          foregroundColor: Colors.white,
          child: Text(initials.isEmpty ? 'J' : initials),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('JJP Ingeniería',
                style: TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w800, fontSize: 17)),
            const SizedBox(height: 8),
            Text(user.fullName.isEmpty ? 'Usuario JJP' : user.fullName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            Text(user.role!.label,
                style: const TextStyle(color: Colors.white70, fontSize: 12)),
            if (user.email.isNotEmpty)
              Text(user.email,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white70, fontSize: 11)),
          ]),
        ),
      ]),
    );
  }
}

class _DrawerItem extends StatelessWidget {
  const _DrawerItem({
    required this.item,
    required this.role,
    required this.location,
  });

  final AppNavigationItem item;
  final UserRole role;
  final String location;

  @override
  Widget build(BuildContext context) {
    final selected = item.matchesLocation(location);
    return ListTile(
      selected: selected,
      selectedTileColor: AppColors.soft,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      leading: Icon(item.icon, color: selected ? AppColors.primary : AppColors.muted),
      title: Text(item.displayLabel(role),
          style: TextStyle(fontWeight: selected ? FontWeight.w800 : FontWeight.w600)),
      onTap: () {
        final router = GoRouter.of(context);
        Navigator.of(context).pop();
        if (selected) return;
        final route = item.routeFor(role);
        if (item.id == 'profile') {
          router.push(route);
        } else {
          router.go(route);
        }
      },
    );
  }
}

class _NotificationsButton extends ConsumerWidget {
  const _NotificationsButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.watch(unreadNotificationsCountProvider).valueOrNull ?? 0;
    return IconButton(
      tooltip: 'Notificaciones',
      onPressed: () {
        if (GoRouterState.of(context).uri.path != '/notifications') {
          context.go('/notifications');
        }
      },
      icon: Stack(clipBehavior: Clip.none, children: [
        const Icon(Icons.notifications_outlined),
        if (unread > 0)
          Positioned(
            top: -6,
            right: -7,
            child: Container(
              constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
              padding: const EdgeInsets.symmetric(horizontal: 3),
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                  color: AppColors.danger, shape: BoxShape.circle),
              child: Text('$unread',
                  style: const TextStyle(
                      color: Colors.white, fontSize: 9, fontWeight: FontWeight.w800)),
            ),
          ),
      ]),
    );
  }
}
