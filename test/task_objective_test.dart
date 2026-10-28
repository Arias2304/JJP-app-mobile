import 'package:flutter_test/flutter_test.dart';
import 'package:jjp_ingenieria/features/projects/domain/project_task.dart';
import 'package:jjp_ingenieria/features/projects/domain/task_objective.dart';

TaskObjective saved(String id, num weight, TaskObjectiveStatus status) =>
    TaskObjective(
        id: id,
        projectId: 'project',
        taskId: 'task',
        title: id,
        description: '',
        weight: weight,
        progressPercentage: status == TaskObjectiveStatus.completed ? 100 : 0,
        status: status,
        order: 1,
        createdBy: 'admin');

TaskObjectiveDraft draft(num weight, {int order = 1}) => TaskObjectiveDraft(
    title: 'Objetivo', description: '', weight: weight, order: order);

void main() {
  group('objetivos de tarea', () {
    test('una tarea sin objetivos no es válida', () {
      final task = TaskDraft(
          title: 'Tarea',
          description: 'Descripción',
          assignedUserIds: ['worker'],
          priority: TaskPriority.medium,
          dueDate: DateTime(2026, 1, 1),
          objectives: []);
      expect(task.validateObjectives(), isNotNull);
    });

    test('el peso menor o mayor que 100 no permite finalizar configuración',
        () {
      expect(
          TaskObjectiveCalculation.hasValidConfiguration([draft(40)]), isFalse);
      expect(
          TaskObjectiveCalculation.hasValidConfiguration(
              [draft(60), draft(50, order: 2)]),
          isFalse);
    });

    test('el peso total exactamente 100 es válido', () {
      expect(
          TaskObjectiveCalculation.hasValidConfiguration([
            draft(40),
            draft(30, order: 2),
            draft(20, order: 3),
            draft(10, order: 4)
          ]),
          isTrue);
    });

    test('completar objetivos actualiza el progreso ponderado', () {
      final objectives = [
        saved('a', 40, TaskObjectiveStatus.completed),
        saved('b', 30, TaskObjectiveStatus.pending),
        saved('c', 20, TaskObjectiveStatus.pending),
        saved('d', 10, TaskObjectiveStatus.pending),
      ];
      expect(TaskObjectiveCalculation.progress(objectives), 40);
      objectives[1] = saved('b', 30, TaskObjectiveStatus.completed);
      expect(TaskObjectiveCalculation.progress(objectives), 70);
      objectives[0] = saved('a', 40, TaskObjectiveStatus.inProgress);
      expect(TaskObjectiveCalculation.progress(objectives), 30);
    });

    test('los objetivos no pueden aportar más de 100 al avance', () {
      expect(
          TaskObjectiveCalculation.progress([
            saved('a', 80, TaskObjectiveStatus.completed),
            saved('b', 80, TaskObjectiveStatus.completed),
          ]),
          100);
    });
  });
  group('progreso porcentual', () {
    test('calcula aporte y progreso ponderado con decimales', () {
      final objectives = [
        saved('a', 25, TaskObjectiveStatus.completed),
        TaskObjective(
            id: 'b',
            projectId: 'project',
            taskId: 'task',
            title: 'b',
            description: '',
            weight: 25,
            progressPercentage: 50,
            status: TaskObjectiveStatus.inProgress,
            order: 2,
            createdBy: 'admin'),
        TaskObjective(
            id: 'c',
            projectId: 'project',
            taskId: 'task',
            title: 'c',
            description: '',
            weight: 25,
            progressPercentage: 20,
            status: TaskObjectiveStatus.inProgress,
            order: 3,
            createdBy: 'admin'),
        saved('d', 25, TaskObjectiveStatus.pending),
      ];
      expect(TaskObjectiveCalculation.calculateObjectiveContribution(25, 50),
          12.5);
      expect(TaskObjectiveCalculation.calculateTaskProgress(objectives), 42.5);
    });
    test('deriva estado desde el porcentaje', () {
      expect(TaskObjectiveCalculation.deriveStatus(0),
          TaskObjectiveStatus.pending);
      expect(TaskObjectiveCalculation.deriveStatus(50),
          TaskObjectiveStatus.inProgress);
      expect(TaskObjectiveCalculation.deriveStatus(100),
          TaskObjectiveStatus.completed);
    });
  });
}
