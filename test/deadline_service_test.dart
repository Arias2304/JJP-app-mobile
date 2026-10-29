import 'package:flutter_test/flutter_test.dart';
import 'package:jjp_ingenieria/features/deadlines/domain/deadline_service.dart';

DeadlineStatus status({
  DateTime? dueDate,
  String value = 'pending',
  DeadlineTaskType type = DeadlineTaskType.projectTask,
  required DateTime now,
}) =>
    DeadlineService.getDeadlineStatus(
      dueDate: dueDate,
      status: value,
      taskType: type,
      now: now,
    );

void main() {
  final now = DateTime(2026, 10, 28, 10);

  group('DeadlineService', () {
    test('keeps items without a due date out of deadline groups', () {
      expect(status(now: now, dueDate: null), DeadlineStatus.noDueDate);
    });

    test('classifies dates outside the 24 hour window as upcoming', () {
      expect(status(now: now, dueDate: now.add(const Duration(days: 3))),
          DeadlineStatus.upcoming);
    });

    test('classifies the 24-hour window before a later tomorrow deadline', () {
      expect(status(now: now, dueDate: DateTime(2026, 10, 29, 9)),
          DeadlineStatus.dueSoon);
      expect(status(now: now, dueDate: DateTime(2026, 10, 29, 18)),
          DeadlineStatus.dueTomorrow);
    });

    test('uses local calendar days for today and overdue', () {
      expect(status(now: now, dueDate: DateTime(2026, 10, 28, 18)),
          DeadlineStatus.dueToday);
      expect(status(now: now, dueDate: DateTime(2026, 10, 27, 23, 59)),
          DeadlineStatus.overdue);
    });

    test('terminal statuses never become overdue', () {
      expect(
          status(
              now: now,
              dueDate: now.subtract(const Duration(days: 1)),
              value: 'completed'),
          DeadlineStatus.completed);
      expect(
          status(
              now: now,
              dueDate: now.subtract(const Duration(days: 1)),
              value: 'cancelled'),
          DeadlineStatus.completed);
      expect(
          status(
              now: now,
              dueDate: now.subtract(const Duration(days: 1)),
              value: 'approved',
              type: DeadlineTaskType.operationalTask),
          DeadlineStatus.completed);
    });

    test('operational work submitted for review is not late execution', () {
      expect(status(
          now: now,
          dueDate: now.subtract(const Duration(days: 1)),
          value: 'pending_review',
          type: DeadlineTaskType.operationalTask),
          DeadlineStatus.pendingReview);
    });
  });
}
