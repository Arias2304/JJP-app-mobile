import 'package:cloud_firestore/cloud_firestore.dart';

/// Immutable audit entry.  This collection is deliberately small: reports and
/// comments remain their source of truth, while this retains percentage values
/// at the instant a review was made (which cannot be reconstructed later).
class TaskActivity {
  const TaskActivity({
    required this.id,
    required this.projectId,
    required this.taskId,
    required this.kind,
    required this.actorId,
    required this.actorName,
    required this.actorRole,
    required this.message,
    this.objectiveId,
    this.objectiveTitle,
    this.reportId,
    this.threadId,
    this.photos = const [],
    this.objectiveBefore,
    this.objectiveAfter,
    this.taskBefore,
    this.taskAfter,
    this.createdAt,
  });

  final String id,
      projectId,
      taskId,
      kind,
      actorId,
      actorName,
      actorRole,
      message;
  final String? objectiveId, objectiveTitle, reportId, threadId;
  final List<String> photos;
  final num? objectiveBefore, objectiveAfter, taskBefore, taskAfter;
  final Timestamp? createdAt;

  factory TaskActivity.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data()!;
    return TaskActivity(
      id: doc.id,
      projectId: data['projectId'] as String? ?? '',
      taskId: data['taskId'] as String? ?? '',
      kind: data['kind'] as String? ?? 'activity',
      actorId: data['actorId'] as String? ?? '',
      actorName: data['actorName'] as String? ?? 'Usuario',
      actorRole: data['actorRole'] as String? ?? '',
      message: data['message'] as String? ?? '',
      objectiveId: data['objectiveId'] as String?,
      objectiveTitle: data['objectiveTitle'] as String?,
      reportId: data['reportId'] as String?,
      threadId: data['threadId'] as String?,
      photos: List<String>.from(data['photos'] as List? ?? const []),
      objectiveBefore: data['objectiveBefore'] as num?,
      objectiveAfter: data['objectiveAfter'] as num?,
      taskBefore: data['taskBefore'] as num?,
      taskAfter: data['taskAfter'] as num?,
      createdAt: data['createdAt'] as Timestamp?,
    );
  }
}
