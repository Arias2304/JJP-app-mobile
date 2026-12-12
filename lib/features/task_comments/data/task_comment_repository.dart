import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../projects/domain/project_task.dart';
import '../../users/domain/user_profile.dart';
import '../domain/task_comment.dart';

abstract interface class TaskCommentRepository {
  Stream<List<TaskComment>> watchThreadsByTask(
      String taskId, String projectId, UserProfile actor);
  Stream<List<TaskComment>> watchThreadComments(
      String threadId, String projectId);
  Future<void> createThread({
    required ProjectTask task,
    required UserProfile actor,
    required TaskCommentType type,
    required String message,
  });
  Future<void> replyToThread({
    required TaskComment root,
    required UserProfile actor,
    required String message,
  });
  Future<void> escalateThread({
    required TaskComment root,
    required UserProfile actor,
  });
  Future<void> closeThread({
    required TaskComment root,
    required UserProfile actor,
  });
}

class FirestoreTaskCommentRepository implements TaskCommentRepository {
  FirestoreTaskCommentRepository(this._firestore);
  final FirebaseFirestore _firestore;
  CollectionReference<Map<String, dynamic>> get _comments =>
      _firestore.collection('task_comments');
  CollectionReference<Map<String, dynamic>> get _tasks =>
      _firestore.collection('tasks');
  CollectionReference<Map<String, dynamic>> get _projects =>
      _firestore.collection('projects');
  CollectionReference<Map<String, dynamic>> get _members =>
      _firestore.collection('project_members');
  CollectionReference<Map<String, dynamic>> get _activity =>
      _firestore.collection('task_activity_events');

  Map<String, dynamic> _activityEntry({
    required String projectId,
    required String taskId,
    required UserProfile actor,
    required String kind,
    required String message,
    String? threadId,
  }) =>
      {
        'projectId': projectId,
        'taskId': taskId,
        'kind': kind,
        'actorId': actor.uid,
        'actorName': actor.fullName,
        'actorRole': actor.role!.label,
        'message': message,
        'threadId': threadId,
        'photos': const [],
        'createdAt': FieldValue.serverTimestamp(),
      };

  @override
  Stream<List<TaskComment>> watchThreadsByTask(
      String taskId, String projectId, UserProfile actor) {
    Query<Map<String, dynamic>> query = _comments
        .where('projectId', isEqualTo: projectId)
        .where('taskId', isEqualTo: taskId)
        .where('parentCommentId', isNull: true);
    if (actor.role == UserRole.worker) {
      query = query.where('authorId', isEqualTo: actor.uid);
    }
    return query.orderBy('createdAt', descending: true).snapshots().map(
        (snapshot) => snapshot.docs.map(TaskComment.fromFirestore).toList());
  }

  @override
  Stream<List<TaskComment>> watchThreadComments(
          String threadId, String projectId) =>
      _comments
          .where('projectId', isEqualTo: projectId)
          .where('threadId', isEqualTo: threadId)
          .orderBy('createdAt')
          .snapshots()
          .map((snapshot) =>
              snapshot.docs.map(TaskComment.fromFirestore).toList());

  Future<bool> _isActiveWorker(String projectId, String uid) async {
    final member = await _members.doc('${projectId}_$uid').get();
    return member.exists &&
        member.data()?['isActive'] == true &&
        member.data()?['projectRole'] == 'worker';
  }

  /// Supervisor principal (obras antiguas) o en la lista de supervisores.
  static bool _supervises(Map<String, dynamic> project, String uid) =>
      project['supervisorId'] == uid ||
      (project['supervisorIds'] as List? ?? const []).contains(uid);

  /// Gestor principal (obras antiguas) o en la lista de gestores.
  static bool _manages(Map<String, dynamic> project, String uid) =>
      project['managerId'] == uid ||
      (project['managerIds'] as List? ?? const []).contains(uid);

  Future<bool> _mayParticipate(TaskComment root, UserProfile actor) async {
    if (!actor.isActive || actor.role == UserRole.client) return false;
    if (actor.role == UserRole.admin) return true;
    if (actor.role == UserRole.supervisor) {
      final project = await _projects.doc(root.projectId).get();
      return project.exists && _supervises(project.data()!, actor.uid);
    }
    if (actor.role == UserRole.manager) {
      final project = await _projects.doc(root.projectId).get();
      return project.exists && _manages(project.data()!, actor.uid);
    }
    return actor.role == UserRole.worker &&
        root.authorId == actor.uid &&
        await _isActiveWorker(root.projectId, actor.uid);
  }

  @override
  Future<void> createThread({
    required ProjectTask task,
    required UserProfile actor,
    required TaskCommentType type,
    required String message,
  }) async {
    if (actor.role == UserRole.supervisor) {
      final project = await _projects.doc(task.projectId).get();
      if (!project.exists || !_supervises(project.data()!, actor.uid)) {
        throw StateError('No tienes permiso para comentar en esta obra.');
      }
    }
    if (actor.role == UserRole.manager) {
      final project = await _projects.doc(task.projectId).get();
      if (!project.exists || !_manages(project.data()!, actor.uid)) {
        throw StateError('No tienes permiso para comentar en esta obra.');
      }
    }
    final activeWorker = actor.role == UserRole.worker
        ? await _isActiveWorker(task.projectId, actor.uid)
        : false;
    final error = TaskCommentValidation.createThread(
      actor: actor,
      task: task,
      isActiveProjectWorker: activeWorker,
      type: type,
      message: message,
    );
    if (error != null) throw ArgumentError(error);
    final currentTask = await _tasks.doc(task.id).get();
    if (!currentTask.exists ||
        currentTask.data()?['projectId'] != task.projectId) {
      throw StateError('La tarea ya no está disponible.');
    }
    final reference = _comments.doc();
    final targetRole = actor.role == UserRole.worker ? 'supervisor' : 'admin';
    final comment = TaskComment(
      id: reference.id,
      projectId: task.projectId,
      taskId: task.id,
      threadId: reference.id,
      parentCommentId: null,
      authorId: actor.uid,
      authorRole: actor.role!,
      message: message.trim(),
      targetRole: targetRole,
      type: type,
      status: TaskCommentStatus.open,
    );
    final batch = _firestore.batch();
    batch.set(reference, {
      ...comment.toFirestore(),
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    batch.set(
        _activity.doc(),
        _activityEntry(
            projectId: task.projectId,
            taskId: task.id,
            actor: actor,
            kind: type.value,
            message: comment.message,
            threadId: comment.threadId));
    await batch.commit();
  }

  String _replyTarget(TaskComment root, UserRole role) => switch (role) {
        UserRole.worker => 'supervisor',
        UserRole.supervisor =>
          root.authorRole == UserRole.worker ? 'worker' : 'admin',
        UserRole.manager => switch (root.authorRole) {
            UserRole.worker => 'worker',
            UserRole.supervisor => 'supervisor',
            _ => 'admin',
          },
        UserRole.admin =>
          root.authorRole == UserRole.supervisor ? 'supervisor' : 'worker',
        UserRole.client =>
          throw StateError('El cliente no participa en comentarios internos.'),
      };

  @override
  Future<void> replyToThread({
    required TaskComment root,
    required UserProfile actor,
    required String message,
  }) async {
    final mayParticipate = await _mayParticipate(root, actor);
    final error = TaskCommentValidation.reply(
        actor: actor,
        root: root,
        mayParticipate: mayParticipate,
        message: message);
    if (error != null) throw ArgumentError(error);
    await _firestore.runTransaction((transaction) async {
      final rootDoc = await transaction.get(_comments.doc(root.id));
      if (!rootDoc.exists) throw StateError('El hilo ya no existe.');
      final currentRoot = TaskComment.fromFirestore(rootDoc);
      if (!currentRoot.isRoot ||
          currentRoot.status == TaskCommentStatus.closed) {
        throw StateError(
            'Este hilo está cerrado y no acepta nuevas respuestas.');
      }
      final reply = TaskComment(
        id: _comments.doc().id,
        projectId: currentRoot.projectId,
        taskId: currentRoot.taskId,
        threadId: currentRoot.threadId,
        parentCommentId: currentRoot.id,
        authorId: actor.uid,
        authorRole: actor.role!,
        message: message.trim(),
        targetRole: _replyTarget(currentRoot, actor.role!),
        type: TaskCommentType.reply,
        status: actor.role == UserRole.admin
            ? TaskCommentStatus.answered
            : currentRoot.status,
      );
      transaction.set(_comments.doc(reply.id), {
        ...reply.toFirestore(),
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      transaction.set(
          _activity.doc(),
          _activityEntry(
              projectId: currentRoot.projectId,
              taskId: currentRoot.taskId,
              actor: actor,
              kind: 'reply',
              message: reply.message,
              threadId: reply.threadId));
      if ((currentRoot.targetRole == 'supervisor' &&
              actor.role == UserRole.supervisor) ||
          actor.role == UserRole.admin) {
        transaction.update(rootDoc.reference, {
          'status': TaskCommentStatus.answered.value,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    });
  }

  @override
  Future<void> escalateThread({
    required TaskComment root,
    required UserProfile actor,
  }) async {
    if (actor.role != UserRole.supervisor ||
        !await _mayParticipate(root, actor)) {
      throw StateError('No tienes permiso para escalar este hilo.');
    }
    if (root.status == TaskCommentStatus.closed ||
        root.targetRole != 'supervisor') {
      throw StateError('Este hilo no se puede escalar.');
    }
    await _firestore.runTransaction((transaction) async {
      final rootDoc = await transaction.get(_comments.doc(root.id));
      if (!rootDoc.exists) throw StateError('El hilo ya no existe.');
      final current = TaskComment.fromFirestore(rootDoc);
      if (current.status == TaskCommentStatus.closed ||
          current.targetRole != 'supervisor') {
        throw StateError('Este hilo no se puede escalar.');
      }
      final event = TaskComment(
        id: _comments.doc().id,
        projectId: current.projectId,
        taskId: current.taskId,
        threadId: current.threadId,
        parentCommentId: current.id,
        authorId: actor.uid,
        authorRole: UserRole.supervisor,
        message: 'Hilo escalado al administrador.',
        targetRole: 'admin',
        type: TaskCommentType.comment,
        status: TaskCommentStatus.escalated,
      );
      transaction.update(rootDoc.reference, {
        'targetRole': 'admin',
        'status': TaskCommentStatus.escalated.value,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      transaction.set(_comments.doc(event.id), {
        ...event.toFirestore(),
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      transaction.set(
          _activity.doc(),
          _activityEntry(
              projectId: current.projectId,
              taskId: current.taskId,
              actor: actor,
              kind: 'escalated',
              message: event.message,
              threadId: event.threadId));
    });
  }

  @override
  Future<void> closeThread({
    required TaskComment root,
    required UserProfile actor,
  }) async {
    if ((actor.role != UserRole.supervisor && actor.role != UserRole.admin) ||
        !await _mayParticipate(root, actor)) {
      throw StateError('No tienes permiso para cerrar este hilo.');
    }
    if (root.status == TaskCommentStatus.closed) return;
    await _comments.doc(root.id).update({
      'status': TaskCommentStatus.closed.value,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }
}

final taskCommentRepositoryProvider = Provider<TaskCommentRepository>(
    (_) => FirestoreTaskCommentRepository(FirebaseFirestore.instance));
