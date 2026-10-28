import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../users/domain/user_profile.dart';
import '../domain/task_activity.dart';

abstract interface class TaskActivityRepository {
  Stream<List<TaskActivity>> watchForTask(
      String taskId, String projectId, UserProfile actor);
}

class FirestoreTaskActivityRepository implements TaskActivityRepository {
  FirestoreTaskActivityRepository(this._firestore);
  final FirebaseFirestore _firestore;

  @override
  Stream<List<TaskActivity>> watchForTask(
      String taskId, String projectId, UserProfile actor) {
    var query = _firestore
        .collection('task_activity_events')
        .where('projectId', isEqualTo: projectId)
        .where('taskId', isEqualTo: taskId);
    return query.orderBy('createdAt', descending: true).snapshots().map(
        (snapshot) => snapshot.docs.map(TaskActivity.fromFirestore).toList());
  }
}

final taskActivityRepositoryProvider = Provider<TaskActivityRepository>(
    (_) => FirestoreTaskActivityRepository(FirebaseFirestore.instance));
