import 'package:cloud_firestore/cloud_firestore.dart';

class ClientProjectStatus {
  const ClientProjectStatus({
    required this.projectId,
    required this.progressPercentage,
    required this.isPublished,
    this.progressMessage,
    this.publishedBy,
    this.publishedAt,
    this.updatedBy,
    this.updatedAt,
  });

  final String projectId;
  final num progressPercentage;
  final bool isPublished;
  final String? progressMessage, publishedBy, updatedBy;
  final Timestamp? publishedAt, updatedAt;

  static String? validateProgress(num value) =>
      (value is double && !value.isFinite) || value < 0 || value > 100
          ? 'El progreso debe estar entre 0 y 100.'
          : null;

  factory ClientProjectStatus.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const <String, dynamic>{};
    return ClientProjectStatus(
      projectId: data['projectId'] as String? ?? doc.id,
      progressPercentage:
          (data['progressPercentage'] as num? ?? 0).clamp(0, 100),
      progressMessage: data['progressMessage'] as String?,
      isPublished: data['isPublished'] as bool? ?? false,
      publishedBy: data['publishedBy'] as String?,
      publishedAt: data['publishedAt'] as Timestamp?,
      updatedBy: data['updatedBy'] as String?,
      updatedAt: data['updatedAt'] as Timestamp?,
    );
  }
}
