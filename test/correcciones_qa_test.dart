import 'package:flutter_test/flutter_test.dart';
import 'package:jjp_ingenieria/core/utils/colombian_business_days.dart';
import 'package:jjp_ingenieria/features/progress_reports/domain/task_progress_report.dart';
import 'package:jjp_ingenieria/features/projects/data/project_repository.dart';
import 'package:jjp_ingenieria/features/projects/domain/project.dart';
import 'package:jjp_ingenieria/features/projects/domain/project_policy.dart';
import 'package:jjp_ingenieria/features/projects/domain/project_task.dart';
import 'package:jjp_ingenieria/features/projects/domain/task_payment.dart';
import 'package:jjp_ingenieria/features/projects/presentation/project_form_widgets.dart';
import 'package:jjp_ingenieria/features/quotes/domain/project_quote.dart';
import 'package:jjp_ingenieria/features/quotes/domain/quote_weights.dart';
import 'package:jjp_ingenieria/features/users/domain/user_profile.dart';
import 'package:jjp_ingenieria/shared/widgets/input_formatters.dart';

Project project({List<String> managers = const [], List<String> supervisors = const []}) =>
    Project(
        id: 'p1',
        projectNumber: '1',
        name: 'Obra',
        complexName: 'C',
        address: 'A',
        city: 'Bogotá D.C.',
        startDate: DateTime(2026),
        estimatedEndDate: DateTime(2027),
        managerId: 'm1',
        supervisorId: 's1',
        managerIds: managers,
        supervisorIds: supervisors,
        clientIds: const [],
        status: ProjectStatus.started,
        totalTasks: 0,
        completedTasks: 0,
        progressPercentage: 0,
        createdBy: 'admin');

UserProfile user(String id, UserRole role) => UserProfile(
    uid: id, fullName: id, email: '$id@test.com', role: role, isActive: true);

void main() {
  group('varios gestores y supervisores', () {
    test('el principal y los de la lista tienen acceso, sin duplicados', () {
      final p = project(managers: ['m1', 'm2'], supervisors: ['s2']);
      expect(p.managers, ['m1', 'm2']);
      expect(p.supervisors, ['s1', 's2']);
      expect(ProjectPolicy.canManageTasks(user('m2', UserRole.manager), p), isTrue);
      expect(ProjectPolicy.canManageTasks(user('s2', UserRole.supervisor), p), isTrue);
      expect(ProjectPolicy.canManageTasks(user('s3', UserRole.supervisor), p), isFalse);
      expect(ProjectPolicy.canViewFinancials(user('m2', UserRole.manager), p), isTrue);
    });
    test('la obra nueva exige al menos un gestor', () {
      ProjectDraft draft(List<String> managers) => ProjectDraft(
          projectNumber: '2',
          name: 'Obra',
          complexName: 'C',
          address: 'A',
          city: 'Bogotá D.C.',
          startDate: DateTime(2026, 1, 2),
          estimatedEndDate: DateTime(2026, 3),
          managerIds: managers,
          supervisorIds: const ['s1', 's2'],
          initialTasks: const [],
          structureFromQuote: true,
          executionBusinessDays: 40);
      expect(draft(const []).validate(), isNotNull);
      expect(draft(const ['m1', 'm2']).validate(), isNull);
      expect(draft(const ['m1']).supervisors, ['s1', 's2']);
    });
  });

  group('días hábiles de la obra', () {
    test('la fecha de fin sale del inicio y los días hábiles', () {
      // Viernes 4 de diciembre de 2026; el 8 es festivo (Inmaculada).
      final end = BusinessDaysField.endDate(DateTime(2026, 12, 4), '3');
      // 4 (vie), 7 (lun), 9 (mié): se salta el fin de semana y el festivo.
      expect(end, DateTime(2026, 12, 9));
      expect(ColombianBusinessDays.count(DateTime(2026, 12, 4), end!), 3);
    });
    test('sin días válidos no hay fecha', () {
      expect(BusinessDaysField.endDate(DateTime(2026), ''), isNull);
      expect(BusinessDaysField.endDate(DateTime(2026), '0'), isNull);
    });
  });

  group('visibilidad de tareas por rol', () {
    ProjectTask task({bool managers = false, bool supervisors = false}) =>
        ProjectTask(
            id: 't',
            projectId: 'p1',
            title: 'T',
            description: 'D',
            assignedUserIds: const [],
            priority: TaskPriority.medium,
            status: TaskStatus.pending,
            dueDate: DateTime(2026),
            createdBy: 'admin',
            hiddenFromManagers: managers,
            hiddenFromSupervisors: supervisors);
    test('por defecto la ven todos', () {
      expect(task().visibleTo('manager'), isTrue);
      expect(task().visibleTo('supervisor'), isTrue);
    });
    test('oculta a supervisores', () {
      final t = task(supervisors: true);
      expect(t.visibleTo('supervisor'), isFalse);
      expect(t.visibleTo('manager'), isTrue);
      expect(t.visibleTo('admin'), isTrue);
    });
    test('la aprobación salta la etapa del rol que no la ve', () {
      expect(
          ProgressReportFlow.entryStatus(
              hiddenFromSupervisors: false, hiddenFromManagers: false),
          TaskProgressReportStatus.pendingSupervisor);
      expect(
          ProgressReportFlow.entryStatus(
              hiddenFromSupervisors: true, hiddenFromManagers: false),
          TaskProgressReportStatus.pendingManager);
      expect(
          ProgressReportFlow.entryStatus(
              hiddenFromSupervisors: true, hiddenFromManagers: true),
          TaskProgressReportStatus.pendingAdmin);
      expect(ProgressReportFlow.afterSupervisor(hiddenFromManagers: true),
          TaskProgressReportStatus.pendingAdmin);
    });
  });

  group('cotización interna (pago al trabajador)', () {
    test('suma pagos por actividad y calcula la ganancia', () {
      const payments = [
        TaskPayment(taskId: 't1', projectId: 'p', activityId: 'a1', amount: 300),
        TaskPayment(taskId: 't2', projectId: 'p', activityId: 'a1', amount: 200),
        TaskPayment(taskId: 't3', projectId: 'p', activityId: 'a2', amount: 50),
      ];
      final pay = InternalQuoteLine.payFor('a1', payments);
      expect(pay, 500);
      final line = InternalQuoteLine(clientValue: 1000, workerPay: pay);
      expect(line.margin, 500);
      expect(line.marginPercentage, 50);
      expect(InternalQuoteLine.payFor(null, payments), 0);
    });
  });

  group('pesos manuales del Excel', () {
    test('sin pesos manuales reparte por valor', () {
      expect(QuoteWeights.resolve([100, 300], [null, null]), [25, 75]);
    });
    test('respeta el manual y reparte el resto', () {
      final weights = QuoteWeights.resolve([100, 100, 200], [40, null, null]);
      expect(weights[0], 40);
      expect(weights[1], 20);
      expect(weights[2], 40);
      expect(weights.fold<num>(0, (a, b) => a + b), closeTo(100, 0.001));
    });
    test('valida que sumen 100', () {
      expect(QuoteWeights.validate([null, null]), isNull);
      expect(QuoteWeights.validate([60, 50]), isNotNull);
      expect(QuoteWeights.validate([60, 40]), isNull);
      expect(QuoteWeights.validate([100, null]), isNotNull);
      expect(QuoteWeights.validate([0, null]), isNotNull);
    });
    test('el ítem editado recalcula su valor', () {
      const item = QuoteItem(description: 'Piso', quantity: 2, unit: 'm2', unitPrice: 1000);
      final edited = item.copyWith(quantity: 3.5, unitPrice: 2000, weight: () => 30);
      expect(edited.value, 7000);
      expect(edited.weight, 30);
      expect(edited.copyWith(weight: () => null).weight, isNull);
    });
  });

  group('campos numéricos', () {
    test('moneda con puntos de miles', () {
      expect(formatThousands(1250000), '1.250.000');
      expect(parseCurrency('1.250.000'), 1250000);
      expect(parseCurrency(''), isNull);
      expect(parseDecimal('12,5'), 12.5);
    });
  });
}
