import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../features/auth/presentation/auth_providers.dart';
import '../../features/notifications/presentation/notification_providers.dart';
import '../../features/users/domain/user_profile.dart';

class JjpBottomNavigation extends ConsumerWidget {
  const JjpBottomNavigation({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final role = ref.watch(accessStateProvider).valueOrNull?.user?.role;
    final unread = ref.watch(unreadNotificationsCountProvider).valueOrNull ?? 0;
    final items = <({IconData icon, String label, VoidCallback action})>[
      (
        icon: Icons.home_outlined,
        label: 'Inicio',
        action: () => context.go('/')
      ),
      if (role != UserRole.client && role != UserRole.worker)
        (
          icon: Icons.apartment_outlined,
          label: 'Obras',
          action: () => context.go('/projects')
        ),
      if (role == UserRole.admin)
        (
          icon: Icons.library_books_outlined,
          label: 'Catálogo',
          action: () => context.go('/admin/activity-templates')
        ),
      if (role != UserRole.client && role != UserRole.admin)
        (
          icon: Icons.checklist_outlined,
          label: 'Tareas',
          action: () => context.go('/tasks')
        ),
      if (role != UserRole.client)
        (
          icon: Icons.calendar_month_outlined,
          label: 'Calendario',
          action: () => context.go('/calendar')
        ),
      if (role != UserRole.client)
        (
          icon: Icons.assignment_outlined,
          label: 'Operativas',
          action: () => context.go('/operational-tasks')
        ),
      if (role != UserRole.client)
        (
          icon: Icons.chat_bubble_outline,
          label: 'Mensajes',
          action: () => context.go('/messages')
        ),
      (
        icon: Icons.notifications_outlined,
        label: 'Avisos',
        action: () => context.go('/notifications')
      ),
      (
        icon: Icons.person_outline,
        label: 'Perfil',
        action: () => context.push('/profile')
      ),
    ];
    return Container(
      decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: AppColors.border))),
      padding: const EdgeInsets.fromLTRB(5, 8, 5, 10),
      child: Row(
        children: items
            .map((item) => Expanded(
                  child: InkWell(
                    onTap: item.action,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      if (item.label == 'Avisos')
                        _NotificationBell(unread: unread)
                      else
                        Icon(item.icon, size: 21, color: AppColors.primary),
                      const SizedBox(height: 3),
                      Text(item.label,
                          style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary)),
                    ]),
                  ),
                ))
            .toList(),
      ),
    );
  }
}

class _NotificationBell extends StatelessWidget {
  const _NotificationBell({required this.unread});
  final int unread;
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: () => context.go('/notifications'),
        child: Stack(clipBehavior: Clip.none, children: [
          const Icon(Icons.notifications_outlined, size: 21, color: AppColors.primary),
          if (unread > 0)
            Positioned(
              right: -9,
              top: -8,
              child: Container(
                constraints: const BoxConstraints(minWidth: 15, minHeight: 15),
                padding: const EdgeInsets.symmetric(horizontal: 3),
                decoration: const BoxDecoration(color: AppColors.danger, shape: BoxShape.circle),
                child: Text('$unread', textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 9, color: Colors.white, fontWeight: FontWeight.w700)),
              ),
            ),
        ]),
      );
}
