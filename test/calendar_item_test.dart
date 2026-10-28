import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jjp_ingenieria/features/calendar/domain/calendar_item.dart';
import 'package:jjp_ingenieria/features/operational_tasks/domain/operational_task.dart';
import 'package:jjp_ingenieria/features/projects/domain/project_task.dart';
import 'package:jjp_ingenieria/features/users/domain/user_profile.dart';

void main() {
  group('CalendarItem', () {
    test('uses scheduled start ahead of due date and namespaces the source',
        () {
      final start = DateTime(2026, 10, 15, 8);
      final due = DateTime(2026, 10, 20);
      final item = CalendarItem.fromProjectTask(ProjectTask(
        id: 'same-id',
        projectId: 'project-1',
        objectiveId: 'objective-1',
        activityId: 'activity-1',
        title: 'Instalar tomas',
        description: '',
        assignedUserIds: const ['worker-1'],
        priority: TaskPriority.high,
        status: TaskStatus.pending,
        dueDate: due,
        scheduledStart: Timestamp.fromDate(start),
        scheduledEnd: Timestamp.fromDate(start.add(const Duration(hours: 3))),
        createdBy: 'supervisor-1',
      ));

      expect(item.id, 'project:same-id');
      expect(item.effectiveDate, start);
      expect(item.sourceType, CalendarSourceType.projectTask);
    });

    test('maps operational tasks and filters completed statuses together', () {
      final item = CalendarItem.fromOperationalTask(OperationalTask(
        id: 'same-id',
        title: 'Visita',
        description: '',
        assignedBy: 'manager-1',
        assignedByRole: UserRole.manager,
        assignedTo: 'worker-1',
        assignedToRole: UserRole.worker,
        priority: OperationalTaskPriority.medium,
        status: OperationalTaskStatus.approved,
        requiresEvidence: false,
        evidence: const [],
        dueDate: Timestamp.fromDate(DateTime(2026, 10, 15)),
      ));

      expect(item.id, 'operational:same-id');
      expect(item.effectiveDate, DateTime(2026, 10, 15));
      expect(
          const CalendarFilters(status: CalendarStatusFilter.completed)
              .allows(item),
          isTrue);
      expect(
          const CalendarFilters(type: CalendarItemTypeFilter.projectTasks)
              .allows(item),
          isFalse);
    });
  });
}
