import 'package:flutter_test/flutter_test.dart';
import 'package:jjp_ingenieria/features/projects/domain/project_task.dart';
import 'package:jjp_ingenieria/features/progress_reports/domain/task_progress_report.dart';
import 'package:jjp_ingenieria/features/users/domain/user_profile.dart';

void main() {
  group('validación de avances de tarea', () {
    final today = DateTime(2026, 9, 21);

    String? validate({
      String description = 'Canalización completada.',
      DateTime? date,
      int photos = 1,
      String objectiveId = 'objective-1',
    }) =>
        TaskProgressReportValidation.validate(
          description: description,
          workDate: date ?? today,
          photoCount: photos,
          objectiveId: objectiveId,
          now: today,
        );

    test('un reporte válido con una fotografía se acepta', () {
      expect(validate(), isNull);
    });

    test('un reporte válido con cinco fotografías se acepta', () {
      expect(validate(photos: 5), isNull);
    });

    test('la descripción vacía se rechaza', () {
      expect(validate(description: '  '), 'Debes ingresar una descripción.');
    });

    test('un reporte requiere un objetivo activo', () {
      expect(
          validate(objectiveId: ''), 'Debes seleccionar un objetivo activo.');
    });

    test('un reporte sin fotografías se rechaza', () {
      expect(validate(photos: 0), 'Debes adjuntar al menos una fotografía.');
    });

    test('la sexta fotografía se rechaza', () {
      expect(validate(photos: 6), 'Solo puedes adjuntar hasta 5 fotografías.');
    });

    test('una fecha futura se rechaza', () {
      expect(validate(date: today.add(const Duration(days: 1))),
          'La fecha del trabajo no puede ser futura.');
    });

    test('el primer estado disponible es pending_supervisor', () {
      expect(TaskProgressReportStatus.pendingSupervisor.value,
          'pending_supervisor');
    });
  });

  group('permisos de avances de tarea', () {
    final worker = UserProfile(
      uid: 'worker-1',
      fullName: 'Worker',
      email: 'worker@test.com',
      role: UserRole.worker,
      isActive: true,
    );

    ProjectTask task(
            {TaskStatus status = TaskStatus.pending, List<String>? assigned}) =>
        ProjectTask(
          id: 'task-1',
          projectId: 'project-1',
          title: 'Tarea',
          description: 'Descripción',
          assignedUserIds: assigned ?? ['worker-1'],
          priority: TaskPriority.medium,
          status: status,
          dueDate: DateTime(2026, 9, 30),
          createdBy: 'admin',
          progressPercentage: 45,
        );

    test('un worker asignado y miembro activo puede registrar avance', () {
      expect(
          TaskProgressReportPermission.validate(
              actor: worker, task: task(), isActiveProjectMember: true),
          isNull);
    });

    test('un worker no asignado no puede registrar avance', () {
      expect(
          TaskProgressReportPermission.validate(
              actor: worker,
              task: task(assigned: []),
              isActiveProjectMember: true),
          'No tienes permiso para registrar avances en esta tarea.');
    });

    test('una tarea cancelada no acepta avance', () {
      expect(
          TaskProgressReportPermission.validate(
              actor: worker,
              task: task(status: TaskStatus.cancelled),
              isActiveProjectMember: true),
          'No puedes registrar avances en una tarea cancelada.');
    });

    test('una tarea terminada no acepta avance', () {
      expect(
          TaskProgressReportPermission.validate(
              actor: worker,
              task: task(status: TaskStatus.completed),
              isActiveProjectMember: true),
          'No puedes registrar avances en una tarea finalizada.');
    });
  });
  group('validaciÃ³n de revisiÃ³n', () {
    test('aprobar exige porcentaje vÃ¡lido y no decreciente', () {
      expect(
          TaskProgressReviewValidation.approve(
              newProgress: null, currentProgress: 30),
          isNotNull);
      expect(
          TaskProgressReviewValidation.approve(
              newProgress: -1, currentProgress: 30),
          isNotNull);
      expect(
          TaskProgressReviewValidation.approve(
              newProgress: 101, currentProgress: 30),
          isNotNull);
      expect(
          TaskProgressReviewValidation.approve(
              newProgress: 20, currentProgress: 30),
          isNotNull);
      expect(
          TaskProgressReviewValidation.approve(
              newProgress: 30, currentProgress: 30),
          isNull);
    });
    test('rechazar exige motivo', () {
      expect(TaskProgressReviewValidation.reject(' '), isNotNull);
      expect(TaskProgressReviewValidation.reject('Evidencia insuficiente.'),
          isNull);
    });
  });
}
