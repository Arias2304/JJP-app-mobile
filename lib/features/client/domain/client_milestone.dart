import 'package:cloud_firestore/cloud_firestore.dart';

class ClientMilestone {
  const ClientMilestone({
    required this.id,
    required this.projectId,
    required this.sourceActivityId,
    required this.title,
    required this.isPublished,
    required this.order,
    this.description,
    this.completedAt,
    this.publishedBy,
    this.publishedAt,
  });

  final String id, projectId, sourceActivityId, title;
  final bool isPublished;
  final int order;
  final String? description, publishedBy;
  final Timestamp? completedAt, publishedAt;

  factory ClientMilestone.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const <String, dynamic>{};
    return ClientMilestone(
      id: doc.id,
      projectId: data['projectId'] as String? ?? '',
      sourceActivityId: data['sourceActivityId'] as String? ?? '',
      title: data['title'] as String? ?? '',
      description: data['description'] as String?,
      completedAt: data['completedAt'] as Timestamp?,
      order: (data['order'] as num? ?? 0).toInt(),
      isPublished: data['isPublished'] as bool? ?? false,
      publishedBy: data['publishedBy'] as String?,
      publishedAt: data['publishedAt'] as Timestamp?,
    );
  }
}
