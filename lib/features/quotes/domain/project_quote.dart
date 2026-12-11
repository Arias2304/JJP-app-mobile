import 'package:cloud_firestore/cloud_firestore.dart';

/// Ítem de una cotización. En la obra se convierte en una actividad.
class QuoteItem {
  const QuoteItem({
    required this.description,
    required this.quantity,
    required this.unit,
    required this.unitPrice,
    this.observation = '',
    this.included = true,
    this.activityId,
  });

  final String description, unit, observation;
  final num quantity, unitPrice;

  /// Si se importa a la obra. Los ítems con cantidad 0 o vacía (opciones no
  /// contratadas) llegan desmarcados, salvo que tengan observación
  /// (por ejemplo "OBSEQUIO").
  final bool included;
  final String? activityId;

  num get value => (quantity * unitPrice).round();

  QuoteItem copyWith({String? description, bool? included, String? activityId}) =>
      QuoteItem(
          description: description ?? this.description,
          quantity: quantity,
          unit: unit,
          unitPrice: unitPrice,
          observation: observation,
          included: included ?? this.included,
          activityId: activityId ?? this.activityId);

  Map<String, dynamic> toMap() => {
        'description': description,
        'quantity': quantity,
        'unit': unit,
        'unitPrice': unitPrice,
        'value': value,
        'observation': observation,
        'activityId': activityId,
      };

  factory QuoteItem.fromMap(Map<String, dynamic> data) => QuoteItem(
        description: data['description'] as String? ?? '',
        quantity: data['quantity'] as num? ?? 0,
        unit: data['unit'] as String? ?? '',
        unitPrice: data['unitPrice'] as num? ?? 0,
        observation: data['observation'] as String? ?? '',
        activityId: data['activityId'] as String?,
      );
}

/// Capítulo de la cotización (OBRA CIVIL, CARPINTERÍA...). En la obra se
/// convierte en un objetivo.
class QuoteChapter {
  const QuoteChapter(
      {required this.title, required this.items, this.objectiveId});

  final String title;
  final List<QuoteItem> items;
  final String? objectiveId;

  List<QuoteItem> get includedItems =>
      items.where((item) => item.included).toList();
  num get subtotal =>
      includedItems.fold<num>(0, (total, item) => total + item.value);

  QuoteChapter copyWith(
          {String? title, List<QuoteItem>? items, String? objectiveId}) =>
      QuoteChapter(
          title: title ?? this.title,
          items: items ?? this.items,
          objectiveId: objectiveId ?? this.objectiveId);

  Map<String, dynamic> toMap() => {
        'title': title,
        'subtotal': subtotal,
        'objectiveId': objectiveId,
        'items': includedItems.map((item) => item.toMap()).toList(),
      };

  factory QuoteChapter.fromMap(Map<String, dynamic> data) => QuoteChapter(
        title: data['title'] as String? ?? '',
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

  /// Lo que paga el cliente: el total del Excel (con cargos como AIU o IVA)
  /// o, si no lo trae, la suma de los ítems seleccionados. Se guarda como
  /// presupuesto del cliente en project_financials.
  num get clientBudgetAmount => (quotedTotal ?? includedSubtotal).round();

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
