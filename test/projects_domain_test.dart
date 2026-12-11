import 'package:flutter_test/flutter_test.dart';
import 'package:jjp_ingenieria/features/projects/data/project_repository.dart';
import 'package:jjp_ingenieria/features/projects/domain/project.dart';
import 'package:jjp_ingenieria/features/projects/domain/project_activity.dart';
import 'package:jjp_ingenieria/features/projects/domain/project_objective.dart';
import 'package:jjp_ingenieria/features/projects/domain/project_policy.dart';
import 'package:jjp_ingenieria/features/projects/domain/project_progress.dart';
import 'package:jjp_ingenieria/features/projects/domain/project_task.dart';
import 'package:jjp_ingenieria/features/projects/domain/task_objective.dart';
import 'package:jjp_ingenieria/features/users/domain/user_profile.dart';

Project project(
        {String manager = 'manager',
        String supervisor = 'supervisor',
        int progress = 0}) =>
    Project(
        id: 'p1',
        projectNumber: '001',
        name: 'Obra',
        complexName: 'Conjunto',
        address: 'Calle 1',
        city: 'Bogotá',
        startDate: DateTime(2026),
        estimatedEndDate: DateTime(2027),
        managerId: manager,
        supervisorId: supervisor,
        clientIds: const ['client'],
        status: ProjectStatus.started,
        budgetAmount: 0,
        totalTasks: 2,
        completedTasks: 0,
        progressPercentage: progress,
        createdBy: 'admin');
UserProfile user(String id, UserRole role) => UserProfile(
    uid: id, fullName: id, email: '$id@test.com', role: role, isActive: true);

void main() {
  group('visibilidad y permisos por rol', () {
    test('solo admin crea objetivos; gestor y supervisor solo los editan', () {
      expect(ProjectPolicy.canCreateObjective(user('admin', UserRole.admin)),
          isTrue);
      for (final role in [
        UserRole.manager,
        UserRole.supervisor,
        UserRole.worker,
        UserRole.client,
      ]) {
        expect(ProjectPolicy.canCreateObjective(user(role.value, role)),
            isFalse,
            reason: role.value);
      }
      expect(
          ProjectPolicy.canManageTasks(
              user('manager', UserRole.manager), project()),
          isTrue);
      expect(
          ProjectPolicy.canManageTasks(
              user('supervisor', UserRole.supervisor), project()),
          isTrue);
    });
    test('admin puede ver y editar toda obra', () {
      expect(
          ProjectPolicy.canView(user('admin', UserRole.admin), project(),
              isMember: false),
          isTrue);
      expect(
          ProjectPolicy.canEditProject(
              user('admin', UserRole.admin), project()),
          isTrue);
    });
    test('supervisor no puede editar datos generales, pero gestiona su equipo', () {
      expect(
          ProjectPolicy.canEditProject(
              user('supervisor', UserRole.supervisor), project()),
          isFalse);
      expect(
          ProjectPolicy.canEditProject(
              user('other', UserRole.supervisor), project()),
          isFalse);
      expect(
          ProjectPolicy.canManageProjectTeam(
              user('supervisor', UserRole.supervisor), project()),
          isTrue);
    });
    test('gestor solo administra la estructura de su propia obra', () {
      expect(
          ProjectPolicy.canManageTasks(
              user('manager', UserRole.manager), project()),
          isTrue);
      expect(
          ProjectPolicy.canManageTasks(
              user('other', UserRole.manager), project()),
          isFalse);
      expect(
          ProjectPolicy.canConfigureWeights(
              user('manager', UserRole.manager), project()),
          isTrue);
      expect(
          ProjectPolicy.canConfigureWeights(
              user('supervisor', UserRole.supervisor), project()),
          isFalse);
    });
    test('worker y client solo ven obras de las que son miembros', () {
      expect(
          ProjectPolicy.canView(user('worker', UserRole.worker), project(),
              isMember: true),
          isTrue);
      expect(
          ProjectPolicy.canView(user('worker', UserRole.worker), project(),
              isMember: false),
          isFalse);
      expect(
          ProjectPolicy.canView(user('client', UserRole.client), project(),
              isMember: true),
          isTrue);
    });
  });

  group('validación de creación', () {
    ProjectDraft draft(
            {String manager = 'manager',
            String supervisor = 'supervisor',
            List<String> clients = const ['client'],
            List<String> workers = const ['worker'],
            List<TaskDraft>? tasks,
            DateTime? end}) =>
        ProjectDraft(
            projectNumber: '001',
            name: 'Obra',
            complexName: 'Conjunto',
            address: 'Calle 1',
            city: 'Bogotá',
            startDate: DateTime(2026, 1, 2),
            estimatedEndDate: end ?? DateTime(2026, 2),
            managerId: manager,
            supervisorId: supervisor,
            clientIds: clients,
            workerIds: workers,
            budgetAmount: 0,
            initialObjective:
                const ProjectObjectiveDraft(title: 'Entregar cocina'),
            initialActivity:
                const ProjectActivityDraft(title: 'Instalación hidráulica'),
            initialTasks: tasks ??
                [
                  TaskDraft(
                      title: 'Tarea',
                      description: 'Descripción',
                      assignedUserIds: const ['worker'],
                      priority: TaskPriority.medium,
                      dueDate: DateTime(2026, 1, 3),
                      objectives: const [
                        TaskObjectiveDraft(
                            title: 'Objetivo',
                            description: '',
                            weight: 100,
                            order: 1)
                      ])
                ]);
    test('obra sin tarea falla',
        () => expect(draft(tasks: const []).validate(), isNotNull));
    test('obra con cotización no exige estructura inicial', () {
      ProjectDraft fromQuote({ProjectObjectiveDraft? objective}) => ProjectDraft(
          projectNumber: '002',
          name: 'Obra',
          complexName: 'Conjunto',
          address: 'Calle 1',
          city: 'Bogotá',
          startDate: DateTime(2026, 1, 2),
          estimatedEndDate: DateTime(2026, 2),
          managerId: 'manager',
          initialTasks: const [],
          initialObjective: objective,
          structureFromQuote: true);
      expect(fromQuote().validate(), isNull);
      // No mezcla: con cotización no se crea además una estructura manual.
      expect(
          fromQuote(objective: const ProjectObjectiveDraft(title: 'Cocina'))
              .validate(),
          isNotNull);
    });
    test('solo Admin elimina objetivos', () {
      expect(ProjectPolicy.canDeleteObjective(user('a', UserRole.admin)), isTrue);
      for (final role in [UserRole.manager, UserRole.supervisor, UserRole.worker]) {
        expect(ProjectPolicy.canDeleteObjective(user('u', role)), isFalse);
      }
    });
    test('obra con tarea válida funciona',
        () => expect(draft().validate(), isNull));
    test('sin gestor falla', () {
      expect(draft(manager: '').validate(), isNotNull);
    });
    test('supervisor, clientes y trabajadores se asignan después', () {
      expect(
          draft(
              supervisor: '',
              clients: const [],
              workers: const [],
              tasks: [
                TaskDraft(
                    title: 'Tarea',
                    description: 'Descripción',
                    assignedUserIds: const [],
                    priority: TaskPriority.medium,
                    dueDate: DateTime(2026, 1, 3))
              ]).validate(),
          isNull);
    });
    test('tarea inicial sin título o descripción falla', () {
      expect(
          draft(tasks: [
            TaskDraft(
                title: ' ',
                description: 'D',
                assignedUserIds: const [],
                priority: TaskPriority.low,
                dueDate: DateTime(2026, 1, 3))
          ]).validate(),
          isNotNull);
    });
    test('no permite trabajador ajeno a la obra ni fecha final anterior', () {
      expect(
          draft(tasks: [
            TaskDraft(
                title: 'T',
                description: 'D',
                assignedUserIds: const ['other'],
                priority: TaskPriority.low,
                dueDate: DateTime(2026),
                objectives: const [
                  TaskObjectiveDraft(
                      title: 'Objetivo', description: '', weight: 100, order: 1)
                ])
          ]).validate(),
          isNotNull);
      expect(draft(end: DateTime(2025)).validate(), isNotNull);
    });
  });

  group('avance', () {
    test('completar actualiza porcentaje',
        () => expect(ProjectProgress.percentage(completed: 3, total: 5), 60));
    test('agregar tarea reduce porcentaje cuando corresponde',
        () => expect(ProjectProgress.percentage(completed: 2, total: 5), 40));
    test('cancelar tarea no cuenta en el total', () {
      final result = ProjectProgress.afterStatusChange(
          total: 5,
          completed: 2,
          from: TaskStatus.pending,
          to: TaskStatus.cancelled);
      expect((result.total, result.completed, result.percentage), (4, 2, 50));
    });
    test('reabrir tarea reduce completadas', () {
      final result = ProjectProgress.afterStatusChange(
          total: 5,
          completed: 3,
          from: TaskStatus.completed,
          to: TaskStatus.inProgress);
      expect((result.total, result.completed, result.percentage), (5, 2, 40));
    });
    test('solo una obra al 100% se puede finalizar', () {
      expect(ProjectPolicy.canCompleteProject(project(progress: 99)), isFalse);
      expect(ProjectPolicy.canCompleteProject(project(progress: 100)), isTrue);
    });
  });
}
