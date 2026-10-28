import 'package:cloud_firestore/cloud_firestore.dart';

enum ProjectMemberRole { manager, supervisor, worker, client }

extension ProjectMemberRoleX on ProjectMemberRole {
  String get value => name;
  static ProjectMemberRole fromValue(Object? value) => switch (value) {
        'supervisor' => ProjectMemberRole.supervisor,
      'manager' => ProjectMemberRole.manager,
        'client' => ProjectMemberRole.client,
        _ => ProjectMemberRole.worker,
      };
}

class ProjectMember {
  const ProjectMember(
      {required this.id,
      required this.projectId,
      required this.userId,
      required this.role,
      required this.isActive,
      this.assignedAt,
      required this.assignedBy});
  final String id, projectId, userId, assignedBy;
  final ProjectMemberRole role;
  final bool isActive;
  final Timestamp? assignedAt;

  factory ProjectMember.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data()!;
    return ProjectMember(
        id: doc.id,
        projectId: data['projectId'] as String? ?? '',
        userId: data['userId'] as String? ?? '',
        role: ProjectMemberRoleX.fromValue(data['projectRole']),
        isActive: data['isActive'] as bool? ?? false,
        assignedAt: data['assignedAt'] as Timestamp?,
        assignedBy: data['assignedBy'] as String? ?? '');
  }

  Map<String, dynamic> toFirestore() => {
        'projectId': projectId,
        'userId': userId,
        'projectRole': role.value,
        'isActive': isActive,
        'assignedBy': assignedBy
      };
}
