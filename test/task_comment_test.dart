import 'package:flutter_test/flutter_test.dart';
import 'package:jjp_ingenieria/features/projects/domain/project_task.dart';
import 'package:jjp_ingenieria/features/task_comments/domain/task_comment.dart';
import 'package:jjp_ingenieria/features/users/domain/user_profile.dart';

void main() {
  final worker = UserProfile(
      uid: 'worker-1',
      fullName: 'Trabajador',
      email: 'worker@test.com',
      role: UserRole.worker,
      isActive: true);
  final supervisor = UserProfile(
      uid: 'supervisor-1',
      fullName: 'Supervisor',
      email: 'supervisor@test.com',
      role: UserRole.supervisor,
      isActive: true);
  final client = UserProfile(
      uid: 'client-1',
      fullName: 'Cliente',
      email: 'client@test.com',
      role: UserRole.client,
      isActive: true);
  ProjectTask task({List<String> assigned = const ['worker-1']}) => ProjectTask(
      id: 'task-1',
      projectId: 'project-1',
      title: 'Tarea',
      description: 'DescripciÃ³n',
      assignedUserIds: assigned,
      priority: TaskPriority.medium,
      status: TaskStatus.pending,
      dueDate: DateTime(2026, 9, 30),
      createdBy: 'admin-1');
  TaskComment root({TaskCommentStatus status = TaskCommentStatus.open}) =>
      TaskComment(
          id: 'thread-1',
          projectId: 'project-1',
          taskId: 'task-1',
          threadId: 'thread-1',
          authorId: worker.uid,
          authorRole: UserRole.worker,
          message: 'Â¿Debo instalar primero la tuberÃ­a?',
          targetRole: 'supervisor',
          type: TaskCommentType.question,
          status: status);

  group('validaciÃ³n de comentarios internos', () {
    test('un worker asignado puede crear una duda para supervisor', () {
      expect(
          TaskCommentValidation.createThread(
              actor: worker,
              task: task(),
              isActiveProjectWorker: true,
              type: TaskCommentType.question,
              message: 'Necesito una aclaraciÃ³n.'),
          isNull);
    });
    test('un worker no asignado o inactivo en la obra no puede crear una duda',
        () {
      expect(
          TaskCommentValidation.createThread(
              actor: worker,
              task: task(assigned: const []),
              isActiveProjectWorker: true,
              type: TaskCommentType.question,
              message: 'Consulta.'),
          isNotNull);
      expect(
          TaskCommentValidation.createThread(
              actor: worker,
              task: task(),
              isActiveProjectWorker: false,
              type: TaskCommentType.question,
              message: 'Consulta.'),
          isNotNull);
    });
    test('un cliente no puede crear comentarios internos', () {
      expect(
          TaskCommentValidation.createThread(
              actor: client,
              task: task(),
              isActiveProjectWorker: false,
              type: TaskCommentType.question,
              message: 'Consulta.'),
          isNotNull);
    });
    test('solo duda o comentario pueden abrir un hilo', () {
      expect(
          TaskCommentValidation.createThread(
              actor: worker,
              task: task(),
              isActiveProjectWorker: true,
              type: TaskCommentType.reply,
              message: 'Consulta.'),
          isNotNull);
    });
    test('un mensaje vacÃ­o o superior al lÃ­mite falla', () {
      expect(TaskCommentValidation.message('  '), isNotNull);
      expect(TaskCommentValidation.message('a' * 2001), isNotNull);
    });
    test('el supervisor puede crear un hilo para el administrador', () {
      expect(
          TaskCommentValidation.createThread(
              actor: supervisor,
              task: task(),
              isActiveProjectWorker: false,
              type: TaskCommentType.comment,
              message: 'Falta una especificaciÃ³n.'),
          isNull);
    });
  });

  group('hilos de comentarios', () {
    test('una respuesta conserva threadId y parentCommentId', () {
      final reply = TaskComment(
          id: 'reply-1',
          projectId: root().projectId,
          taskId: root().taskId,
          threadId: root().threadId,
          parentCommentId: root().id,
          authorId: supervisor.uid,
          authorRole: UserRole.supervisor,
          message: 'Instala primero la tuberÃ­a.',
          targetRole: 'worker',
          type: TaskCommentType.reply,
          status: TaskCommentStatus.answered);
      expect(reply.threadId, root().threadId);
      expect(reply.parentCommentId, root().id);
    });
    test('un hilo cerrado no acepta respuestas', () {
      expect(
          TaskCommentValidation.reply(
              actor: worker,
              root: root(status: TaskCommentStatus.closed),
              mayParticipate: true,
              message: 'Nueva respuesta.'),
          isNotNull);
    });
    test('el autor worker puede responder su propio hilo abierto', () {
      expect(
          TaskCommentValidation.reply(
              actor: worker,
              root: root(),
              mayParticipate: true,
              message: 'Gracias.'),
          isNull);
    });
    test('un worker no participante no puede responder', () {
      expect(
          TaskCommentValidation.reply(
              actor: worker,
              root: root(),
              mayParticipate: false,
              message: 'Consulta.'),
          isNotNull);
    });
    test('los valores de estado se serializan correctamente', () {
      expect(TaskCommentStatus.open.value, 'open');
      expect(TaskCommentStatus.answered.value, 'answered');
      expect(TaskCommentStatus.escalated.value, 'escalated');
      expect(TaskCommentStatus.closed.value, 'closed');
    });
    test('el modelo agrupa el raÃ­z y respuestas en orden cronolÃ³gico', () {
      final thread = TaskCommentThread(root: root(), replies: [
        TaskComment(
            id: 'reply-1',
            projectId: 'project-1',
            taskId: 'task-1',
            threadId: 'thread-1',
            parentCommentId: 'thread-1',
            authorId: supervisor.uid,
            authorRole: UserRole.supervisor,
            message: 'Respuesta.',
            targetRole: 'worker',
            type: TaskCommentType.reply,
            status: TaskCommentStatus.answered),
      ]);
      expect(thread.comments.map((comment) => comment.id),
          ['thread-1', 'reply-1']);
    });
  });
}
