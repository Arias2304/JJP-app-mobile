// ignore_for_file: curly_braces_in_flow_control_structures

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../project_timeline/data/project_timeline_repository.dart';
import '../../project_timeline/domain/project_timeline_event.dart';
import '../../projects/domain/project.dart';
import '../../projects/domain/project_activity.dart';
import '../../projects/domain/project_objective.dart';
import '../../projects/domain/project_progress.dart';
import '../../projects/domain/project_task.dart';
import '../../projects/domain/task_objective.dart' show TaskObjectiveStatus;
import '../../users/domain/user_profile.dart';
import '../domain/project_quote.dart';

abstract interface class ProjectQuoteRepository {
  Stream<ProjectQuote?> watchQuote(String projectId);

  /// Crea un objetivo para la cotización, una actividad por capítulo y una
  /// tarea (sin trabajadores) por ítem marcado, con pesos proporcionales al
  /// valor, y guarda la cotización como referencia. Solo Admin, y una sola
  /// vez por obra.
  Future<void> importQuote(
      {required Project project,
      required ProjectQuote quote,
      required int existingObjectiveCount,
      required UserProfile actor});
}

class FirestoreProjectQuoteRepository implements ProjectQuoteRepository {
  FirestoreProjectQuoteRepository(this._firestore);
  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> get _quotes =>
      _firestore.collection('project_quotes');
  CollectionReference<Map<String, dynamic>> get _objectives =>
      _firestore.collection('project_objectives');
  CollectionReference<Map<String, dynamic>> get _activities =>
      _firestore.collection('project_activities');
  CollectionReference<Map<String, dynamic>> get _tasks =>
      _firestore.collection('tasks');
  CollectionReference<Map<String, dynamic>> get _projects =>
      _firestore.collection('projects');
  CollectionReference<Map<String, dynamic>> get _financials =>
      _firestore.collection('project_financials');
  ProjectTimelineRepository get _timeline =>
      FirestoreProjectTimelineRepository(_firestore);

  @override
  Stream<ProjectQuote?> watchQuote(String projectId) => _quotes
      .doc(projectId)
      .snapshots()
      .map((doc) => doc.exists ? ProjectQuote.fromFirestore(doc) : null);

  @override
  Future<void> importQuote(
      {required Project project,
      required ProjectQuote quote,
      required int existingObjectiveCount,
      required UserProfile actor}) async {
    if (actor.role != UserRole.admin)
      throw StateError('Solo el administrador puede importar la cotización.');
    if (project.isDeleted)
      throw StateError('No puedes importar una cotización en una obra eliminada.');
    final chapters = quote.includedChapters;
    if (chapters.isEmpty)
      throw ArgumentError('Selecciona al menos un ítem para importar.');
    if (chapters.any((c) => c.title.trim().isEmpty) ||
        chapters.any((c) => c.includedItems.any((i) => i.description.trim().isEmpty)))
      throw ArgumentError('Los capítulos e ítems deben tener nombre.');
    if (chapters.any((c) => c.includedItems
        .any((i) => i.quantity < 0 || i.unitPrice < 0)))
      throw ArgumentError('Cantidades y valores no pueden ser negativos.');
    final weightError = quote.validateWeights();
    if (weightError != null) throw ArgumentError(weightError);
    final itemCount = quote.includedItemCount;
    // Una transacción admite 500 escrituras: objetivo + actividades + tareas
    // + cotización + finanzas + obra.
    if (chapters.length + itemCount + 4 > 450)
      throw ArgumentError('La cotización tiene demasiados ítems para importarla de una vez.');

    final objectiveRef = _objectives.doc();
    final activityWeights = quote.chapterWeights;
    final savedChapters = <QuoteChapter>[];
    await _firestore.runTransaction((transaction) async {
      final projectDoc = await transaction.get(_projects.doc(project.id));
      final existing = await transaction.get(_quotes.doc(project.id));
      final financials = await transaction.get(_financials.doc(project.id));
      if (!projectDoc.exists) throw StateError('La obra ya no existe.');
      if (existing.exists)
        throw StateError('Esta obra ya tiene una cotización importada.');
      savedChapters.clear();

      // Un solo objetivo agrupa la cotización: cada capítulo es una actividad
      // y cada ítem una tarea, que es lo que se asigna y se reporta.
      transaction.set(objectiveRef, {
        ...ProjectObjective(
          id: objectiveRef.id,
          projectId: project.id,
          title: 'Cotización ${quote.label}'.trim(),
          description: 'Objetivo creado al importar la cotización '
              '${quote.label}. Cada capítulo es una actividad y cada ítem una tarea.',
          order: existingObjectiveCount + 1,
          status: TaskObjectiveStatus.pending,
          weight: 100,
          createdBy: actor.uid,
        ).toFirestore(),
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      for (var c = 0; c < chapters.length; c++) {
        final chapter = chapters[c];
        final activityRef = _activities.doc();
        transaction.set(activityRef, {
          ...ProjectActivity(
            id: activityRef.id,
            projectId: project.id,
            objectiveId: objectiveRef.id,
            title: chapter.title.trim(),
            description: 'Capítulo importado de la cotización ${quote.label}.',
            order: c + 1,
            status: TaskObjectiveStatus.pending,
            weight: activityWeights[c],
            createdBy: actor.uid,
          ).toFirestore(),
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
        final items = chapter.includedItems;
        final weights = chapter.itemWeights;
        final savedItems = <QuoteItem>[];
        for (var i = 0; i < items.length; i++) {
          final item = items[i];
          final taskRef = _tasks.doc();
          // Sin trabajadores ni horario: se asignan después. La fecha límite
          // inicial es la entrega estimada de la obra.
          transaction.set(taskRef, {
            'projectId': project.id,
            'objectiveId': objectiveRef.id,
            'activityId': activityRef.id,
            'title': item.description.trim(),
            // Supervisores leen las tareas: aquí nunca van valores en pesos.
            // El dinero queda solo en project_quotes.
            'description': _taskDescription(item, chapter),
            'assignedUserIds': const <String>[],
            'priority': TaskPriority.medium.value,
            'status': TaskStatus.pending.value,
            'dueDate': Timestamp.fromDate(project.estimatedEndDate),
            'scheduledStart': null,
            'scheduledEnd': null,
            'completedAt': null,
            'completedBy': null,
            'progressPercentage': 0,
            'weight': weights[i],
            'objectivesCount': 0,
            'createdBy': actor.uid,
            'createdAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          });
          savedItems.add(item.copyWith(taskId: taskRef.id));
        }
        savedChapters.add(
            chapter.copyWith(items: savedItems, activityId: activityRef.id));
      }
      transaction.set(_quotes.doc(project.id), {
        ...quote.copyWith(chapters: savedChapters).toFirestore(project.id),
        'importedBy': actor.uid,
        'importedAt': FieldValue.serverTimestamp(),
      });
      final data = projectDoc.data()!;
      final total = (data['totalTasks'] as int? ?? 0) + itemCount;
      final completed = data['completedTasks'] as int? ?? 0;
      transaction.update(_projects.doc(project.id), {
        'totalTasks': total,
        'progressPercentage':
            ProjectProgress.percentage(completed: completed, total: total),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      // La cotización es la del cliente: su total queda como presupuesto del
      // cliente en la información financiera (el interno no se toca).
      final clientBudget = quote.clientBudgetAmount;
      if (financials.exists) {
        transaction.update(_financials.doc(project.id), {
          'clientBudgetAmount': clientBudget,
          'updatedBy': actor.uid,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      } else {
        transaction.set(_financials.doc(project.id), {
          'projectId': project.id,
          'internalBudgetAmount': null,
          'clientBudgetAmount': clientBudget,
          'currency': 'COP',
          'createdBy': actor.uid,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedBy': actor.uid,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    });
    // Cotización interna opcional por ítem → valor interno de su tarea. Va
    // aparte porque la regla de task_payments lee la tarea ya creada.
    final internal = [
      for (final chapter in savedChapters)
        for (final item in chapter.items)
          if (item.internalValue != null && item.taskId != null) (chapter, item)
    ];
    if (internal.isNotEmpty) {
      final batch = _firestore.batch();
      for (final (chapter, item) in internal) {
        batch.set(_firestore.collection('task_payments').doc(item.taskId), {
          'projectId': project.id,
          'taskId': item.taskId,
          'activityId': chapter.activityId,
          'workerPayAmount': item.internalValue,
          'updatedBy': actor.uid,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
      await batch.commit();
    }
    await _timeline.recordEvent(
        ProjectTimelineEventDraft(
          projectId: project.id,
          type: ProjectTimelineEventType.projectUpdated,
          title: 'Cotización importada',
          description: '${actor.fullName} importó la cotización '
              '${quote.label}: ${chapters.length} actividades y '
              '$itemCount tareas.',
          entityType: TimelineEntityType.project,
          entityId: project.id,
          idempotencyKey: 'quote_imported_${project.id}',
        ),
        actor);
  }

  static String _taskDescription(QuoteItem item, QuoteChapter chapter) {
    final quantity = item.quantity == item.quantity.roundToDouble()
        ? item.quantity.toInt().toString()
        : item.quantity.toString().replaceAll('.', ',');
    final parts = <String>[
      if (item.quantity > 0) 'Cantidad cotizada: $quantity ${item.unit}'.trim(),
      if (item.observation.isNotEmpty) item.observation,
    ];
    // La regla de tareas exige descripción.
    return parts.isEmpty
        ? 'Ítem de ${chapter.title.trim()} en la cotización.'
        : parts.join(' · ');
  }
}

final projectQuoteRepositoryProvider = Provider<ProjectQuoteRepository>(
    (_) => FirestoreProjectQuoteRepository(FirebaseFirestore.instance));
