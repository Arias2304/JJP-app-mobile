import 'package:cloud_firestore/cloud_firestore.dart';

import 'task_objective.dart' show TaskObjectiveStatus, TaskObjectiveStatusX;

/// Objective belonging to a project. It supersedes the legacy TaskObjective.
class ProjectObjective {
  const ProjectObjective({
    required this.id,
    required this.projectId,
    required this.title,
    required this.description,
    required this.order,
    required this.status,
    required this.createdBy,
    this.progressPercentage = 0,
    this.weight,
    this.createdAt,
    this.updatedAt,
  });

  final String id, projectId, title, description, createdBy;
  final int order;
  final TaskObjectiveStatus status;
  final num progressPercentage;
  final num? weight;
  final Timestamp? createdAt, updatedAt;

  factory ProjectObjective.fromFirestore(
          DocumentSnapshot<Map<String, dynamic>> doc) =>
      ProjectObjective(
        id: doc.id,
        projectId: doc.data()?['projectId'] as String? ?? '',
        title: doc.data()?['title'] as String? ?? '',
        description: doc.data()?['description'] as String? ?? '',
        order: doc.data()?['order'] as int? ?? 0,
        status: TaskObjectiveStatusX.fromValue(doc.data()?['status']),
        progressPercentage:
            (doc.data()?['progressPercentage'] as num? ?? 0).clamp(0, 100),
        weight: (doc.data()?['weight'] as num?)?.clamp(0, 100),
        createdBy: doc.data()?['createdBy'] as String? ?? '',
        createdAt: doc.data()?['createdAt'] as Timestamp?,
        updatedAt: doc.data()?['updatedAt'] as Timestamp?,
      );

  Map<String, dynamic> toFirestore() => {
        'projectId': projectId,
        'title': title,
        'description': description,
        'order': order,
        'status': status.value,
        'progressPercentage': progressPercentage,
        if (weight != null) 'weight': weight,
        'createdBy': createdBy,
      };
}

class ProjectObjectiveDraft {
  const ProjectObjectiveDraft(
      {required this.title, this.description = '', this.order = 1, this.weight});
  final String title, description;
  final int order;
  final num? weight;
  String? validateWeight() => weight != null && (weight! <= 0 || weight! > 100)
      ? 'Peso invalido.' : null;
  String? validate() =>
      title.trim().isEmpty ? 'El objetivo debe tener un título.' : null;
}
