import 'package:cloud_firestore/cloud_firestore.dart';

/// Deliberately contains only client-safe fields. Source evidence/audit data is
/// kept in a private companion document by the publishing Function.
class ClientProjectMedia {
  const ClientProjectMedia({
    required this.id,
    required this.projectId,
    required this.publishedStoragePath,
    required this.order,
    required this.isPublished,
    this.title,
    this.description,
    this.publishedAt,
    this.publishedBy,
    this.updatedAt,
  });

  final String id;
  final String projectId;
  final String publishedStoragePath;
  final String? title;
  final String? description;
  final int order;
  final bool isPublished;
  final String? publishedBy;
  final Timestamp? publishedAt;
  final Timestamp? updatedAt;

  factory ClientProjectMedia.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data()!;
    return ClientProjectMedia(
      id: doc.id,
      projectId: data['projectId'] as String? ?? '',
      publishedStoragePath: data['publishedStoragePath'] as String? ?? '',
      title: data['title'] as String?,
      description: data['description'] as String?,
      order: data['order'] as int? ?? 0,
      isPublished: data['isPublished'] as bool? ?? false,
      publishedBy: data['publishedBy'] as String?,
      publishedAt: data['publishedAt'] as Timestamp?,
      updatedAt: data['updatedAt'] as Timestamp?,
    );
  }
}

/// Mirrors the immutable constraints enforced again by publishClientMedia.
/// Keeping it pure makes the allowed source relationship regression-testable.
abstract final class ClientMediaPublicationValidation {
  static bool isApprovedReport(String status) => status == 'approved';

  static bool belongsToReport({
    required String projectId,
    required String taskId,
    required String reportId,
    required String path,
    required String fileName,
  }) =>
      path ==
      'projects/$projectId/tasks/$taskId/progress_reports/$reportId/$fileName';

  static bool isSafeFileName(String value) =>
      RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(value);
}
