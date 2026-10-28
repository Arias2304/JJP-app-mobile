import 'package:flutter_test/flutter_test.dart';
import 'package:jjp_ingenieria/features/client/domain/client_project_media.dart';

void main() {
  group('HU 4.3 publicación de galería', () {
    test('solo acepta reportes aprobados', () {
      expect(ClientMediaPublicationValidation.isApprovedReport('approved'), isTrue);
      for (final status in ['pending_supervisor', 'pending_manager', 'pending_admin', 'rejected']) {
        expect(ClientMediaPublicationValidation.isApprovedReport(status), isFalse);
      }
    });

    test('la ruta debe pertenecer exactamente al reporte y tarea', () {
      expect(ClientMediaPublicationValidation.belongsToReport(
        projectId: 'project-a', taskId: 'task-a', reportId: 'report-a',
        fileName: 'photo_1.jpg',
        path: 'projects/project-a/tasks/task-a/progress_reports/report-a/photo_1.jpg',
      ), isTrue);
      expect(ClientMediaPublicationValidation.belongsToReport(
        projectId: 'project-a', taskId: 'task-a', reportId: 'report-a',
        fileName: 'photo_1.jpg',
        path: 'projects/project-b/tasks/task-a/progress_reports/report-a/photo_1.jpg',
      ), isFalse);
    });

    test('rechaza nombres que puedan alterar la ruta de Storage', () {
      expect(ClientMediaPublicationValidation.isSafeFileName('photo_1.jpg'), isTrue);
      expect(ClientMediaPublicationValidation.isSafeFileName('../secret.jpg'), isFalse);
    });
  });
}
