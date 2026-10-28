import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/project_timeline_repository.dart';
import '../domain/project_timeline_event.dart';

enum TimelineFilter { all, project, tasks, progress, approvals, client }

final timelineFilterProvider = StateProvider.autoDispose
    .family<TimelineFilter, String>((_, __) => TimelineFilter.all);

final projectTimelineProvider = StreamProvider.autoDispose
    .family<List<ProjectTimelineEvent>, String>((ref, projectId) => ref
        .watch(projectTimelineRepositoryProvider)
        .watchFirstPage(projectId));

/// Older pages are fetched with a Firestore cursor while the newest page stays
/// live. A new event therefore appears immediately without reloading history.
final timelineExtraEventsProvider = StateProvider.autoDispose
    .family<List<ProjectTimelineEvent>, String>((_, __) => const []);

bool matchesTimelineFilter(ProjectTimelineEvent event, TimelineFilter filter) {
  switch (filter) {
    case TimelineFilter.all:
      return true;
    case TimelineFilter.project:
      return {ProjectTimelineEventType.projectCreated,
        ProjectTimelineEventType.projectUpdated,
        ProjectTimelineEventType.objectiveCreated,
        ProjectTimelineEventType.activityCreated,
        ProjectTimelineEventType.memberAssigned,
        ProjectTimelineEventType.memberRemoved}.contains(event.type);
    case TimelineFilter.tasks:
      return {ProjectTimelineEventType.taskCreated,
        ProjectTimelineEventType.taskAssigned,
        ProjectTimelineEventType.taskUpdated,
        ProjectTimelineEventType.taskCompleted}.contains(event.type);
    case TimelineFilter.progress:
      return event.type == ProjectTimelineEventType.progressSubmitted ||
          event.type == ProjectTimelineEventType.internalProgressUpdated;
    case TimelineFilter.approvals:
      return {ProjectTimelineEventType.progressApprovedSupervisor,
        ProjectTimelineEventType.progressApprovedManager,
        ProjectTimelineEventType.progressApprovedAdmin,
        ProjectTimelineEventType.progressRejected,
        ProjectTimelineEventType.operationalTaskApproved,
        ProjectTimelineEventType.operationalTaskRejected}.contains(event.type);
    case TimelineFilter.client:
      return {ProjectTimelineEventType.clientProgressPublished,
        ProjectTimelineEventType.clientMilestonePublished,
        ProjectTimelineEventType.clientMediaPublished}.contains(event.type);
  }
}
