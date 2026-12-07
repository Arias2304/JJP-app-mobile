import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_error_mapper.dart';
import '../../projects/presentation/project_providers.dart';
import '../data/notification_repository.dart';
import '../domain/app_notification.dart';

final notificationsProvider = StreamProvider.autoDispose<List<AppNotification>>(
  (ref) {
    final user = ref.watch(currentUserProvider);
    if (user == null) return Stream.value(const []);
    return ref.watch(notificationRepositoryProvider).watchForUser(user.uid);
  },
);

final unreadNotificationsCountProvider = StreamProvider.autoDispose<int>((ref) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return Stream.value(0);
  return ref.watch(notificationRepositoryProvider).watchUnreadCount(user.uid);
});

class NotificationActionsController extends StateNotifier<AsyncValue<void>> {
  NotificationActionsController(this.ref) : super(const AsyncData(null));
  final Ref ref;

  Future<void> markAsRead(String id) =>
      _run(() => ref.read(notificationRepositoryProvider).markAsRead(id));
  Future<void> markAllAsRead() {
    final user = ref.read(currentUserProvider);
    if (user == null) return Future.value();
    return _run(
        () => ref.read(notificationRepositoryProvider).markAllAsRead(user.uid));
  }

  Future<void> _run(Future<void> Function() action) async {
    state = const AsyncLoading();
    try {
      await action();
      state = const AsyncData(null);
    } catch (error, stackTrace) {
      state = AsyncError(AppErrorMapper.map(error, stackTrace), stackTrace);
      rethrow;
    }
  }
}

final notificationActionsControllerProvider = StateNotifierProvider.autoDispose<
    NotificationActionsController, AsyncValue<void>>(
  (ref) => NotificationActionsController(ref),
);
