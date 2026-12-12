import 'package:cloud_firestore/cloud_firestore.dart';

import '../../projects/domain/task_payment.dart';
import 'quote_weights.dart';

/// Ítem de una cotización. En la obra se convierte en una tarea de la
/// actividad de su capítulo.
class QuoteItem {
  const QuoteItem({
    required this.description,
    required this.quantity,
    required this.unit,
    required this.unitPrice,
    this.observation = '',
    this.included = true,
    this.activityId,
    this.taskId,
    this.weight,
    this.internalValue,
  });

  final String description, unit, observation;
  final num quantity, unitPrice;

  /// Peso manual de la tarea dentro de su actividad (%). Null: se reparte
  /// automáticamente según el valor.
  final num? weight;

  /// Cotización interna opcional del ítem: lo que realmente le cuesta la
  /// tarea a JJP (solo Admin). No se guarda en project_quotes (que el Gestor
  /// lee): al importar se vuelve el valor interno de la tarea en
  /// task_payments, que solo lee el Admin.
  final num? internalValue;

  /// Si se importa a la obra. Los ítems con cantidad 0 o vacía (opciones no
  /// contratadas) llegan desmarcados, salvo que tengan observación
  /// (por ejemplo "OBSEQUIO").
  final bool included;

  /// Tarea creada para el ítem al importar.
  final String? taskId;

  /// Solo en cotizaciones importadas antes del 2026-12-12, cuando cada ítem
  /// era una actividad (sin tarea).
  final String? activityId;

  /// Lo pagado a trabajadores por este ítem: el pago de su tarea o, en
  /// cotizaciones antiguas, los de las tareas de su actividad.
  num workerPay(Iterable<TaskPayment> payments) => taskId != null
      ? payments
          .where((payment) => payment.taskId == taskId)
          .fold<num>(0, (total, payment) => total + payment.amount)
      : InternalQuoteLine.payFor(activityId, payments);

  num get value => (quantity * unitPrice).round();

  QuoteItem copyWith(
          {String? description,
          num? quantity,
          String? unit,
          num? unitPrice,
          String? observation,
          bool? included,
          String? activityId,
          String? taskId,
          num? Function()? weight,
          num? Function()? internalValue}) =>
      QuoteItem(
          description: description ?? this.description,
          quantity: quantity ?? this.quantity,
          unit: unit ?? this.unit,
          unitPrice: unitPrice ?? this.unitPrice,
          observation: observation ?? this.observation,
          included: included ?? this.included,
          activityId: activityId ?? this.activityId,
          taskId: taskId ?? this.taskId,
          weight: weight == null ? this.weight : weight(),
          internalValue:
              internalValue == null ? this.internalValue : internalValue());

  Map<String, dynamic> toMap() => {
        'description': description,
        'quantity': quantity,
        'unit': unit,
        'unitPrice': unitPrice,
        'value': value,
        'observation': observation,
        if (activityId != null) 'activityId': activityId,
        if (taskId != null) 'taskId': taskId,
        if (weight != null) 'weight': weight,
      };

  factory QuoteItem.fromMap(Map<String, dynamic> data) => QuoteItem(
        description: data['description'] as String? ?? '',
        quantity: data['quantity'] as num? ?? 0,
        unit: data['unit'] as String? ?? '',
        unitPrice: data['unitPrice'] as num? ?? 0,
        observation: data['observation'] as String? ?? '',
        activityId: data['activityId'] as String?,
        taskId: data['taskId'] as String?,
        weight: data['weight'] as num?,
      );
}

/// Capítulo de la cotización (OBRA CIVIL, CARPINTERÍA...). En la obra se
/// convierte en una actividad del objetivo de la cotización.
class QuoteChapter {
  const QuoteChapter(
      {required this.title,
      required this.items,
      this.activityId,
      this.objectiveId,
      this.weight});

  final String title;
  final List<QuoteItem> items;

  /// Actividad creada para el capítulo al importar.
  final String? activityId;

  /// Solo en cotizaciones importadas antes del 2026-12-12, cuando cada
  /// capítulo era un objetivo.
  final String? objectiveId;

  /// Lo pagado a trabajadores en el capítulo: las tareas de su actividad
  /// (también las creadas a mano) o, en cotizaciones antiguas, sus ítems.
  num workerPay(Iterable<TaskPayment> payments) => activityId != null
      ? InternalQuoteLine.payFor(activityId, payments)
      : items.fold<num>(0, (total, item) => total + item.workerPay(payments));

  /// Peso manual de la actividad en la obra (%). Null: automático por valor.
  final num? weight;

  List<QuoteItem> get includedItems =>
      items.where((item) => item.included).toList();
  num get subtotal =>
      includedItems.fold<num>(0, (total, item) => total + item.value);

  QuoteChapter copyWith(
          {String? title,
          List<QuoteItem>? items,
          String? activityId,
          num? Function()? weight}) =>
      QuoteChapter(
          title: title ?? this.title,
          items: items ?? this.items,
          activityId: activityId ?? this.activityId,
          objectiveId: objectiveId,
          weight: weight == null ? this.weight : weight());

  /// Pesos de los ítems marcados, en su orden: los manuales se respetan y el
  /// resto se reparte por valor.
  List<num> get itemWeights => QuoteWeights.resolve(
      includedItems.map((item) => item.value).toList(),
      includedItems.map((item) => item.weight).toList());

  Map<String, dynamic> toMap() => {
        'title': title,
        'subtotal': subtotal,
        if (weight != null) 'weight': weight,
        if (activityId != null) 'activityId': activityId,
        if (objectiveId != null) 'objectiveId': objectiveId,
        'items': includedItems.map((item) => item.toMap()).toList(),
      };

  factory QuoteChapter.fromMap(Map<String, dynamic> data) => QuoteChapter(
        title: data['title'] as String? ?? '',
        activityId: data['activityId'] as String?,
        objectiveId: data['objectiveId'] as String?,
        items: (data['items'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => QuoteItem.fromMap(Map<String, dynamic>.from(item)))
            .toList(),
      );
}

/// Recargo del pie de la cotización: "A (10%)", "IVA 19%", etc.
class QuoteCharge {
  const QuoteCharge({required this.label, required this.amount});
  final String label;
  final num amount;

  Map<String, dynamic> toMap() => {'label': label, 'amount': amount};
  factory QuoteCharge.fromMap(Map<String, dynamic> data) => QuoteCharge(
      label: data['label'] as String? ?? '',
      amount: data['amount'] as num? ?? 0);
}

/// Datos de la cotización que se guardan como referencia en la obra. Solo los
/// leen Admin y Gestor (colección `project_quotes`).
class ProjectQuote {
  const ProjectQuote({
    required this.sheetName,
    required this.chapters,
    this.fileName = '',
    this.planLabel = '',
    this.clientName = '',
    this.projectName = '',
    this.areaM2,
    this.bedrooms,
    this.bathrooms,
    this.laundryArea = '',
    this.executionBusinessDays,
    this.quotedSubtotal,
    this.charges = const [],
    this.quotedTotal,
    this.notes = '',
    this.importedBy = '',
    this.importedAt,
  });

  final String sheetName, fileName, planLabel, clientName, projectName;
  final String laundryArea, notes, importedBy;
  final num? areaM2, bedrooms, bathrooms;
  final int? executionBusinessDays;
  final List<QuoteChapter> chapters;

  /// Valores del pie tal como los calculó el Excel (con AIU, IVA y descuento).
  final num? quotedSubtotal, quotedTotal;
  final List<QuoteCharge> charges;
  final Timestamp? importedAt;

  List<QuoteChapter> get includedChapters =>
      chapters.where((chapter) => chapter.includedItems.isNotEmpty).toList();
  int get includedItemCount =>
      chapters.fold(0, (total, chapter) => total + chapter.includedItems.length);
  int get excludedItemCount =>
      chapters.fold(0, (total, chapter) => total + chapter.items.length) -
      includedItemCount;
  num get includedSubtotal =>
      chapters.fold<num>(0, (total, chapter) => total + chapter.subtotal);

  /// Pesos de los capítulos que se importan (alineados con
  /// [includedChapters]).
  List<num> get chapterWeights => QuoteWeights.resolve(
      includedChapters.map((chapter) => chapter.subtotal).toList(),
      includedChapters.map((chapter) => chapter.weight).toList());

  /// Error si los pesos manuales no permiten sumar 100 %; null si son válidos.
  String? validateWeights() {
    final chapterError = QuoteWeights.validate(
        includedChapters.map((chapter) => chapter.weight).toList());
    if (chapterError != null) return 'Actividades: $chapterError';
    for (final chapter in includedChapters) {
      final error = QuoteWeights.validate(
          chapter.includedItems.map((item) => item.weight).toList());
      if (error != null) return '${chapter.title}: $error';
    }
    return null;
  }

  /// Lo que paga el cliente: el total del Excel (con cargos como AIU o IVA)
  /// o, si no lo trae, la suma de los ítems seleccionados. Se guarda como
  /// presupuesto del cliente en project_financials.
  num get clientBudgetAmount => (quotedTotal ?? includedSubtotal).round();

  /// Nombre del plan para títulos y bitácora.
  String get label => planLabel.isEmpty ? sheetName : planLabel;

  /// Actividades de la obra que vienen de la cotización (en las antiguas,
  /// las de cada ítem).
  Set<String> get activityIds => {
        for (final chapter in chapters) ...[
          if (chapter.activityId != null) chapter.activityId!,
          for (final item in chapter.items)
            if (item.activityId != null) item.activityId!,
        ]
      };

  ProjectQuote copyWith({List<QuoteChapter>? chapters, String? fileName}) =>
      ProjectQuote(
        sheetName: sheetName,
        chapters: chapters ?? this.chapters,
        fileName: fileName ?? this.fileName,
        planLabel: planLabel,
        clientName: clientName,
        projectName: projectName,
        areaM2: areaM2,
        bedrooms: bedrooms,
        bathrooms: bathrooms,
        laundryArea: laundryArea,
        executionBusinessDays: executionBusinessDays,
        quotedSubtotal: quotedSubtotal,
        charges: charges,
        quotedTotal: quotedTotal,
        notes: notes,
        importedBy: importedBy,
        importedAt: importedAt,
      );

  Map<String, dynamic> toFirestore(String projectId) => {
        'projectId': projectId,
        'sheetName': sheetName,
        'fileName': fileName,
        'planLabel': planLabel,
        'clientName': clientName,
        'projectName': projectName,
        'areaM2': areaM2,
        'bedrooms': bedrooms,
        'bathrooms': bathrooms,
        'laundryArea': laundryArea,
        'executionBusinessDays': executionBusinessDays,
        'quotedSubtotal': quotedSubtotal,
        'charges': charges.map((charge) => charge.toMap()).toList(),
        'quotedTotal': quotedTotal,
        'notes': notes,
        'chapters':
            includedChapters.map((chapter) => chapter.toMap()).toList(),
      };

  factory ProjectQuote.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const <String, dynamic>{};
    List<Map<String, dynamic>> maps(Object? value) => (value as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    return ProjectQuote(
      sheetName: data['sheetName'] as String? ?? '',
      fileName: data['fileName'] as String? ?? '',
      planLabel: data['planLabel'] as String? ?? '',
      clientName: data['clientName'] as String? ?? '',
      projectName: data['projectName'] as String? ?? '',
      areaM2: data['areaM2'] as num?,
      bedrooms: data['bedrooms'] as num?,
      bathrooms: data['bathrooms'] as num?,
      laundryArea: data['laundryArea'] as String? ?? '',
      executionBusinessDays: (data['executionBusinessDays'] as num?)?.toInt(),
      quotedSubtotal: data['quotedSubtotal'] as num?,
      charges: maps(data['charges']).map(QuoteCharge.fromMap).toList(),
      quotedTotal: data['quotedTotal'] as num?,
      notes: data['notes'] as String? ?? '',
      chapters: maps(data['chapters']).map(QuoteChapter.fromMap).toList(),
      importedBy: data['importedBy'] as String? ?? '',
      importedAt: data['importedAt'] as Timestamp?,
    );
  }
}
