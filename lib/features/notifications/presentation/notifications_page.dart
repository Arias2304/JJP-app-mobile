import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/services/notification_navigation_service.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_empty_state.dart';
import '../../../shared/widgets/app_error_state.dart';
import '../../../shared/widgets/bottom_navigation.dart';
import '../domain/app_notification.dart';
import 'notification_providers.dart';

class NotificationsPage extends ConsumerWidget {
  const NotificationsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifications = ref.watch(notificationsProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notificaciones'),
        actions: [
          TextButton(
            onPressed:
                notifications.valueOrNull?.any((item) => !item.isRead) == true
                    ? () => ref
                        .read(notificationActionsControllerProvider.notifier)
                        .markAllAsRead()
                    : null,
            child: const Text('Marcar todas'),
          ),
        ],
      ),
      body: notifications.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => AppErrorState(
          error: error,
          title: 'No fue posible cargar las notificaciones.',
          onRetry: () => ref.invalidate(notificationsProvider),
        ),
        data: (items) => items.isEmpty
            ? const AppEmptyState(message: 'No tienes notificaciones.')
            : ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (_, index) =>
                    _NotificationTile(item: items[index]),
              ),
      ),
      bottomNavigationBar: const JjpBottomNavigation(),
    );
  }
}

class _NotificationTile extends ConsumerWidget {
  const _NotificationTile({required this.item});
  final AppNotification item;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Semantics(
        label: item.isRead ? 'Notificación leída' : 'Notificación sin leer',
        child: AppCard(
          color: item.isRead ? Colors.white : const Color(0xffF1F6FF),
          child: InkWell(
            onTap: () async {
              if (!item.isRead) {
                try {
                  await ref
                      .read(notificationActionsControllerProvider.notifier)
                      .markAsRead(item.id);
                } catch (_) {
                  // Navigation remains available when a transient update fails.
                }
              }
              final route = NotificationNavigationService.routeFor(item);
              if (route == null) {
                if (context.mounted) _unavailable(context);
                return;
              }
              if (context.mounted) context.push(route);
            },
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(_iconFor(item.type), color: AppColors.accent),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Expanded(
                          child: Text(item.title,
                              style: TextStyle(
                                  fontWeight: item.isRead
                                      ? FontWeight.w600
                                      : FontWeight.w800)),
                        ),
                        if (!item.isRead)
                          const Padding(
                            padding: EdgeInsets.only(left: 8),
                            child: Icon(Icons.circle,
                                size: 9, color: AppColors.accent),
                          ),
                      ]),
                      const SizedBox(height: 4),
                      Text(item.message),
                      const SizedBox(height: 7),
                      Text(_relativeDate(item.createdAt?.toDate()),
                          style: const TextStyle(
                              fontSize: 12, color: AppColors.muted)),
                    ]),
              ),
            ]),
          ),
        ),
      );
}

IconData _iconFor(NotificationType type) => switch (type) {
      NotificationType.taskAssigned => Icons.assignment_outlined,
      NotificationType.operationalTaskAssigned ||
      NotificationType.operationalTaskSubmitted ||
      NotificationType.operationalTaskApproved =>
        Icons.fact_check_outlined,
      NotificationType.taskProgressRejected ||
      NotificationType.operationalTaskRejected =>
        Icons.cancel_outlined,
      NotificationType.taskProgressApproved => Icons.check_circle_outline,
      NotificationType.clientProgressPublished => Icons.home_work_outlined,
      NotificationType.clientMediaPublished => Icons.photo_library_outlined,
      _ => Icons.notifications_outlined,
    };

String _relativeDate(DateTime? value) {
  if (value == null) return 'Ahora';
  final difference = DateTime.now().difference(value);
  if (difference.inMinutes < 1) return 'Ahora';
  if (difference.inMinutes < 60) return 'Hace ${difference.inMinutes} min';
  if (difference.inHours < 24) return 'Hace ${difference.inHours} h';
  if (difference.inDays == 1) return 'Ayer';
  return '${value.day}/${value.month}';
}

void _unavailable(BuildContext context) =>
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Esta información ya no está disponible.')));
