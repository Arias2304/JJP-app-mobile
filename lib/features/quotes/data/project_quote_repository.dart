// ignore_for_file: curly_braces_in_flow_control_structures

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../project_timeline/data/project_timeline_repository.dart';
import '../../project_timeline/domain/project_timeline_event.dart';
import '../../projects/domain/project.dart';
import '../../projects/domain/project_activity.dart';
import '../../projects/domain/project_objective.dart';
import '../../projects/domain/task_objective.dart' show TaskObjectiveStatus;
import '../../users/domain/user_profile.dart';
import '../domain/project_quote.dart';

abstract interface class ProjectQuoteRepository {
  Stream<ProjectQuote?> watchQuote(String projectId);

  /// Crea un objetivo por capítulo y una actividad por ítem marcado, con
  /// pesos proporcionales al valor, y guarda la cotización como referencia.
  /// Solo Admin, y una sola vez por obra.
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
    // Un batch admite 500 escrituras: objetivos + actividades + cotización +
    // finanzas.
    if (chapters.length + itemCount + 1 > 450)
      throw ArgumentError('La cotización tiene demasiados ítems para importarla de una vez.');
    final existing = await _quotes.doc(project.id).get();
    if (existing.exists)
      throw StateError('Esta obra ya tiene una cotización importada.');
    final financials = await _financials.doc(project.id).get();

    final batch = _firestore.batch();
    final objectiveWeights = quote.chapterWeights;
    final savedChapters = <QuoteChapter>[];
    for (var c = 0; c < chapters.length; c++) {
      final chapter = chapters[c];
      final objectiveRef = _objectives.doc();
      batch.set(objectiveRef, {
        ...ProjectObjective(
          id: objectiveRef.id,
          projectId: project.id,
          title: chapter.title.trim(),
          description: 'Capítulo importado de la cotización '
              '${quote.planLabel.isEmpty ? quote.sheetName : quote.planLabel}.',
          order: existingObjectiveCount + c + 1,
          status: TaskObjectiveStatus.pending,
          weight: objectiveWeights[c],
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
        final activityRef = _activities.doc();
        batch.set(activityRef, {
          ...ProjectActivity(
            id: activityRef.id,
            projectId: project.id,
            objectiveId: objectiveRef.id,
            title: item.description.trim(),
            // Supervisores leen las actividades: aquí nunca van valores en
            // pesos. El dinero queda solo en project_quotes.
            description: _activityDescription(item),
            order: i + 1,
            status: TaskObjectiveStatus.pending,
            weight: weights[i],
            createdBy: actor.uid,
          ).toFirestore(),
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
        savedItems.add(item.copyWith(activityId: activityRef.id));
      }
      savedChapters.add(
          chapter.copyWith(items: savedItems, objectiveId: objectiveRef.id));
    }
    batch.set(_quotes.doc(project.id), {
      ...quote.copyWith(chapters: savedChapters).toFirestore(project.id),
      'importedBy': actor.uid,
      'importedAt': FieldValue.serverTimestamp(),
    });
    // La cotización es la del cliente: su total queda como presupuesto del
    // cliente en la información financiera (el interno no se toca).
    final clientBudget = quote.clientBudgetAmount;
    if (financials.exists) {
      batch.update(_financials.doc(project.id), {
        'clientBudgetAmount': clientBudget,
        'updatedBy': actor.uid,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } else {
      batch.set(_financials.doc(project.id), {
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
    await batch.commit();
    await _timeline.recordEvent(
        ProjectTimelineEventDraft(
          projectId: project.id,
          type: ProjectTimelineEventType.projectUpdated,
          title: 'Cotización importada',
          description: '${actor.fullName} importó la cotización '
              '${quote.planLabel.isEmpty ? quote.sheetName : quote.planLabel}: '
              '${chapters.length} objetivos y $itemCount actividades.',
          entityType: TimelineEntityType.project,
          entityId: project.id,
          idempotencyKey: 'quote_imported_${project.id}',
        ),
        actor);
  }

  static String _activityDescription(QuoteItem item) {
    final quantity = item.quantity == item.quantity.roundToDouble()
        ? item.quantity.toInt().toString()
        : item.quantity.toString().replaceAll('.', ',');
    final parts = <String>[
      if (item.quantity > 0) 'Cantidad cotizada: $quantity ${item.unit}'.trim(),
      if (item.observation.isNotEmpty) item.observation,
    ];
    return parts.join(' · ');
  }
}

final projectQuoteRepositoryProvider = Provider<ProjectQuoteRepository>(
    (_) => FirestoreProjectQuoteRepository(FirebaseFirestore.instance));
