import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/errors/app_error_mapper.dart';

import '../../auth/presentation/auth_providers.dart';
import '../../users/data/user_repository.dart';
import '../../users/domain/user_profile.dart';
import '../data/project_repository.dart';
import '../data/project_financials_repository.dart';
import '../data/task_repository.dart';
import '../data/task_objective_repository.dart';
import '../data/project_objective_repository.dart';
import '../data/project_activity_repository.dart';
import '../data/activity_template_repository.dart';
import '../domain/activity_template.dart';
import '../domain/project_objective.dart';
import '../domain/project_activity.dart';
import '../domain/project.dart';
import '../domain/project_financials.dart';
import '../domain/project_member.dart';
import '../domain/project_task.dart';
import '../domain/task_objective.dart';

final currentUserProvider = Provider<UserProfile?>(
    (ref) => ref.watch(accessStateProvider).valueOrNull?.user);
final projectsProvider = StreamProvider.autoDispose<List<Project>>((ref) {
  final user = ref.watch(currentUserProvider);
  return user == null
      ? Stream.value(const [])
      : ref.watch(projectRepositoryProvider).watchForUser(user);
});
/// Obras eliminadas (borrado lógico). Vacío para cualquier rol que no sea Admin.
final deletedProjectsProvider = StreamProvider.autoDispose<List<Project>>((ref) {
  final user = ref.watch(currentUserProvider);
  return user == null
      ? Stream.value(const [])
      : ref.watch(projectRepositoryProvider).watchDeleted(user);
});
final projectProvider = StreamProvider.autoDispose.family<Project?, String>(
    (ref, id) => ref.watch(projectRepositoryProvider).watchById(id));
/// Never combine this provider with the general project provider: supervisors,
/// workers and clients must not issue a financial query at all.
final projectFinancialsProvider =
    StreamProvider.autoDispose.family<ProjectFinancials?, String>((ref, projectId) {
  final user = ref.watch(currentUserProvider);
  if (user == null) {
    return Stream.value(null);
  }
  if (user.role == UserRole.manager) {
    final project = ref.watch(projectProvider(projectId)).valueOrNull;
    if (project == null || !project.isManagedBy(user.uid)) {
      return Stream.value(null);
    }
  } else if (user.role != UserRole.admin) {
    return Stream.value(null);
  }
  return ref
      .watch(projectFinancialsRepositoryProvider)
      .watchFinancialsByProject(projectId);
});
/// Administrative data is isolated because Firestore cannot redact a field
/// from a project document that clients may otherwise read.
final projectInternalProgressProvider =
    StreamProvider.autoDispose.family<num?, String>((ref, projectId) {
  final user = ref.watch(currentUserProvider);
  if (user == null ||
      (user.role != UserRole.admin && user.role != UserRole.manager)) {
    return Stream.value(null);
  }
  return FirebaseFirestore.instance
      .collection('project_internal_metrics')
      .doc(projectId)
      .snapshots()
      .map((doc) => doc.data()?['internalProgressPercentage'] as num?);
});
final projectMembersProvider = StreamProvider.autoDispose
    .family<List<ProjectMember>, String>(
        (ref, id) => ref.watch(projectRepositoryProvider).watchMembers(id));
/// Oculta las tareas que el Admin no deja ver al rol del usuario. Las reglas
/// niegan abrirlas (get); las listas se filtran aquí porque Firestore no
/// puede consultar "no está oculta" sin perder las tareas antiguas.
List<ProjectTask> _visibleTasks(Ref ref, List<ProjectTask> tasks) {
  final role = ref.read(currentUserProvider)?.role?.value;
  return tasks.where((task) => task.visibleTo(role)).toList();
}

final projectTasksProvider = StreamProvider.autoDispose
    .family<List<ProjectTask>, String>((ref, id) {
  ref.watch(currentUserProvider);
  return ref
      .watch(taskRepositoryProvider)
      .watchForProject(id)
      .map((tasks) => _visibleTasks(ref, tasks));
});
final projectObjectivesProvider = StreamProvider.autoDispose
    .family<List<ProjectObjective>, String>((ref, projectId) => ref
        .watch(projectObjectiveRepositoryProvider)
        .watchByProject(projectId));
final projectObjectiveProvider = StreamProvider.autoDispose
    .family<ProjectObjective?, String>((ref, id) =>
        ref.watch(projectObjectiveRepositoryProvider).watchById(id));
final projectActivitiesProvider = StreamProvider.autoDispose
    .family<List<ProjectActivity>, ({String objectiveId, String projectId})>(
        (ref, ids) => ref
            .watch(projectActivityRepositoryProvider)
            .watchByObjective(ids.objectiveId, ids.projectId));
final projectActivityProvider = StreamProvider.autoDispose
    .family<ProjectActivity?, String>((ref, id) =>
        ref.watch(projectActivityRepositoryProvider).watchById(id));
final activityTemplatesProvider = StreamProvider.autoDispose<List<ActivityTemplate>>(
    (ref) => ref.watch(activityTemplateRepositoryProvider).watchAllTemplates());
final activeActivityTemplatesProvider =
    StreamProvider.autoDispose<List<ActivityTemplate>>((ref) => ref
        .watch(activityTemplateRepositoryProvider)
        .watchActiveTemplates());
final selectedActivityTemplateIdsProvider =
    StateProvider.autoDispose.family<Set<String>, String>((ref, _) => <String>{});
final activityTasksProvider = StreamProvider.autoDispose
    .family<List<ProjectTask>, ({String activityId, String projectId})>(
        (ref, ids) {
  ref.watch(currentUserProvider);
  return ref
      .watch(taskRepositoryProvider)
      .watchByActivity(ids.activityId, ids.projectId)
      .map((tasks) => _visibleTasks(ref, tasks));
});
final myActivityTasksProvider = StreamProvider.autoDispose
    .family<List<ProjectTask>, ({String activityId, String projectId})>(
        (ref, ids) {
  final user = ref.watch(currentUserProvider);
  return user == null
      ? Stream.value(const [])
      : ref
          .watch(taskRepositoryProvider)
          .watchAssignedToActivity(user.uid, ids.activityId, ids.projectId);
});
final taskProvider = StreamProvider.autoDispose.family<ProjectTask?, String>((ref, id) {
  final user = ref.watch(currentUserProvider);
  if (user?.role == UserRole.worker) {
    return ref.watch(taskRepositoryProvider).watchWorkerTask(user!.uid, id);
  }
  return ref.watch(taskRepositoryProvider).watchById(id);
});
final taskObjectivesProvider = StreamProvider.autoDispose
    .family<List<TaskObjective>, String>((ref, taskId) {
  final task = ref.watch(taskProvider(taskId)).valueOrNull;
  final user = ref.watch(currentUserProvider);
  if (task == null) return Stream.value(const []);
  // Hierarchical tasks use the objective name embedded in worker_task_views;
  // reading task_objectives would expose weights and internal progress.
  if (user?.role == UserRole.worker && task.activityId != null) {
    return Stream.value(const []);
  }
  return ref
      .watch(taskObjectiveRepositoryProvider)
      .watchByTask(taskId, task.projectId);
});
/// Active users of [role] visible to the current actor. Admin reads full
/// profiles; Gestor/Supervisor read the minimal `user_directory` projection
/// (Firestore Rules deny them `users`). Other roles get an empty list.
final activeUsersProvider = StreamProvider.autoDispose
    .family<List<UserProfile>, UserRole>((ref, role) {
  final actorRole = ref.watch(currentUserProvider.select((user) => user?.role));
  final repository = ref.watch(userRepositoryProvider);
  return switch (actorRole) {
    UserRole.admin => repository.watchActiveByRole(role),
    UserRole.manager ||
    UserRole.supervisor =>
      repository.watchDirectoryActiveByRole(role),
    _ => Stream.value(const <UserProfile>[]),
  };
});
final projectAssignableUsersProvider = StreamProvider.autoDispose.family<
    List<UserProfile>, ({String projectId, UserRole role})>((ref, value) => ref
        .watch(userRepositoryProvider)
        .watchAssignableForProject(value.projectId, value.role));
final myTasksProvider = StreamProvider.autoDispose<List<ProjectTask>>((ref) {
  final user = ref.watch(currentUserProvider);
  return user == null
      ? Stream.value(const [])
      : ref.watch(taskRepositoryProvider).watchAssignedTo(user.uid);
});
final myProjectTasksProvider = StreamProvider.autoDispose
    .family<List<ProjectTask>, String>((ref, projectId) {
  final user = ref.watch(currentUserProvider);
  return user == null
      ? Stream.value(const [])
      : ref
          .watch(taskRepositoryProvider)
          .watchAssignedToProject(user.uid, projectId);
});

class ProjectActionController extends StateNotifier<AsyncValue<void>> {
  ProjectActionController(this.ref) : super(const AsyncData<void>(null));
  final Ref ref;
  Future<String?> create(ProjectDraft draft) async {
    final actor = ref.read(currentUserProvider);
    if (actor == null) return null;
    state = const AsyncLoading<void>();
    try {
      final id = await ref.read(projectRepositoryProvider).create(draft, actor);
      state = const AsyncData<void>(null);
      return id;
    } catch (error, stack) {
      state = AsyncError<void>(AppErrorMapper.map(error, stack), stack);
      return null;
    }
  }

  Future<bool> update(Project project, Map<String, dynamic> changes) async {
    final actor = ref.read(currentUserProvider);
    if (actor == null) return false;
    state = const AsyncLoading<void>();
    try {
      await ref
          .read(projectRepositoryProvider)
          .updateProject(project, changes, actor);
      state = const AsyncData<void>(null);
      return true;
    } catch (error, stack) {
      state = AsyncError<void>(AppErrorMapper.map(error, stack), stack);
      return false;
    }
  }

  Future<bool> softDelete(Project project) => _setDeleted(project, true);
  Future<bool> restore(Project project) => _setDeleted(project, false);

  Future<bool> _setDeleted(Project project, bool deleted) async {
    final actor = ref.read(currentUserProvider);
    if (actor == null) return false;
    state = const AsyncLoading<void>();
    try {
      final repository = ref.read(projectRepositoryProvider);
      deleted
          ? await repository.softDelete(project, actor)
          : await repository.restore(project, actor);
      state = const AsyncData<void>(null);
      return true;
    } catch (error, stack) {
      state = AsyncError<void>(AppErrorMapper.map(error, stack), stack);
      return false;
    }
  }

  Future<bool> setMembers(Project project, List<String> managers,
      List<String> supervisors, List<String> clients, List<String> workers) async {
    final actor = ref.read(currentUserProvider);
    if (actor == null) return false;
    state = const AsyncLoading<void>();
    try {
      await ref.read(projectRepositoryProvider).setMembers(
          project: project,
          managerIds: managers,
          supervisorIds: supervisors,
          clientIds: clients,
          workerIds: workers,
          actor: actor);
      state = const AsyncData<void>(null);
      return true;
    } catch (error, stack) {
      state = AsyncError<void>(AppErrorMapper.map(error, stack), stack);
      return false;
    }
  }

  Future<bool> createTask(
      Project project, TaskDraft draft, List<String> workerIds) async {
    final actor = ref.read(currentUserProvider);
    if (actor == null) return false;
    state = const AsyncLoading<void>();
    try {
      await ref.read(taskRepositoryProvider).create(
          project: project,
          draft: draft,
          projectWorkerIds: workerIds,
          actor: actor);
      state = const AsyncData<void>(null);
      return true;
    } catch (error, stack) {
      state = AsyncError<void>(AppErrorMapper.map(error, stack), stack);
      return false;
    }
  }

  Future<bool> createObjective(
      Project project, ProjectObjectiveDraft draft) async {
    final actor = ref.read(currentUserProvider);
    if (actor == null) return false;
    state = const AsyncLoading<void>();
    try {
      await ref
          .read(projectObjectiveRepositoryProvider)
          .createObjective(project: project, draft: draft, actor: actor);
      state = const AsyncData<void>(null);
      return true;
    } catch (error, stack) {
      state = AsyncError<void>(AppErrorMapper.map(error, stack), stack);
      return false;
    }
  }

  Future<bool> deleteObjective(
      Project project, ProjectObjective objective) async {
    final actor = ref.read(currentUserProvider);
    if (actor == null) return false;
    state = const AsyncLoading<void>();
    try {
      await ref.read(projectObjectiveRepositoryProvider).deleteObjective(
          project: project, objective: objective, actor: actor);
      state = const AsyncData<void>(null);
      return true;
    } catch (error, stack) {
      state = AsyncError<void>(AppErrorMapper.map(error, stack), stack);
      return false;
    }
  }

  Future<bool> createActivity(Project project, ProjectObjective objective,
      ProjectActivityDraft draft) async {
    final actor = ref.read(currentUserProvider);
    if (actor == null) return false;
    state = const AsyncLoading<void>();
    try {
      await ref.read(projectActivityRepositoryProvider).createActivity(
          project: project, objective: objective, draft: draft, actor: actor);
      state = const AsyncData<void>(null);
      return true;
    } catch (error, stack) {
      state = AsyncError<void>(AppErrorMapper.map(error, stack), stack);
      return false;
    }
  }

  Future<bool> createCustomActivity(Project project, ProjectObjective objective,
      ProjectActivityDraft draft) async {
    final actor = ref.read(currentUserProvider);
    if (actor == null) return false;
    state = const AsyncLoading<void>();
    try {
      await ref.read(projectActivityRepositoryProvider).createCustomActivity(
          project: project, objective: objective, draft: draft, actor: actor);
      state = const AsyncData<void>(null);
      return true;
    } catch (error, stack) {
      state = AsyncError<void>(AppErrorMapper.map(error, stack), stack);
      return false;
    }
  }

  Future<bool> addTemplatesToObjective(
      Project project, ProjectObjective objective, Iterable<String> templateIds) async {
    final actor = ref.read(currentUserProvider);
    if (actor == null) return false;
    state = const AsyncLoading<void>();
    try {
      await ref.read(projectActivityRepositoryProvider).addTemplatesToObjective(
          project: project,
          objective: objective,
          templateIds: templateIds,
          actor: actor);
      state = const AsyncData<void>(null);
      return true;
    } catch (error, stack) {
      state = AsyncError<void>(AppErrorMapper.map(error, stack), stack);
      return false;
    }
  }

  Future<bool> changeTaskStatus(
      Project project, ProjectTask task, TaskStatus status) async {
    final actor = ref.read(currentUserProvider);
    if (actor == null) return false;
    state = const AsyncLoading<void>();
    try {
      await ref.read(taskRepositoryProvider).updateStatus(
          project: project, task: task, status: status, actor: actor);
      state = const AsyncData<void>(null);
      return true;
    } catch (error, stack) {
      state = AsyncError<void>(AppErrorMapper.map(error, stack), stack);
      return false;
    }
  }

  Future<bool> updateTask(Project project, ProjectTask task, TaskDraft draft,
      List<String> workerIds) async {
    final actor = ref.read(currentUserProvider);
    if (actor == null) return false;
    state = const AsyncLoading<void>();
    try {
      await ref.read(taskRepositoryProvider).updateTask(
          project: project,
          task: task,
          draft: draft,
          projectWorkerIds: workerIds,
          actor: actor);
      state = const AsyncData<void>(null);
      return true;
    } catch (error, stack) {
      state = AsyncError<void>(AppErrorMapper.map(error, stack), stack);
      return false;
    }
  }
}

class ProjectFinancialsActionController extends StateNotifier<AsyncValue<void>> {
  ProjectFinancialsActionController(this.ref) : super(const AsyncData<void>(null));
  final Ref ref;

  Future<bool> save(
    Project project, {
    required num? internalBudgetAmount,
    required num? clientBudgetAmount,
  }) async {
    final actor = ref.read(currentUserProvider);
    if (actor == null) return false;
    state = const AsyncLoading<void>();
    try {
      await ref.read(projectFinancialsRepositoryProvider).saveFinancials(
            project: project,
            internalBudgetAmount: internalBudgetAmount,
            clientBudgetAmount: clientBudgetAmount,
            currency: 'COP',
            actor: actor,
          );
      state = const AsyncData<void>(null);
      return true;
    } catch (error, stack) {
      state = AsyncError<void>(AppErrorMapper.map(error, stack), stack);
      return false;
    }
  }
}

final projectFinancialsActionProvider = StateNotifierProvider.autoDispose<
    ProjectFinancialsActionController, AsyncValue<void>>(
  (ref) => ProjectFinancialsActionController(ref),
);

final projectActionProvider = StateNotifierProvider.autoDispose<
    ProjectActionController,
    AsyncValue<void>>((ref) => ProjectActionController(ref));

class ActivityTemplateActionController extends StateNotifier<AsyncValue<void>> {
  ActivityTemplateActionController(this.ref) : super(const AsyncData<void>(null));
  final Ref ref;

  Future<bool> _run(Future<void> Function(UserProfile actor) action) async {
    final actor = ref.read(currentUserProvider);
    if (actor == null || actor.role != UserRole.admin) return false;
    state = const AsyncLoading<void>();
    try {
      await action(actor);
      state = const AsyncData<void>(null);
      return true;
    } catch (error, stack) {
      state = AsyncError<void>(AppErrorMapper.map(error, stack), stack);
      return false;
    }
  }

  Future<bool> create(ActivityTemplateDraft draft) => _run(
      (actor) => ref.read(activityTemplateRepositoryProvider).createTemplate(draft, actor));

  Future<bool> update(ActivityTemplate template, ActivityTemplateDraft draft) => _run(
      (actor) => ref.read(activityTemplateRepositoryProvider).updateTemplate(template, draft, actor));

  Future<bool> setActive(ActivityTemplate template, bool isActive) => _run(
      (actor) => ref.read(activityTemplateRepositoryProvider).setTemplateActive(template, isActive, actor));
}

final activityTemplateActionProvider = StateNotifierProvider.autoDispose<
    ActivityTemplateActionController, AsyncValue<void>>(
    (ref) => ActivityTemplateActionController(ref));

class TaskObjectiveActionController extends StateNotifier<AsyncValue<void>> {
  TaskObjectiveActionController(this.ref) : super(const AsyncData<void>(null));
  final Ref ref;

  Future<bool> _run(Future<void> Function(UserProfile actor) action) async {
    final actor = ref.read(currentUserProvider);
    if (actor == null) return false;
    state = const AsyncLoading<void>();
    try {
      await action(actor);
      state = const AsyncData<void>(null);
      return true;
    } catch (error, stack) {
      state = AsyncError<void>(AppErrorMapper.map(error, stack), stack);
      return false;
    }
  }

  Future<bool> create(
          Project project, ProjectTask task, TaskObjectiveDraft draft) =>
      _run((actor) => ref.read(taskObjectiveRepositoryProvider).createObjective(
          project: project, task: task, draft: draft, actor: actor));

  Future<bool> update(Project project, ProjectTask task,
          TaskObjective objective, TaskObjectiveDraft draft) =>
      _run((actor) => ref.read(taskObjectiveRepositoryProvider).updateObjective(
          project: project,
          task: task,
          objective: objective,
          draft: draft,
          actor: actor));

  Future<bool> setStatus(Project project, ProjectTask task,
          TaskObjective objective, TaskObjectiveStatus status) =>
      _run((actor) => ref
          .read(taskObjectiveRepositoryProvider)
          .updateObjectiveStatus(
              project: project,
              task: task,
              objective: objective,
              status: status,
              actor: actor));

  Future<bool> delete(
          Project project, ProjectTask task, TaskObjective objective) =>
      _run((actor) => ref.read(taskObjectiveRepositoryProvider).deleteObjective(
          project: project, task: task, objective: objective, actor: actor));
}

final taskObjectiveActionProvider = StateNotifierProvider.autoDispose<
    TaskObjectiveActionController,
    AsyncValue<void>>((ref) => TaskObjectiveActionController(ref));
