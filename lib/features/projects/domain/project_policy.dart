import '../../users/domain/user_profile.dart';
import 'project.dart';

abstract final class ProjectPolicy {
  static bool canView(UserProfile actor, Project project,
          {required bool isMember}) =>
      switch (actor.role) {
        UserRole.admin => true,
        UserRole.manager => project.managerId == actor.uid,
        UserRole.supervisor => project.supervisorId == actor.uid,
        UserRole.worker || UserRole.client => isMember,
        null => false,
      };
  static bool canEditProject(UserProfile actor, Project project) =>
      actor.role == UserRole.admin ||
      (actor.role == UserRole.supervisor && project.supervisorId == actor.uid);
  static bool canChangeSupervisor(UserProfile actor) =>
      actor.role == UserRole.admin;
  static bool canManageTasks(UserProfile actor, Project project) =>
      actor.role == UserRole.admin ||
      (actor.role == UserRole.supervisor && project.supervisorId == actor.uid) ||
      (actor.role == UserRole.manager && project.managerId == actor.uid);
  static bool canCompleteProject(Project project) =>
      project.progressPercentage == 100;
}
