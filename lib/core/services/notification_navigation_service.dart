import '../../features/notifications/domain/app_notification.dart';

/// Maps the persistent notification model to existing protected routes.
/// Route guards and repositories still enforce real authorization.
abstract final class NotificationNavigationService {
  static String? routeFor(AppNotification item) {
    final projectId = item.projectId;
    switch (item.entityType) {
      case NotificationEntityType.task:
        return projectId == null
            ? null
            : '/projects/$projectId/tasks/${item.entityId}';
      case NotificationEntityType.taskProgressReport:
        final taskId = item.metadata['taskId'] as String?;
        return projectId == null || taskId == null
            ? null
            : '/projects/$projectId/tasks/$taskId/progress-reports/${item.entityId}';
      case NotificationEntityType.operationalTask:
        return '/operational-tasks/${item.entityId}';
      case NotificationEntityType.project:
        return projectId == null ? null : '/projects/$projectId';
      case NotificationEntityType.clientProjectStatus:
      case NotificationEntityType.clientProjectMedia:
        return projectId == null ? null : '/client/projects/$projectId';
    }
  }
}
