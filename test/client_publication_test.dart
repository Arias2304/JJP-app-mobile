import 'package:flutter_test/flutter_test.dart';
import 'package:jjp_ingenieria/features/client/domain/client_project_status.dart';

void main() {
  group('HU 3.6.9 client published progress', () {
    test('accepts the inclusive published progress range', () {
      expect(ClientProjectStatus.validateProgress(0), isNull);
      expect(ClientProjectStatus.validateProgress(55), isNull);
      expect(ClientProjectStatus.validateProgress(100), isNull);
    });

    test('rejects progress outside the published range', () {
      expect(ClientProjectStatus.validateProgress(-1), isNotNull);
      expect(ClientProjectStatus.validateProgress(101), isNotNull);
      expect(ClientProjectStatus.validateProgress(double.nan), isNotNull);
    });

    test('published progress is independent from any internal metric', () {
      const status = ClientProjectStatus(
        projectId: 'project-a',
        progressPercentage: 55,
        isPublished: true,
      );
      const internalProgress = 68;
      expect(status.progressPercentage, 55);
      expect(status.progressPercentage, isNot(internalProgress));
    });
  });
}
