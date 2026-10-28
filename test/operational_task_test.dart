import 'package:flutter_test/flutter_test.dart';
import 'package:jjp_ingenieria/features/operational_tasks/data/operational_task_repository.dart';
import 'package:jjp_ingenieria/features/operational_tasks/domain/operational_task.dart';
import 'package:jjp_ingenieria/features/users/domain/user_profile.dart';

UserProfile user(String id, UserRole role) => UserProfile(
      uid: id,
      fullName: id,
      email: '$id@test.com',
      role: role,
      isActive: true,
    );

OperationalTask task({
  String assignedBy = 'admin',
  String assignedTo = 'worker',
  OperationalTaskStatus status = OperationalTaskStatus.pending,
  bool evidence = false,
}) =>
    OperationalTask(
      id: 'operational-1',
      title: 'Visita',
      description: 'Revisar obra',
      assignedBy: assignedBy,
      assignedByRole: UserRole.admin,
      assignedTo: assignedTo,
      assignedToRole: UserRole.worker,
      priority: OperationalTaskPriority.medium,
      status: status,
      requiresEvidence: evidence,
      evidence: const [],
    );

void main() {
  group('jerarquía de tareas operativas', () {
    test('admin puede asignar a gestor, supervisor y trabajador', () {
      final admin = user('admin', UserRole.admin);
      expect(
          OperationalTaskPolicy.canAssign(
              admin, user('manager', UserRole.manager)),
          isTrue);
      expect(
          OperationalTaskPolicy.canAssign(
              admin, user('supervisor', UserRole.supervisor)),
          isTrue);
      expect(
          OperationalTaskPolicy.canAssign(
              admin, user('worker', UserRole.worker)),
          isTrue);
    });
    test('gestor delega a supervisor y trabajador, no hacia arriba', () {
      final manager = user('manager', UserRole.manager);
      expect(
          OperationalTaskPolicy.canAssign(
              manager, user('supervisor', UserRole.supervisor)),
          isTrue);
      expect(
          OperationalTaskPolicy.canAssign(
              manager, user('worker', UserRole.worker)),
          isTrue);
      expect(
          OperationalTaskPolicy.canAssign(
              manager, user('admin', UserRole.admin)),
          isFalse);
    });
    test('supervisor solo delega a trabajador', () {
      final supervisor = user('supervisor', UserRole.supervisor);
      expect(
          OperationalTaskPolicy.canAssign(
              supervisor, user('worker', UserRole.worker)),
          isTrue);
      expect(
          OperationalTaskPolicy.canAssign(
              supervisor, user('manager', UserRole.manager)),
          isFalse);
    });
    test('worker, client y autoasignación no pueden delegar', () {
      expect(
          OperationalTaskPolicy.canAssign(
              user('worker', UserRole.worker), user('other', UserRole.worker)),
          isFalse);
      expect(
          OperationalTaskPolicy.canAssign(
              user('client', UserRole.client), user('worker', UserRole.worker)),
          isFalse);
      expect(
          OperationalTaskPolicy.canAssign(
              user('admin', UserRole.admin), user('admin', UserRole.worker)),
          isFalse);
    });
  });

  group('flujo de tarea operativa', () {
    final worker = user('worker', UserRole.worker);
    final assigner = user('admin', UserRole.admin);
    test('se crea pendiente y el responsable puede iniciarla', () {
      expect(task().status, OperationalTaskStatus.pending);
      expect(OperationalTaskPolicy.canStart(task(), worker), isTrue);
      expect(
          OperationalTaskPolicy.canStart(
              task(), user('other', UserRole.worker)),
          isFalse);
    });
    test('responsable puede enviar pendiente o en curso; otro no', () {
      expect(OperationalTaskPolicy.canSubmit(task(), worker), isTrue);
      expect(
          OperationalTaskPolicy.canSubmit(
              task(status: OperationalTaskStatus.inProgress), worker),
          isTrue);
      expect(
          OperationalTaskPolicy.canSubmit(
              task(status: OperationalTaskStatus.rejected), worker),
          isTrue);
      expect(OperationalTaskPolicy.canSubmit(task(), assigner), isFalse);
    });
    test('solo el asignador aprueba o rechaza su tarea pendiente de revisión',
        () {
      final waiting = task(status: OperationalTaskStatus.pendingReview);
      expect(OperationalTaskPolicy.canApprove(waiting, assigner), isTrue);
      expect(OperationalTaskPolicy.canReject(waiting, assigner), isTrue);
      expect(
          OperationalTaskPolicy.canApprove(
              waiting, user('other-admin', UserRole.admin)),
          isFalse);
    });
    test('cancelación es lógica y no aplica a aprobadas', () {
      expect(OperationalTaskPolicy.canCancel(task(), assigner), isTrue);
      expect(
          OperationalTaskPolicy.canCancel(
              task(status: OperationalTaskStatus.approved), assigner),
          isFalse);
    });
  });

  group('validación del borrador', () {
    OperationalTaskDraft draft(
            {DateTime? start, DateTime? end, String? projectId}) =>
        OperationalTaskDraft(
          title: 'Visita',
          description: 'Revisar acabados',
          assignedTo: 'worker',
          assignedToRole: UserRole.worker,
          priority: OperationalTaskPriority.high,
          requiresEvidence: true,
          projectId: projectId,
          scheduledStart: start,
          scheduledEnd: end,
        );
    test('admite tarea con o sin obra', () {
      expect(draft(projectId: 'project-1').validate(), isNull);
      expect(draft().validate(), isNull);
    });
    test('rechaza fin programado anterior al inicio', () {
      expect(
          draft(start: DateTime(2026, 10, 2), end: DateTime(2026, 10, 1))
              .validate(),
          isNotNull);
    });
  });
}
