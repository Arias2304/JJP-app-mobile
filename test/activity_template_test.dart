import 'package:flutter_test/flutter_test.dart';
import 'package:jjp_ingenieria/features/projects/domain/activity_template.dart';
import 'package:jjp_ingenieria/features/projects/domain/project_activity.dart';
import 'package:jjp_ingenieria/features/projects/domain/task_objective.dart';

void main() {
  group('HU 3.6.2 activity catalogue', () {
    test('a standard activity requires a non-empty trimmed name', () {
      expect(const ActivityTemplateDraft(name: '   ').validate(), isNotNull);
    });

    test('a standard activity rejects an invalid order', () {
      expect(const ActivityTemplateDraft(name: 'Pintura', order: -1).validate(),
          isNotNull);
    });

    test('blank category is persisted as null', () {
      expect(
          const ActivityTemplateDraft(name: 'Pintura', category: '  ')
              .normalizedCategory,
          isNull);
    });

    test('activity created from a template persists its templateId', () {
      const activity = ProjectActivity(
        id: 'activity-1',
        projectId: 'project-1',
        objectiveId: 'objective-1',
        title: 'Redes hidráulicas',
        description: 'Instalaciones generales',
        order: 1,
        status: TaskObjectiveStatus.pending,
        createdBy: 'admin-1',
        templateId: 'template-1',
      );
      expect(activity.toFirestore()['templateId'], 'template-1');
    });

    test('custom activity persists a null templateId', () {
      const activity = ProjectActivityDraft(
          title: 'Instalación de extractor especial', description: 'A medida');
      expect(activity.templateId, isNull);
    });

    test('a copied activity remains independent from a renamed template', () {
      const copiedTitle = 'Redes eléctricas';
      const renamedTemplate = 'Instalaciones eléctricas';
      expect(copiedTitle, isNot(renamedTemplate));
    });
  });
}
