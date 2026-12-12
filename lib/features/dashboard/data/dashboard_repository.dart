import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/stream_utils.dart';
import '../../progress_reports/domain/task_progress_report.dart';
import '../../projects/domain/project_task.dart';
import '../../project_timeline/domain/project_timeline_event.dart';
import '../../users/domain/user_profile.dart';

abstract interface class DashboardRepository {
  Stream<List<ProjectTask>> watchTasks(
      UserProfile actor, List<String> projectIds);
  Stream<List<TaskProgressReport>> watchRecentReports(
      UserProfile actor, List<String> projectIds);
  Stream<List<TaskProgressReport>> watchPendingReports(
      UserProfile actor, List<String> projectIds);
  Stream<List<ProjectTimelineEvent>> watchRecentTimeline(
      UserProfile actor, List<String> projectIds);
  Stream<Map<String, num>> watchInternalProgress(
      UserProfile actor, List<String> projectIds);
}

class FirestoreDashboardRepository implements DashboardRepository {
  FirestoreDashboardRepository(this._firestore);
  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> get _tasks =>
      _firestore.collection('tasks');
  CollectionReference<Map<String, dynamic>> get _workerTaskViews =>
      _firestore.collection('worker_task_views');
  CollectionReference<Map<String, dynamic>> get _reports =>
      _firestore.collection('task_progress_reports');
  CollectionReference<Map<String, dynamic>> get _timeline =>
      _firestore.collection('project_timeline_events');
  CollectionReference<Map<String, dynamic>> get _internalMetrics =>
      _firestore.collection('project_internal_metrics');

  bool get _hasProjects => true;

  @override
  Stream<List<ProjectTask>> watchTasks(
      UserProfile actor, List<String> projectIds) {
    // The dashboard only reports open work (overdue / due today / open
    // counts). Filtering by status keeps completed history from filling the
    // page and hiding current deadlines as the project ages.
    const openStatuses = ['pending', 'in_progress'];
    Query<Map<String, dynamic>> query;
    switch (actor.role) {
      case UserRole.admin:
        query = _tasks
            .where('status', whereIn: openStatuses)
            .orderBy('dueDate')
            .limit(500);
      case UserRole.worker:
        // The internal task document contains financial/aggregate fields.
        // Workers only receive the server-maintained execution projection.
        query = _workerTaskViews
            .where('workerId', isEqualTo: actor.uid)
            .orderBy('dueDate')
            .limit(50);
      case UserRole.supervisor:
      case UserRole.manager:
        if (projectIds.isEmpty || !_hasProjects) return Stream.value(const []);
        // One equality query per project: no 30-project cap, and each query
        // is directly provable by the isManager/isSupervisor read rule.
        return combineLatestLists([
          for (final projectId in projectIds.toSet())
            _tasks
                .where('projectId', isEqualTo: projectId)
                .where('status', whereIn: openStatuses)
                .orderBy('dueDate')
                .limit(200)
                .snapshots()
                .map((snapshot) => snapshot.docs
                    .map(ProjectTask.fromFirestore)
                    // Tareas que el Admin ocultó a este rol.
                    .where((task) => task.visibleTo(actor.role?.value))
                    .toList()),
        ]);
      case UserRole.client:
      case null:
        return Stream.value(const []);
    }
    return query.snapshots().map(
        (snapshot) => snapshot.docs.map(ProjectTask.fromFirestore).toList());
  }

  @override
  Stream<List<TaskProgressReport>> watchRecentReports(
      UserProfile actor, List<String> projectIds) {
    Query<Map<String, dynamic>> query;
    switch (actor.role) {
      case UserRole.admin:
        query = _reports.orderBy('createdAt', descending: true).limit(5);
      case UserRole.worker:
        query = _reports
            .where('createdBy', isEqualTo: actor.uid)
            .orderBy('createdAt', descending: true)
            .limit(100);
      case UserRole.supervisor:
      case UserRole.manager:
        if (projectIds.isEmpty || !_hasProjects) return Stream.value(const []);
        query = _reports
            .where('projectId', whereIn: projectIds.take(30).toList())
            .orderBy('createdAt', descending: true)
            .limit(5);
      case UserRole.client:
      case null:
        return Stream.value(const []);
    }
    return query.snapshots().map((snapshot) =>
        snapshot.docs.map(TaskProgressReport.fromFirestore).toList());
  }

  @override
  Stream<List<TaskProgressReport>> watchPendingReports(
      UserProfile actor, List<String> projectIds) {
    if (actor.role == UserRole.admin) {
      return _reports
          .where('status', isEqualTo: 'pending_admin')
          .orderBy('createdAt', descending: true)
          .limit(100)
          .snapshots()
          .map((snapshot) =>
              snapshot.docs.map(TaskProgressReport.fromFirestore).toList());
    }
    if ((actor.role != UserRole.supervisor && actor.role != UserRole.manager) || projectIds.isEmpty) {
      return Stream.value(const []);
    }
    return _reports
        .where('projectId', whereIn: projectIds.take(30).toList())
        .where('status', isEqualTo: actor.role == UserRole.manager ? 'pending_manager' : 'pending_supervisor')
        .orderBy('createdAt', descending: true)
        .limit(100)
        .snapshots()
        .map((snapshot) =>
            snapshot.docs.map(TaskProgressReport.fromFirestore).toList());
  }

  @override
  Stream<List<ProjectTimelineEvent>> watchRecentTimeline(
      UserProfile actor, List<String> projectIds) {
    // The audit trail is intentionally visible only to the two roles allowed
    // by its Firestore rules. Supervisor/worker dashboards never issue this
    // query, so private event payloads cannot reach them.
    if (actor.role == UserRole.admin) {
      return _timeline.orderBy('createdAt', descending: true).limit(5).snapshots().map(
          (snapshot) => snapshot.docs.map(ProjectTimelineEvent.fromFirestore).toList());
    }
    if (actor.role != UserRole.manager || projectIds.isEmpty) {
      return Stream.value(const []);
    }
    return _timeline
        .where('projectId', whereIn: projectIds.take(30).toList())
        .orderBy('createdAt', descending: true)
        .limit(5)
        .snapshots()
        .map((snapshot) => snapshot.docs.map(ProjectTimelineEvent.fromFirestore).toList());
  }

  @override
  Stream<Map<String, num>> watchInternalProgress(
      UserProfile actor, List<String> projectIds) {
    if ((actor.role != UserRole.admin && actor.role != UserRole.manager) ||
        projectIds.isEmpty) {
      return Stream.value(const {});
    }
    return _internalMetrics
        .where(FieldPath.documentId, whereIn: projectIds.take(30).toList())
        .snapshots()
        .map((snapshot) => {
              for (final document in snapshot.docs)
                if (document.data()['internalProgressPercentage'] is num)
                  document.id: (document.data()['internalProgressPercentage'] as num).clamp(0, 100),
            });
  }
}

final dashboardRepositoryProvider = Provider<DashboardRepository>(
    (_) => FirestoreDashboardRepository(FirebaseFirestore.instance));
