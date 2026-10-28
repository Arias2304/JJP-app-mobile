import 'package:flutter_test/flutter_test.dart';
import 'package:jjp_ingenieria/features/project_timeline/domain/project_timeline_event.dart';
import 'package:jjp_ingenieria/features/project_timeline/presentation/project_timeline_providers.dart';

ProjectTimelineEvent event(ProjectTimelineEventType type) => ProjectTimelineEvent(
      id: type.value,
      projectId: 'project-1',
      type: type,
      actorId: 'admin-1',
      actorRole: 'admin',
      actorDisplayName: 'Ana',
      title: 'Evento',
      description: 'Descripcion',
      entityType: TimelineEntityType.project,
      entityId: 'entity-1',
      createdAt: null,
      metadata: const {},
      visibility: TimelineVisibility.adminManager,
      systemGenerated: false,
    );

void main() {
  test('uses typed enum serialization with a safe fallback', () {
    expect(ProjectTimelineEventType.progressSubmitted.value, 'progressSubmitted');
    expect(ProjectTimelineEventType.fromValue('taskCreated'),
        ProjectTimelineEventType.taskCreated);
    expect(ProjectTimelineEventType.fromValue('unknown'),
        ProjectTimelineEventType.projectUpdated);
  });

  test('groups event types into the timeline filters', () {
    expect(matchesTimelineFilter(event(ProjectTimelineEventType.taskAssigned),
        TimelineFilter.tasks), isTrue);
    expect(matchesTimelineFilter(event(ProjectTimelineEventType.progressRejected),
        TimelineFilter.approvals), isTrue);
    expect(matchesTimelineFilter(event(ProjectTimelineEventType.financialsUpdated),
        TimelineFilter.client), isFalse);
  });
}
