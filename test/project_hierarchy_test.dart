import 'package:flutter_test/flutter_test.dart';
import 'package:jjp_ingenieria/features/projects/data/project_repository.dart';
import 'package:jjp_ingenieria/features/projects/domain/project_activity.dart';
import 'package:jjp_ingenieria/features/projects/domain/project_objective.dart';
import 'package:jjp_ingenieria/features/projects/domain/project_task.dart';

TaskDraft task({String? objectiveId, String? activityId}) => TaskDraft(
      title: 'Instalar punto de agua',
      description: 'Instalación hidráulica',
      assignedUserIds: const ['worker'],
      priority: TaskPriority.medium,
      dueDate: DateTime(2027),
      objectiveId: objectiveId,
      activityId: activityId,
    );

ProjectDraft project({
  ProjectObjectiveDraft? objective,
  ProjectActivityDraft? activity,
}) =>
    ProjectDraft(
      projectNumber: '804',
      name: 'Apartamento 804',
      complexName: 'Torre 2',
      address: 'Calle 1',
      city: 'Bogotá',
      startDate: DateTime(2026),
      estimatedEndDate: DateTime(2027),
      managerId: 'manager',
      supervisorId: 'supervisor',
      clientIds: const ['client'],
      workerIds: const ['worker'],
      budgetAmount: 0,
      initialTasks: [task()],
      initialObjective: objective,
      initialActivity: activity,
    );

void main() {
  group('HU 3.6.1 hierarchy validation', () {
    test('a task without activityId is invalid for the new hierarchy', () {
      expect(task(objectiveId: 'objective').validateHierarchy(), isNotNull);
    });

    test('a task without objectiveId is invalid for the new hierarchy', () {
      expect(task(activityId: 'activity').validateHierarchy(), isNotNull);
    });

    test('a task with objective and activity is valid structurally', () {
      expect(
          task(objectiveId: 'objective', activityId: 'activity')
              .validateHierarchy(),
          isNull);
    });

    test('a task accepts multiple workers and serializable scheduling', () {
      final draft = TaskDraft(
        title: 'Instalar tomas',
        description: 'Según plano aprobado',
        assignedUserIds: const ['worker-1', 'worker-2'],
        priority: TaskPriority.high,
        dueDate: DateTime(2027, 1, 13, 18),
        scheduledStart: DateTime(2027, 1, 12, 8),
        scheduledEnd: DateTime(2027, 1, 12, 11),
        objectiveId: 'objective',
        activityId: 'activity',
      );
      expect(draft.validateHierarchy(), isNull);
      expect(draft.validateSchedule(), isNull);
    });

    test('scheduled end before scheduled start is invalid', () {
      expect(
          TaskDraft(
            title: 'Tarea',
            description: 'Descripción',
            assignedUserIds: const ['worker'],
            priority: TaskPriority.medium,
            dueDate: DateTime(2027, 1, 13),
            scheduledStart: DateTime(2027, 1, 12, 11),
            scheduledEnd: DateTime(2027, 1, 12, 8),
          ).validateSchedule(),
          isNotNull);
    });

    test('due date before scheduled start is invalid', () {
      expect(
          TaskDraft(
            title: 'Tarea',
            description: 'Descripción',
            assignedUserIds: const ['worker'],
            priority: TaskPriority.medium,
            dueDate: DateTime(2027, 1, 11),
            scheduledStart: DateTime(2027, 1, 12, 8),
          ).validateSchedule(),
          isNotNull);
    });

    test('a project needs an initial objective', () {
      expect(
          project(activity: const ProjectActivityDraft(title: 'Enchapes'))
              .validate(),
          isNotNull);
    });

    test('a project needs an initial activity', () {
      expect(
          project(
                  objective:
                      const ProjectObjectiveDraft(title: 'Entregar cocina'))
              .validate(),
          isNotNull);
    });

    test('a project accepts the complete initial hierarchy', () {
      expect(
          project(
            objective: const ProjectObjectiveDraft(title: 'Entregar cocina'),
            activity:
                const ProjectActivityDraft(title: 'Instalación hidráulica'),
          ).validate(),
          isNull);
    });

    test('objective title is required', () {
      expect(const ProjectObjectiveDraft(title: '').validate(), isNotNull);
    });

    test('activity title is required', () {
      expect(const ProjectActivityDraft(title: '').validate(), isNotNull);
    });
  });
}
