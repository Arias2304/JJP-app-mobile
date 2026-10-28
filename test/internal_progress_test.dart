import 'package:flutter_test/flutter_test.dart';
import 'package:jjp_ingenieria/features/projects/domain/internal_progress.dart';
import 'package:jjp_ingenieria/features/projects/domain/project_activity.dart';
import 'package:jjp_ingenieria/features/projects/domain/project_objective.dart';
import 'package:jjp_ingenieria/features/projects/domain/project_task.dart';
import 'package:jjp_ingenieria/features/projects/domain/task_objective.dart';

ProjectTask task(String id, num weight, num progress) => ProjectTask(
    id: id, projectId: 'p', objectiveId: 'o', activityId: 'a', title: id,
    description: '', assignedUserIds: const [], priority: TaskPriority.medium,
    status: TaskStatus.pending, dueDate: DateTime(2026), createdBy: 'admin',
    weight: weight, progressPercentage: progress);

ProjectActivity activity(String id, num weight, num progress) => ProjectActivity(
    id: id, projectId: 'p', objectiveId: 'o', title: id, description: '', order: 1,
    status: TaskObjectiveStatus.pending, createdBy: 'admin', weight: weight,
    progressPercentage: progress);

ProjectObjective objective(String id, num weight, num progress) => ProjectObjective(
    id: id, projectId: 'p', title: id, description: '', order: 1,
    status: TaskObjectiveStatus.pending, createdBy: 'admin', weight: weight,
    progressPercentage: progress);

void main() {
  group('HU 3.6.7 internal progress', () {
    test('calculates weighted activity progress', () {
      expect(InternalProgressCalculation.activityProgress([
        task('a', 40, 100), task('b', 60, 50),
      ]), 70);
    });

    test('calculates weighted objective and project progress', () {
      expect(InternalProgressCalculation.objectiveProgress([
        activity('a', 20, 100), activity('b', 80, 50),
      ]), 60);
      expect(InternalProgressCalculation.projectProgress([
        objective('a', 30, 50), objective('b', 40, 75), objective('c', 30, 20),
      ]), 51);
    });

    test('keeps decimal precision and never normalizes incomplete weights', () {
      expect(InternalProgressCalculation.activityProgress([
        task('a', 12.5, 50), task('b', 87.5, 80),
      ]), 76.25);
      final under = InternalProgressCalculation.validateWeights([30, 30]);
      expect(under.isComplete, isFalse);
      expect(under.remaining, 40);
      final over = InternalProgressCalculation.validateWeights([60, 50]);
      expect(over.isOver, isTrue);
      expect(over.excess, 10);
    });

    test('requires weights to be in (0, 100] and flags legacy null weights', () {
      expect(InternalProgressCalculation.isValidWeight(0), isFalse);
      expect(InternalProgressCalculation.isValidWeight(-1), isFalse);
      expect(InternalProgressCalculation.isValidWeight(100.1), isFalse);
      final legacy = InternalProgressCalculation.validateWeights([50, null]);
      expect(legacy.missingWeightCount, 1);
      expect(legacy.isComplete, isFalse);
    });

    test('derives task status from total absolute progress', () {
      expect(InternalProgressCalculation.taskStatus(0), TaskStatus.pending);
      expect(InternalProgressCalculation.taskStatus(63.25), TaskStatus.inProgress);
      expect(InternalProgressCalculation.taskStatus(100), TaskStatus.completed);
    });
  });
}
