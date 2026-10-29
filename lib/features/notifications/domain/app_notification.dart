import 'package:cloud_firestore/cloud_firestore.dart';

enum NotificationType {
  taskAssigned,
  taskProgressSubmitted,
  taskProgressApproved,
  taskProgressRejected,
  taskDueSoon,
  taskDueToday,
  taskOverdue,
  progressPendingSupervisor,
  progressPendingManager,
  progressPendingAdmin,
  operationalTaskAssigned,
  operationalTaskSubmitted,
  operationalTaskApproved,
  operationalTaskRejected,
  operationalTaskDueSoon,
  operationalTaskDueToday,
  operationalTaskOverdue,
  clientProgressPublished,
  clientMediaPublished,
  projectUpdated,
}

enum NotificationEntityType {
  task,
  taskProgressReport,
  operationalTask,
  project,
  clientProjectStatus,
  clientProjectMedia,
}

extension NotificationTypeX on NotificationType {
  String get value => name;
  static NotificationType fromValue(Object? value) =>
      NotificationType.values.firstWhere(
        (type) => type.value == value,
        orElse: () => NotificationType.projectUpdated,
      );
}

extension NotificationEntityTypeX on NotificationEntityType {
  String get value => name;
  static NotificationEntityType fromValue(Object? value) =>
      NotificationEntityType.values.firstWhere(
        (type) => type.value == value,
        orElse: () => NotificationEntityType.project,
      );
}

class AppNotification {
  const AppNotification({
    required this.id,
    required this.userId,
    required this.type,
    required this.title,
    required this.message,
    required this.entityType,
    required this.entityId,
    required this.isRead,
    this.projectId,
    this.createdAt,
    this.readAt,
    this.metadata = const {},
  });

  final String id;
  final String userId;
  final NotificationType type;
  final String title;
  final String message;
  final NotificationEntityType entityType;
  final String entityId;
  final String? projectId;
  final bool isRead;
  final Timestamp? createdAt;
  final Timestamp? readAt;
  final Map<String, dynamic> metadata;

  factory AppNotification.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data()!;
    return AppNotification(
      id: doc.id,
      userId: data['userId'] as String? ?? '',
      type: NotificationTypeX.fromValue(data['type']),
      title: data['title'] as String? ?? '',
      message: data['message'] as String? ?? '',
      entityType: NotificationEntityTypeX.fromValue(data['entityType']),
      entityId: data['entityId'] as String? ?? '',
      projectId: data['projectId'] as String?,
      isRead: data['isRead'] as bool? ?? false,
      createdAt: data['createdAt'] as Timestamp?,
      readAt: data['readAt'] as Timestamp?,
      metadata: Map<String, dynamic>.from(data['metadata'] as Map? ?? const {}),
    );
  }

  Map<String, dynamic> toCreateMap() => {
        'userId': userId,
        'type': type.value,
        'title': title,
        'message': message,
        'entityType': entityType.value,
        'entityId': entityId,
        'projectId': projectId,
        'isRead': false,
        'readAt': null,
        'createdAt': FieldValue.serverTimestamp(),
        'createdBySystem': true,
        if (metadata.isNotEmpty) 'metadata': metadata,
      };
}
