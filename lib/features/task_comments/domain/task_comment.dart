import 'package:cloud_firestore/cloud_firestore.dart';

import '../../users/domain/user_profile.dart';
import '../../projects/domain/project_task.dart';

enum TaskCommentType { question, comment, reply }

enum TaskCommentStatus { open, answered, escalated, closed }

extension TaskCommentTypeX on TaskCommentType {
  String get value => switch (this) {
        TaskCommentType.question => 'question',
        TaskCommentType.comment => 'comment',
        TaskCommentType.reply => 'reply',
      };

  String get label => switch (this) {
        TaskCommentType.question => 'Duda',
        TaskCommentType.comment => 'Comentario',
        TaskCommentType.reply => 'Respuesta',
      };

  static TaskCommentType fromValue(Object? value) => switch (value) {
        'question' => TaskCommentType.question,
        'comment' => TaskCommentType.comment,
        _ => TaskCommentType.reply,
      };
}

extension TaskCommentStatusX on TaskCommentStatus {
  String get value => name;

  String get label => switch (this) {
        TaskCommentStatus.open => 'Pendiente',
        TaskCommentStatus.answered => 'Respondido',
        TaskCommentStatus.escalated => 'Escalado',
        TaskCommentStatus.closed => 'Cerrado',
      };

  static TaskCommentStatus fromValue(Object? value) => switch (value) {
        'answered' => TaskCommentStatus.answered,
        'escalated' => TaskCommentStatus.escalated,
        'closed' => TaskCommentStatus.closed,
        _ => TaskCommentStatus.open,
      };
}

class TaskComment {
  const TaskComment({
    required this.id,
    required this.projectId,
    required this.taskId,
    required this.threadId,
    required this.authorId,
    required this.authorRole,
    required this.message,
    required this.targetRole,
    required this.type,
    required this.status,
    this.parentCommentId,
    this.createdAt,
    this.updatedAt,
  });

  final String id, projectId, taskId, threadId, authorId, message, targetRole;
  final String? parentCommentId;
  final UserRole authorRole;
  final TaskCommentType type;
  final TaskCommentStatus status;
  final Timestamp? createdAt, updatedAt;

  bool get isRoot => parentCommentId == null;

  factory TaskComment.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> document) {
    final data = document.data()!;
    return TaskComment(
      id: document.id,
      projectId: data['projectId'] as String? ?? '',
      taskId: data['taskId'] as String? ?? '',
      threadId: data['threadId'] as String? ?? document.id,
      parentCommentId: data['parentCommentId'] as String?,
      authorId: data['authorId'] as String? ?? '',
      authorRole: UserRoleX.fromValue(data['authorRole']) ?? UserRole.worker,
      message: data['message'] as String? ?? '',
      targetRole: data['targetRole'] as String? ?? 'supervisor',
      type: TaskCommentTypeX.fromValue(data['type']),
      status: TaskCommentStatusX.fromValue(data['status']),
      createdAt: data['createdAt'] as Timestamp?,
      updatedAt: data['updatedAt'] as Timestamp?,
    );
  }

  Map<String, dynamic> toFirestore() => {
        'projectId': projectId,
        'taskId': taskId,
        'threadId': threadId,
        'parentCommentId': parentCommentId,
        'authorId': authorId,
        'authorRole': authorRole.value,
        'message': message,
        'targetRole': targetRole,
        'type': type.value,
        'status': status.value,
      };
}

class TaskCommentThread {
  const TaskCommentThread({required this.root, this.replies = const []});

  final TaskComment root;
  final List<TaskComment> replies;
  List<TaskComment> get comments => [root, ...replies];
}

class TaskCommentValidation {
  static String? message(String value) {
    if (value.trim().isEmpty) return 'Escribe un mensaje.';
    if (value.trim().length > 2000) {
      return 'El mensaje no puede superar 2000 caracteres.';
    }
    return null;
  }

  static String? createThread({
    required UserProfile actor,
    required ProjectTask task,
    required bool isActiveProjectWorker,
    required TaskCommentType type,
    required String message,
  }) {
    final messageError = TaskCommentValidation.message(message);
    if (messageError != null) return messageError;
    if (!actor.isActive) return 'Tu usuario no está activo.';
    if (actor.role == UserRole.worker) {
      if (!isActiveProjectWorker || !task.assignedUserIds.contains(actor.uid)) {
        return 'No tienes permiso para comentar en esta tarea.';
      }
      if (type != TaskCommentType.question && type != TaskCommentType.comment) {
        return 'Selecciona una duda o comentario válido.';
      }
      return null;
    }
    if (actor.role == UserRole.supervisor || actor.role == UserRole.manager) {
      return type == TaskCommentType.reply
          ? 'Selecciona una duda o comentario válido.'
          : null;
    }
    return 'No tienes permiso para crear comentarios internos.';
  }

  static String? reply({
    required UserProfile actor,
    required TaskComment root,
    required bool mayParticipate,
    required String message,
  }) {
    final messageError = TaskCommentValidation.message(message);
    if (messageError != null) return messageError;
    if (root.status == TaskCommentStatus.closed) {
      return 'Este hilo está cerrado y no acepta nuevas respuestas.';
    }
    if (!actor.isActive || !mayParticipate) {
      return 'No tienes permiso para responder este hilo.';
    }
    return null;
  }
}
