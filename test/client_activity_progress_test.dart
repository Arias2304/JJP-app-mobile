import 'package:flutter_test/flutter_test.dart';
import 'package:jjp_ingenieria/features/client/domain/client_activity_progress.dart';
import 'package:jjp_ingenieria/features/projects/domain/project_task.dart';
import 'package:jjp_ingenieria/features/task_comments/domain/task_comment.dart';
import 'package:jjp_ingenieria/features/users/domain/user_profile.dart';

ClientActivityProgress activity(
        String id, String objectiveId, int objOrder, int order, num progress) =>
    ClientActivityProgress(
        id: id,
        projectId: 'p1',
        objectiveId: objectiveId,
        objectiveTitle: 'Objetivo $objectiveId',
        objectiveOrder: objOrder,
        title: 'Actividad $id',
        order: order,
        progressPercentage: progress);

void main() {
  test('agrupa por objetivo y ordena actividades para el cliente', () {
    final groups = ClientActivityGrouping.group([
      activity('b', 'o2', 2, 1, 0),
      activity('a2', 'o1', 1, 2, 50),
      activity('a1', 'o1', 1, 1, 100),
    ]);
    expect(groups.map((g) => g.title), ['Objetivo o1', 'Objetivo o2']);
    expect(groups.first.activities.map((a) => a.id), ['a1', 'a2']);
    expect(groups.first.progress, 75);
  });

  test('avance general usa solo lo publicado al cliente, ponderado', () {
    final overall = ClientActivityGrouping.overallProgress(
      clientProgressByActivity: {'a1': 100, 'a2': 0},
      activities: [
        (id: 'a1', objectiveId: 'o1', weight: 25),
        (id: 'a2', objectiveId: 'o1', weight: 75),
      ],
      objectives: [(id: 'o1', weight: 100)],
    );
    expect(overall, 25);
  });

  test('actividad sin avance publicado cuenta como 0 %', () {
    final overall = ClientActivityGrouping.overallProgress(
      clientProgressByActivity: const {},
      activities: [(id: 'a1', objectiveId: 'o1', weight: null)],
      objectives: [(id: 'o1', weight: null)],
    );
    expect(overall, 0);
  });

  test('el gestor puede abrir dudas o comentarios, no respuestas sueltas', () {
    final manager = UserProfile(
        uid: 'm1',
        fullName: 'Gestor',
        email: 'm@test.com',
        role: UserRole.manager,
        isActive: true);
    final task = ProjectTask(
        id: 't1',
        projectId: 'p1',
        title: 'Tarea',
        description: 'D',
        assignedUserIds: const [],
        priority: TaskPriority.medium,
        status: TaskStatus.pending,
        dueDate: DateTime(2026, 12, 31),
        createdBy: 'admin');
    expect(
        TaskCommentValidation.createThread(
            actor: manager,
            task: task,
            isActiveProjectWorker: false,
            type: TaskCommentType.question,
            message: 'Hola'),
        isNull);
    expect(
        TaskCommentValidation.createThread(
            actor: manager,
            task: task,
            isActiveProjectWorker: false,
            type: TaskCommentType.reply,
            message: 'Hola'),
        isNotNull);
  });
}
