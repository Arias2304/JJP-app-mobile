import 'package:cloud_firestore/cloud_firestore.dart';

import 'task_objective.dart' show TaskObjectiveStatus, TaskObjectiveStatusX;

class ProjectActivity {
  const ProjectActivity({
    required this.id,
    required this.projectId,
    required this.objectiveId,
    required this.title,
    required this.description,
    required this.order,
    required this.status,
    required this.createdBy,
    this.progressPercentage = 0,
    this.weight,
    this.templateId,
    this.isActive = true,
    this.createdAt,
    this.updatedAt,
  });
  final String id, projectId, objectiveId, title, description, createdBy;
  final int order;
  final TaskObjectiveStatus status;
  final num progressPercentage;
  final num? weight;
  final String? templateId;
  final bool isActive;
  final Timestamp? createdAt, updatedAt;

  factory ProjectActivity.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const <String, dynamic>{};
    return ProjectActivity(
      id: doc.id,
      projectId: data['projectId'] as String? ?? '',
      objectiveId: data['objectiveId'] as String? ?? '',
      title: data['title'] as String? ?? '',
      description: data['description'] as String? ?? '',
      order: data['order'] as int? ?? 0,
      status: TaskObjectiveStatusX.fromValue(data['status']),
      progressPercentage:
          (data['progressPercentage'] as num? ?? 0).clamp(0, 100),
      weight: (data['weight'] as num?)?.clamp(0, 100),
      templateId: data['templateId'] as String?,
      isActive: data['isActive'] as bool? ?? true,
      createdBy: data['createdBy'] as String? ?? '',
      createdAt: data['createdAt'] as Timestamp?,
      updatedAt: data['updatedAt'] as Timestamp?,
    );
  }
  Map<String, dynamic> toFirestore() => {
        'projectId': projectId,
        'objectiveId': objectiveId,
        'title': title,
        'description': description,
        'order': order,
        'status': status.value,
        'progressPercentage': progressPercentage,
        if (weight != null) 'weight': weight,
        'templateId': templateId,
        'isActive': isActive,
        'createdBy': createdBy,
      };
}

class ProjectActivityDraft {
  const ProjectActivityDraft(
      {required this.title,
      this.description = '',
      this.order = 1,
      this.templateId,
      this.weight});
  final String title, description;
  final int order;
  final String? templateId;
  final num? weight;
  String? validateWeight() => weight != null && (weight! <= 0 || weight! > 100)
      ? 'Peso invalido.' : null;
  String? validate() =>
      title.trim().isEmpty ? 'La actividad debe tener un título.' : null;
}
