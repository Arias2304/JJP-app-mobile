import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../progress_reports/domain/task_progress_report.dart';
import '../../projects/domain/project_task.dart';
import '../../users/domain/user_profile.dart';

abstract interface class DashboardRepository {
  Stream<List<ProjectTask>> watchTasks(
      UserProfile actor, List<String> projectIds);
  Stream<List<TaskProgressReport>> watchRecentReports(
      UserProfile actor, List<String> projectIds);
  Stream<List<TaskProgressReport>> watchPendingReports(
      UserProfile actor, List<String> projectIds);
}

class FirestoreDashboardRepository implements DashboardRepository {
  FirestoreDashboardRepository(this._firestore);
  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> get _tasks =>
      _firestore.collection('tasks');
  CollectionReference<Map<String, dynamic>> get _reports =>
      _firestore.collection('task_progress_reports');

  bool get _hasProjects => true;

  @override
  Stream<List<ProjectTask>> watchTasks(
      UserProfile actor, List<String> projectIds) {
    Query<Map<String, dynamic>> query;
    switch (actor.role) {
      case UserRole.admin:
        query = _tasks.orderBy('dueDate').limit(100);
      case UserRole.worker:
        query = _tasks
            .where('assignedUserIds', arrayContains: actor.uid)
            .orderBy('dueDate')
            .limit(50);
      case UserRole.supervisor:
      case UserRole.manager:
        if (projectIds.isEmpty || !_hasProjects) return Stream.value(const []);
        query = _tasks
            .where('projectId', whereIn: projectIds.take(10).toList())
            .orderBy('dueDate')
            .limit(100);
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
            .limit(5);
      case UserRole.supervisor:
      case UserRole.manager:
        if (projectIds.isEmpty || !_hasProjects) return Stream.value(const []);
        query = _reports
            .where('projectId', whereIn: projectIds.take(10).toList())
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
        .where('projectId', whereIn: projectIds.take(10).toList())
        .where('status', isEqualTo: actor.role == UserRole.manager ? 'pending_manager' : 'pending_supervisor')
        .orderBy('createdAt', descending: true)
        .limit(100)
        .snapshots()
        .map((snapshot) =>
            snapshot.docs.map(TaskProgressReport.fromFirestore).toList());
  }
}

final dashboardRepositoryProvider = Provider<DashboardRepository>(
    (_) => FirestoreDashboardRepository(FirebaseFirestore.instance));
