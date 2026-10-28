import 'package:cloud_firestore/cloud_firestore.dart';

enum ProjectTimelineEventType {
  projectCreated, projectUpdated, objectiveCreated, objectiveUpdated,
  activityCreated, activityUpdated, activityCompleted, taskCreated,
  taskAssigned, taskUpdated, taskCompleted, progressSubmitted,
  progressApprovedSupervisor, progressApprovedManager, progressApprovedAdmin,
  progressRejected, internalProgressUpdated, operationalTaskCreated,
  operationalTaskSubmitted, operationalTaskApproved, operationalTaskRejected,
  clientProgressPublished, clientMilestonePublished, clientMediaPublished,
  financialsUpdated, memberAssigned, memberRemoved;

  String get value => name;
  static ProjectTimelineEventType fromValue(Object? value) =>
      ProjectTimelineEventType.values.firstWhere((item) => item.value == value,
          orElse: () => ProjectTimelineEventType.projectUpdated);
}

enum TimelineEntityType {
  project, objective, activity, task, progressReport, operationalTask,
  clientStatus, clientMilestone, clientMedia, financials, member;

  String get value => name;
  static TimelineEntityType fromValue(Object? value) =>
      TimelineEntityType.values.firstWhere((item) => item.value == value,
          orElse: () => TimelineEntityType.project);
}

enum TimelineVisibility { adminManager, adminOnly }

extension TimelineVisibilityX on TimelineVisibility {
  String get value => this == TimelineVisibility.adminManager
      ? 'admin_manager' : 'admin_only';
  static TimelineVisibility fromValue(Object? value) => value == 'admin_only'
      ? TimelineVisibility.adminOnly : TimelineVisibility.adminManager;
}

/// Immutable audit projection. The related aggregate remains the source of truth.
class ProjectTimelineEvent {
  const ProjectTimelineEvent({
    required this.id, required this.projectId, required this.type,
    required this.actorId, required this.actorRole, required this.actorDisplayName,
    required this.title, required this.description, required this.entityType,
    required this.entityId, required this.createdAt, required this.metadata,
    required this.visibility, required this.systemGenerated,
  });

  final String id, projectId, title, description, entityId;
  final ProjectTimelineEventType type;
  final String? actorId, actorRole;
  final String actorDisplayName;
  final TimelineEntityType entityType;
  final Timestamp? createdAt;
  final Map<String, dynamic> metadata;
  final TimelineVisibility visibility;
  final bool systemGenerated;

  factory ProjectTimelineEvent.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> document) {
    final data = document.data()!;
    return ProjectTimelineEvent(
      id: document.id, projectId: data['projectId'] as String? ?? '',
      type: ProjectTimelineEventType.fromValue(data['type']),
      actorId: data['actorId'] as String?, actorRole: data['actorRole'] as String?,
      actorDisplayName: data['actorDisplayName'] as String? ?? 'Sistema',
      title: data['title'] as String? ?? '', description: data['description'] as String? ?? '',
      entityType: TimelineEntityType.fromValue(data['entityType']),
      entityId: data['entityId'] as String? ?? '', createdAt: data['createdAt'] as Timestamp?,
      metadata: Map<String, dynamic>.from(data['metadata'] as Map? ?? const {}),
      visibility: TimelineVisibilityX.fromValue(data['visibility']),
      systemGenerated: data['systemGenerated'] == true,
    );
  }
}
