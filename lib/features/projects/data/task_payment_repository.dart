import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../users/domain/user_profile.dart';
import '../domain/task_payment.dart';

/// Pagos a trabajadores por tarea (`task_payments`). Solo Admin los lee: las
/// reglas niegan la consulta a cualquier otro rol, así que no se consulta.
abstract interface class TaskPaymentRepository {
  Stream<TaskPayment?> watchForTask(String taskId, UserProfile actor);
  Stream<List<TaskPayment>> watchForProject(
      String projectId, UserProfile actor);
}

class FirestoreTaskPaymentRepository implements TaskPaymentRepository {
  FirestoreTaskPaymentRepository(this._firestore);
  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> get _payments =>
      _firestore.collection('task_payments');

  @override
  Stream<TaskPayment?> watchForTask(String taskId, UserProfile actor) {
    if (actor.role != UserRole.admin) return Stream.value(null);
    return _payments.doc(taskId).snapshots().map(
        (doc) => doc.exists ? TaskPayment.fromMap(doc.id, doc.data()!) : null);
  }

  @override
  Stream<List<TaskPayment>> watchForProject(
      String projectId, UserProfile actor) {
    if (actor.role != UserRole.admin) return Stream.value(const []);
    return _payments.where('projectId', isEqualTo: projectId).snapshots().map(
        (snapshot) => snapshot.docs
            .map((doc) => TaskPayment.fromMap(doc.id, doc.data()))
            .toList());
  }
}

final taskPaymentRepositoryProvider = Provider<TaskPaymentRepository>(
    (_) => FirestoreTaskPaymentRepository(FirebaseFirestore.instance));
