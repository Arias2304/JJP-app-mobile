import '../../users/domain/user_profile.dart';
import 'project.dart';
import 'project_task.dart';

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
  /// General project data (identity, client, manager, supervisor and dates) is
  /// administrative data.  Operational edits have their own capabilities.
  static bool canCreateProject(UserProfile actor) =>
      actor.role == UserRole.admin;

  static bool canEditProject(UserProfile actor, Project project) =>
      actor.role == UserRole.admin;

  static bool canManageProjectTeam(UserProfile actor, Project project) =>
      actor.role == UserRole.admin ||
      (actor.role == UserRole.supervisor && project.supervisorId == actor.uid);
  static bool canChangeSupervisor(UserProfile actor) =>
      actor.role == UserRole.admin;
  static bool canManageTasks(UserProfile actor, Project project) =>
      actor.role == UserRole.admin ||
      (actor.role == UserRole.supervisor && project.supervisorId == actor.uid) ||
      (actor.role == UserRole.manager && project.managerId == actor.uid);
  /// Objectives define the project scope: only Admin creates them. Gestor and
  /// Supervisor may still edit them through [canManageTasks].
  static bool canCreateObjective(UserProfile actor) =>
      actor.role == UserRole.admin;
  /// Igual que crear: solo Admin elimina objetivos (y solo si no tienen
  /// tareas; ver ProjectObjectiveRepository.deleteObjective).
  static bool canDeleteObjective(UserProfile actor) =>
      actor.role == UserRole.admin;
  static bool canCreateTask(UserProfile actor, Project project) =>
      canManageTasks(actor, project);
  static bool canAssignTask(UserProfile actor, Project project) =>
      canManageTasks(actor, project);
  static bool canConfigureWeights(UserProfile actor, Project project) =>
      actor.role == UserRole.admin ||
      (actor.role == UserRole.manager && project.managerId == actor.uid);
  static bool canViewFinancials(UserProfile actor, Project project) =>
      actor.role == UserRole.admin ||
      (actor.role == UserRole.manager && project.managerId == actor.uid);
  static bool canPublishClientContent(UserProfile actor) =>
      actor.role == UserRole.admin;
  static bool canViewTimeline(UserProfile actor, Project project) =>
      actor.role == UserRole.admin ||
      (actor.role == UserRole.manager && project.managerId == actor.uid);
  static bool canSubmitProgress(UserProfile actor, ProjectTask task) =>
      actor.role == UserRole.worker && task.assignedUserIds.contains(actor.uid);
  static bool canCompleteProject(Project project) =>
      project.progressPercentage == 100;
}
