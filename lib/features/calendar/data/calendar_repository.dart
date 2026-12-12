import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../operational_tasks/domain/operational_task.dart';
import '../../projects/domain/project_task.dart';
import '../../users/domain/user_profile.dart';
import '../domain/calendar_item.dart';

/// Reads the two source collections in parallel and normalizes their snapshots.
/// Calendar items are never written to Firestore.
abstract interface class CalendarRepository {
  Stream<List<CalendarItem>> watchItemsForRange({
    required UserProfile actor,
    required List<String> accessibleProjectIds,
    required DateTime start,
    required DateTime end,
  });
}

class FirestoreCalendarRepository implements CalendarRepository {
  FirestoreCalendarRepository(this._firestore);
  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> get _projectTasks =>
      _firestore.collection('tasks');
  CollectionReference<Map<String, dynamic>> get _workerTaskViews =>
      _firestore.collection('worker_task_views');
  CollectionReference<Map<String, dynamic>> get _operationalTasks =>
      _firestore.collection('operational_tasks');

  @override
  Stream<List<CalendarItem>> watchItemsForRange({
    required UserProfile actor,
    required List<String> accessibleProjectIds,
    required DateTime start,
    required DateTime end,
  }) {
    if (actor.role == null || actor.role == UserRole.client) {
      return Stream.value(const []);
    }
    final taskStreams = <Stream<List<CalendarItem>>>[];
    for (final field in ['scheduledStart', 'dueDate']) {
      taskStreams.addAll(
          _taskQueries(actor, accessibleProjectIds, field, start, end).map(
              (query) => query.snapshots().map((snapshot) => snapshot.docs
                  .map(ProjectTask.fromFirestore)
                  // Tareas que el Admin ocultó a este rol.
                  .where((task) => task.visibleTo(actor.role?.value))
                  .map(CalendarItem.fromProjectTask)
                  .toList())));
    }
    for (final field in ['scheduledStart', 'dueDate']) {
      taskStreams.addAll(_operationalQueries(actor, field, start, end).map(
          (query) => query.snapshots().map((snapshot) => snapshot.docs
              .map(OperationalTask.fromFirestore)
              .map(CalendarItem.fromOperationalTask)
              .toList())));
    }
    return _combine(taskStreams).map((items) {
      final unique =
          {for (final item in items) item.id: item}.values.where((item) {
        final date = item.effectiveDate;
        return date != null && !date.isBefore(start) && date.isBefore(end);
      }).toList();
      unique.sort((a, b) {
        final aDate = a.effectiveDate!;
        final bDate = b.effectiveDate!;
        return aDate.compareTo(bDate);
      });
      return unique;
    });
  }

  List<Query<Map<String, dynamic>>> _taskQueries(UserProfile actor,
      List<String> projectIds, String dateField, DateTime start, DateTime end) {
    final scopes = _projectTaskScopes(actor, projectIds);
    return scopes
        .map((query) => query
            .where(dateField, isGreaterThanOrEqualTo: Timestamp.fromDate(start))
            .where(dateField, isLessThan: Timestamp.fromDate(end))
            .orderBy(dateField))
        .toList();
  }

  List<Query<Map<String, dynamic>>> _projectTaskScopes(
      UserProfile actor, List<String> projectIds) {
    switch (actor.role!) {
      case UserRole.admin:
        return [_projectTasks];
      case UserRole.worker:
        // Do not query /tasks and filter locally: rules intentionally deny
        // workers every internal task document, including their own.
        return [
          _workerTaskViews.where('workerId', isEqualTo: actor.uid)
        ];
      case UserRole.manager:
      case UserRole.supervisor:
        // Firestore supports at most ten values in whereIn.  Separate streams
        // keep access correct even for users responsible for many projects.
        return _chunks(projectIds, 10)
            .map((ids) => _projectTasks.where('projectId', whereIn: ids))
            .toList();
      case UserRole.client:
        return const [];
    }
  }

  List<Query<Map<String, dynamic>>> _operationalQueries(
      UserProfile actor, String dateField, DateTime start, DateTime end) {
    final scopes = <Query<Map<String, dynamic>>>[];
    if (actor.role == UserRole.admin) {
      scopes.add(_operationalTasks);
    } else {
      // A user can receive a task and assign it to someone else; merge both
      // live queries and de-duplicate by source ID.
      scopes.add(_operationalTasks.where('assignedTo', isEqualTo: actor.uid));
      scopes.add(_operationalTasks.where('assignedBy', isEqualTo: actor.uid));
    }
    return scopes
        .map((query) => query
            .where(dateField, isGreaterThanOrEqualTo: Timestamp.fromDate(start))
            .where(dateField, isLessThan: Timestamp.fromDate(end))
            .orderBy(dateField))
        .toList();
  }

  List<List<String>> _chunks(List<String> values, int size) {
    final unique = values.where((id) => id.isNotEmpty).toSet().toList();
    return [
      for (var index = 0; index < unique.length; index += size)
        unique.sublist(
            index, index + size > unique.length ? unique.length : index + size),
    ];
  }

  Stream<List<CalendarItem>> _combine(
      List<Stream<List<CalendarItem>>> streams) {
    if (streams.isEmpty) return Stream.value(const []);
    late final StreamController<List<CalendarItem>> controller;
    final values = List<List<CalendarItem>?>.filled(streams.length, null);
    final subscriptions = <StreamSubscription<List<CalendarItem>>>[];
    void emitIfReady() {
      if (values.any((value) => value == null)) return;
      controller.add(values.expand((value) => value!).toList());
    }

    controller = StreamController<List<CalendarItem>>(
      onListen: () {
        for (var index = 0; index < streams.length; index++) {
          final streamIndex = index;
          subscriptions.add(streams[index].listen(
            (value) {
              values[streamIndex] = value;
              emitIfReady();
            },
            onError: controller.addError,
          ));
        }
      },
      onCancel: () async {
        await Future.wait(
            subscriptions.map((subscription) => subscription.cancel()));
      },
    );
    return controller.stream;
  }
}

final calendarRepositoryProvider = Provider<CalendarRepository>(
    (_) => FirestoreCalendarRepository(FirebaseFirestore.instance));
