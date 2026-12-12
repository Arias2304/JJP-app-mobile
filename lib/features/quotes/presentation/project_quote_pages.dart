// ignore_for_file: curly_braces_in_flow_control_structures

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/errors/app_error_mapper.dart';
import '../../../core/utils/colombian_business_days.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loader.dart';
import '../../../shared/widgets/input_formatters.dart';
import '../../projects/domain/project.dart';
import '../../projects/domain/project_financials.dart' show formatCop;
import '../../projects/domain/task_payment.dart';
import '../../projects/presentation/project_providers.dart';
import '../../projects/presentation/task_admin_options.dart'
    show projectTaskPaymentsProvider;
import '../../users/domain/user_profile.dart';
import '../data/document_picker.dart';
import '../data/project_quote_repository.dart';
import '../data/xlsx_reader.dart';
import '../domain/project_quote.dart';
import '../domain/quote_parser.dart';

/// La cotización tiene valores en pesos: solo Admin y el Gestor de la obra
/// hacen la consulta (las reglas la niegan al resto).
final projectQuoteProvider =
    StreamProvider.autoDispose.family<ProjectQuote?, String>((ref, projectId) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return Stream.value(null);
  if (user.role == UserRole.manager) {
    final project = ref.watch(projectProvider(projectId)).valueOrNull;
    if (project == null || !project.isManagedBy(user.uid)) {
      return Stream.value(null);
    }
  } else if (user.role != UserRole.admin) {
    return Stream.value(null);
  }
  return ref.watch(projectQuoteRepositoryProvider).watchQuote(projectId);
});

String _quantity(num value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toString().replaceAll('.', ',');

String _dateText(DateTime value) =>
    '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year}';

/// Tarjeta "Cotización" en el detalle de la obra (Admin y Gestor).
class ProjectQuoteSection extends ConsumerWidget {
  const ProjectQuoteSection({required this.project, super.key});
  final Project project;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    final quote = ref.watch(projectQuoteProvider(project.id));
    final isAdmin = user?.role == UserRole.admin;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
          padding: const EdgeInsets.only(top: 20, bottom: 8),
          child: Text('Cotización',
              style: Theme.of(context).textTheme.titleMedium)),
      quote.when(
        loading: () => const AppCard(child: LinearProgressIndicator()),
        error: (_, __) => const AppCard(
            child: Text('No fue posible cargar la cotización.')),
        data: (data) {
          if (data == null) {
            return AppCard(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  const Text(
                      'Esta obra no tiene una cotización cargada. Al importar el Excel del cotizador, cada capítulo se crea como actividad y cada ítem como una tarea de esa actividad.',
                      style: TextStyle(color: AppColors.muted, fontSize: 12)),
                  if (isAdmin) ...[
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                        onPressed: () => context
                            .push('/projects/${project.id}/quote-import'),
                        icon: const Icon(Icons.upload_file),
                        label: const Text('Cargar cotización (Excel)')),
                  ],
                ]));
          }
          return _QuoteSummary(
              project: project,
              quote: data,
              payments: isAdmin
                  ? ref.watch(projectTaskPaymentsProvider(project.id)).valueOrNull
                  : null);
        },
      ),
    ]);
  }
}

class _QuoteSummary extends StatefulWidget {
  const _QuoteSummary(
      {required this.project, required this.quote, this.payments});
  final Project project;
  final ProjectQuote quote;

  /// Pagos a trabajadores por tarea. Solo llegan para Admin: con ellos se
  /// muestra la cotización interna (cobrado, pagado y ganancia).
  final List<TaskPayment>? payments;

  @override
  State<_QuoteSummary> createState() => _QuoteSummaryState();
}

class _QuoteSummaryState extends State<_QuoteSummary> {
  bool _internal = false;

  @override
  Widget build(BuildContext context) {
    final project = widget.project;
    final quote = widget.quote;
    final payments = widget.payments;
    if (_internal && payments != null)
      return _InternalQuote(
          quote: quote,
          payments: payments,
          onBack: () => setState(() => _internal = false));
    final days = quote.executionBusinessDays;
    final suggestedEnd = days == null
        ? null
        : ColombianBusinessDays.addBusinessDays(project.startDate, days);
    return AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (payments != null)
        Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _QuoteViewSwitch(
                internal: false,
                onChanged: (value) => setState(() => _internal = value))),
      _QuoteReference(quote: quote),
      if (suggestedEnd != null)
        Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
                'Con inicio el ${_dateText(project.startDate)}, $days días hábiles terminan el ${_dateText(suggestedEnd)}. Entrega estimada de la obra: ${_dateText(project.estimatedEndDate)}.',
                style: const TextStyle(fontSize: 12, color: AppColors.muted))),
      const Divider(height: 24),
      ...quote.chapters.map((chapter) => ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 8),
            title: Text(chapter.title,
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
            subtitle: Text(
                '${chapter.items.length} ítems · ${formatCop(chapter.subtotal)}',
                style: const TextStyle(fontSize: 11, color: AppColors.muted)),
            children: chapter.items
                .map((item) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                              child: Text(
                                  '${item.description}\n${_quantity(item.quantity)} ${item.unit} × ${formatCop(item.unitPrice.round())}${item.observation.isEmpty ? '' : ' · ${item.observation}'}',
                                  style: const TextStyle(fontSize: 11))),
                          const SizedBox(width: 8),
                          Text(formatCop(item.value),
                              style: const TextStyle(
                                  fontSize: 11, fontWeight: FontWeight.w700)),
                        ])))
                .toList(),
          )),
      const Divider(height: 24),
      _amountRow('Subtotal', quote.quotedSubtotal ?? quote.includedSubtotal),
      ...quote.charges.map((c) => _amountRow(c.label, c.amount)),
      _amountRow('Total cotizado', quote.quotedTotal, bold: true),
      if (quote.notes.isNotEmpty)
        Text(quote.notes,
            style: const TextStyle(fontSize: 11, color: AppColors.muted)),
    ]));
  }
}

/// Cambia entre la cotización del cliente y la interna (solo Admin).
class _QuoteViewSwitch extends StatelessWidget {
  const _QuoteViewSwitch({required this.internal, required this.onChanged});
  final bool internal;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) => SegmentedButton<bool>(
        segments: const [
          ButtonSegment(value: false, label: Text('Cliente')),
          ButtonSegment(value: true, label: Text('Interna (Admin)')),
        ],
        selected: {internal},
        onSelectionChanged: (value) => onChanged(value.single),
      );
}

/// Cotización interna: por ítem, lo cobrado al cliente, lo pagado al
/// trabajador en su tarea y la ganancia. Solo Admin.
class _InternalQuote extends StatelessWidget {
  const _InternalQuote(
      {required this.quote, required this.payments, required this.onBack});
  final ProjectQuote quote;
  final List<TaskPayment> payments;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final itemsTotal = quote.chapters.fold<num>(
        0, (total, chapter) => total + chapter.subtotal);
    final paidTotal = payments.fold<num>(0, (total, p) => total + p.amount);
    final quoteActivities = quote.activityIds;
    // Pagos de tareas en actividades creadas a mano (fuera de la cotización).
    final outside = payments
        .where((p) => p.activityId == null || !quoteActivities.contains(p.activityId))
        .fold<num>(0, (total, p) => total + p.amount);
    final clientTotal = quote.clientBudgetAmount;
    final overall =
        InternalQuoteLine(clientValue: clientTotal, workerPay: paidTotal);
    return AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _QuoteViewSwitch(internal: true, onChanged: (_) => onBack()),
      const SizedBox(height: 10),
      const Text(
          'El pago al trabajador se registra en cada tarea (opcional). Aquí se suma por ítem de la cotización. Solo lo ve el administrador.',
          style: TextStyle(fontSize: 11, color: AppColors.muted)),
      const Divider(height: 24),
      ...quote.chapters.map((chapter) {
        final chapterPay = chapter.workerPay(payments);
        return ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 8),
          title: Text(chapter.title,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
          subtitle: Text(
              'Cobrado ${formatCop(chapter.subtotal)} · Pagado ${formatCop(chapterPay)}',
              style: const TextStyle(fontSize: 11, color: AppColors.muted)),
          children: chapter.items.map((item) {
            final line = InternalQuoteLine(
                clientValue: item.value,
                workerPay: item.workerPay(payments));
            return Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.description,
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w700)),
                      Text(
                          'Cobrado ${formatCop(line.clientValue)} · Pagado ${formatCop(line.workerPay)} · Ganancia ${formatCop(line.margin)}',
                          style: TextStyle(
                              fontSize: 11,
                              color: line.margin < 0
                                  ? AppColors.danger
                                  : AppColors.muted)),
                    ]));
          }).toList(),
        );
      }),
      const Divider(height: 24),
      _amountRow('Suma de ítems cotizados', itemsTotal),
      _amountRow('Total cobrado al cliente', clientTotal),
      _amountRow('Pagado a trabajadores', paidTotal),
      if (outside > 0)
        _amountRow('  · de tareas fuera de la cotización', outside),
      _amountRow(
          'Ganancia${overall.marginPercentage == null ? '' : ' (${overall.marginPercentage!.toStringAsFixed(1)} %)'}',
          overall.margin,
          bold: true),
    ]));
  }
}

Widget _amountRow(String label, num? amount, {bool bold = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(children: [
      Expanded(
          child: Text(label,
              style: TextStyle(
                  color: bold ? null : AppColors.muted,
                  fontWeight: bold ? FontWeight.w800 : null,
                  fontSize: 12))),
      Text(formatCop(amount),
          style: TextStyle(
              fontWeight: bold ? FontWeight.w800 : FontWeight.w700,
              fontSize: 12)),
    ]));

/// Datos del encabezado del Excel, como referencia.
class _QuoteReference extends StatelessWidget {
  const _QuoteReference({required this.quote});
  final ProjectQuote quote;
  @override
  Widget build(BuildContext context) {
    final rows = <(String, String)>[
      ('Plan', quote.planLabel.isEmpty ? quote.sheetName : quote.planLabel),
      if (quote.clientName.isNotEmpty) ('Cliente cotizado', quote.clientName),
      if (quote.projectName.isNotEmpty) ('Proyecto', quote.projectName),
      if (quote.areaM2 != null) ('Área', '${_quantity(quote.areaM2!)} m²'),
      if (quote.bedrooms != null) ('Habitaciones', _quantity(quote.bedrooms!)),
      if (quote.bathrooms != null) ('Baños', _quantity(quote.bathrooms!)),
      if (quote.laundryArea.isNotEmpty) ('Zona de ropas individual', quote.laundryArea),
      if (quote.executionBusinessDays != null)
        ('Plazo cotizado', '${quote.executionBusinessDays} días hábiles'),
      if (quote.fileName.isNotEmpty) ('Archivo', quote.fileName),
    ];
    return Column(
        children: rows
            .map((row) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(
                      width: 140,
                      child: Text(row.$1,
                          style: const TextStyle(
                              color: AppColors.muted, fontSize: 12))),
                  Expanded(
                      child: Text(row.$2,
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w700))),
                ])))
            .toList());
  }
}

/// Selector del Excel del cotizador con vista previa editable: elige la hoja
/// (plan), permite renombrar capítulos/ítems y marcar qué ítems se importan.
/// Lo usan la importación en una obra existente y la creación de obra.
class QuoteFileEditor extends StatefulWidget {
  const QuoteFileEditor(
      {required this.onChanged, this.enabled = true, super.key});

  /// Se llama con la cotización elegida y editada (null si aún no hay una).
  final ValueChanged<ProjectQuote?> onChanged;
  final bool enabled;

  @override
  State<QuoteFileEditor> createState() => _QuoteFileEditorState();
}

class _QuoteFileEditorState extends State<QuoteFileEditor> {
  List<ProjectQuote> _candidates = const [];
  ProjectQuote? _quote;
  String? _error;
  bool _reading = false, _showExcluded = false;

  bool get _enabled => widget.enabled && !_reading;

  void _select(ProjectQuote? quote) {
    setState(() => _quote = quote);
    widget.onChanged(quote);
  }

  Future<void> _pickFile() async {
    setState(() {
      _reading = true;
      _error = null;
    });
    try {
      final file = await DocumentPicker.pickSpreadsheet();
      if (file == null) {
        if (mounted) setState(() => _reading = false);
        return;
      }
      if (file.name.toLowerCase().endsWith('.xls'))
        throw const FormatException(
            'El formato .xls no es compatible. Guarda el archivo como "Libro de Excel (.xlsx)".');
      // XlsxReader valida el contenido aunque el nombre no termine en .xlsx
      // (algunos gestores de archivos lo cambian).
      final sheets = XlsxReader.read(file.bytes);
      final candidates = [
        for (final sheet in sheets.where((s) => !s.hidden))
          QuoteParser.parse(sheet.name, sheet.rows)?.copyWith(fileName: file.name)
      ].whereType<ProjectQuote>().toList();
      if (candidates.isEmpty)
        throw const FormatException(
            'No se encontró una hoja de cotización (tabla con ITEM, DESCRIPCION y CANT).');
      if (!mounted) return;
      setState(() {
        _candidates = candidates;
        _reading = false;
      });
      _select(candidates.length == 1 ? candidates.single : null);
    } catch (error, stack) {
      if (!mounted) return;
      setState(() {
        _reading = false;
        _error = error is FormatException
            ? error.message
            : AppErrorMapper.message(AppErrorMapper.map(error, stack));
      });
    }
  }

  void _updateChapter(int index, QuoteChapter chapter) {
    final chapters = [..._quote!.chapters];
    chapters[index] = chapter;
    _select(_quote!.copyWith(chapters: chapters));
  }

  @override
  Widget build(BuildContext context) {
    final quote = _quote;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      OutlinedButton.icon(
          onPressed: _enabled ? _pickFile : null,
          icon: const Icon(Icons.upload_file),
          label: Text(_reading
              ? 'Leyendo...'
              : _candidates.isEmpty
                  ? 'Seleccionar archivo'
                  : 'Cambiar archivo')),
      if (_error != null)
        Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(_error!,
                style: const TextStyle(color: AppColors.danger, fontSize: 12))),
      if (_candidates.length > 1) ...[
        const SizedBox(height: 18),
        const Text('¿Qué plan se contrató?',
            style: TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Wrap(
            spacing: 8,
            children: _candidates
                .map((candidate) => ChoiceChip(
                    label: Text(
                        '${candidate.sheetName} · ${formatCop(candidate.quotedTotal ?? candidate.includedSubtotal)}'),
                    selected: quote?.sheetName == candidate.sheetName,
                    onSelected: _enabled ? (_) => _select(candidate) : null))
                .toList()),
      ],
      if (quote != null) ..._preview(quote),
    ]);
  }

  static List<num?> _alignedItemWeights(QuoteChapter chapter) {
    final weights = chapter.itemWeights;
    var next = 0;
    return [
      for (final item in chapter.items) item.included ? weights[next++] : null
    ];
  }

  Future<void> _editChapter(int index, QuoteChapter chapter) async {
    final result = await showDialog<_ChapterEdit>(
        context: context,
        builder: (_) => _ChapterEditDialog(chapter: chapter));
    if (!mounted || result == null) return;
    _updateChapter(
        index,
        chapter.copyWith(
            title: result.title, weight: () => result.weight));
  }

  Future<void> _editItem(int chapterIndex, QuoteChapter chapter, int index) async {
    final item = chapter.items[index];
    final result = await showDialog<QuoteItem>(
        context: context, builder: (_) => _ItemEditDialog(item: item));
    if (!mounted || result == null) return;
    final items = [...chapter.items];
    items[index] = result;
    _updateChapter(chapterIndex, chapter.copyWith(items: items));
  }

  List<Widget> _preview(ProjectQuote quote) {
    // Pesos alineados con capítulos e ítems (null si no se importan). Los
    // manuales se respetan; el resto se reparte por valor.
    final weightError = quote.validateWeights();
    final included = quote.includedChapters;
    final includedWeights =
        weightError == null ? quote.chapterWeights : const <num>[];
    final chapterWeights = [
      for (final chapter in quote.chapters)
        included.contains(chapter) && includedWeights.isNotEmpty
            ? includedWeights[included.indexOf(chapter)]
            : null
    ];
    final itemWeights = [
      for (final chapter in quote.chapters)
        weightError == null
            ? _alignedItemWeights(chapter)
            : List<num?>.filled(chapter.items.length, null)
    ];
    return [
      const SizedBox(height: 18),
      AppCard(child: _QuoteReference(quote: quote)),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
            child: Text(
                '${quote.includedItemCount} ítems seleccionados · ${formatCop(quote.includedSubtotal)}',
                style: const TextStyle(fontWeight: FontWeight.w800))),
        if (quote.excludedItemCount > 0)
          TextButton(
              onPressed: () => setState(() => _showExcluded = !_showExcluded),
              child: Text(_showExcluded
                  ? 'Ocultar no cotizados'
                  : 'Ver no cotizados (${quote.excludedItemCount})')),
      ]),
      const Text(
          'Toca el lápiz para editar nombres, cantidades, unidades, valores, observaciones y pesos. Un peso vacío se calcula automáticamente según el valor.',
          style: TextStyle(fontSize: 11, color: AppColors.muted)),
      if (weightError != null)
        Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('Revisa los pesos: $weightError',
                style: const TextStyle(color: AppColors.danger, fontSize: 12))),
      for (var c = 0; c < quote.chapters.length; c++)
        Builder(builder: (context) {
          final chapter = quote.chapters[c];
          final weight = chapterWeights[c];
          return Padding(
              padding: const EdgeInsets.only(top: 10),
              child: AppCard(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Row(children: [
                      Expanded(
                          child: Text(chapter.title,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800))),
                      IconButton(
                          tooltip: 'Editar actividad',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          onPressed:
                              !_enabled ? null : () => _editChapter(c, chapter)),
                    ]),
                    Text(
                        chapter.includedItems.isEmpty
                            ? 'Sin ítems seleccionados: no se crea'
                            : 'Actividad · peso ${weight ?? '-'} %${chapter.weight != null ? ' (manual)' : ''} · ${formatCop(chapter.subtotal)}',
                        style: const TextStyle(
                            fontSize: 11, color: AppColors.muted)),
                    for (var i = 0; i < chapter.items.length; i++)
                      if (chapter.items[i].included || _showExcluded)
                        Builder(builder: (context) {
                          final item = chapter.items[i];
                          final itemWeight = itemWeights[c][i];
                          return CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            controlAffinity: ListTileControlAffinity.leading,
                            value: item.included,
                            onChanged: !_enabled
                                ? null
                                : (value) {
                                    final items = [...chapter.items];
                                    items[i] =
                                        item.copyWith(included: value ?? false);
                                    _updateChapter(
                                        c, chapter.copyWith(items: items));
                                  },
                            title: Text(item.description,
                                style: const TextStyle(fontSize: 12)),
                            subtitle: Text(
                                '${_quantity(item.quantity)} ${item.unit} × ${formatCop(item.unitPrice.round())} = ${formatCop(item.value)}'
                                '${itemWeight == null ? '' : ' · peso $itemWeight %${item.weight != null ? ' (manual)' : ''}'}'
                                '${item.observation.isEmpty ? '' : ' · ${item.observation}'}'
                                '${item.internalValue == null ? '' : ' · interna ${formatCop(item.internalValue!.round())}'}',
                                style: const TextStyle(fontSize: 11)),
                            secondary: IconButton(
                                tooltip: 'Editar tarea',
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.edit_outlined, size: 18),
                                onPressed: !_enabled
                                    ? null
                                    : () => _editItem(c, chapter, i)),
                          );
                        }),
                  ])));
        }),
    ];
  }
}

typedef _ChapterEdit = ({String title, num? weight});

String _decimalText(num? value) => value == null
    ? ''
    : value == value.roundToDouble()
        ? value.toInt().toString()
        : value.toString().replaceAll('.', ',');

String? _weightValidator(String? value) {
  final weight = parseDecimal(value ?? '');
  if (weight == null) return null; // vacío = automático
  return weight <= 0 || weight > 100
      ? 'Mayor que 0 y máximo 100'
      : null;
}

/// Edita el nombre y el peso de un capítulo (actividad).
class _ChapterEditDialog extends StatefulWidget {
  const _ChapterEditDialog({required this.chapter});
  final QuoteChapter chapter;
  @override
  State<_ChapterEditDialog> createState() => _ChapterEditDialogState();
}

class _ChapterEditDialogState extends State<_ChapterEditDialog> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.chapter.title);
  late final _weight =
      TextEditingController(text: _decimalText(widget.chapter.weight));

  @override
  void dispose() {
    _title.dispose();
    _weight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Editar actividad'),
        content: Form(
            key: _form,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextFormField(
                  controller: _title,
                  inputFormatters: [
                    AppInputFormatters.text,
                    LengthLimitingTextInputFormatter(120),
                  ],
                  decoration: const InputDecoration(labelText: 'NOMBRE *'),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Escribe el nombre'
                      : null),
              const SizedBox(height: 12),
              TextFormField(
                  controller: _weight,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [AppInputFormatters.decimal()],
                  decoration: const InputDecoration(
                      labelText: 'PESO EN LA OBRA',
                      suffixText: '%',
                      helperText: 'Vacío: automático según el valor.'),
                  validator: _weightValidator),
            ])),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () {
                if (!_form.currentState!.validate()) return;
                Navigator.of(context).pop<_ChapterEdit>((
                  title: _title.text.trim(),
                  weight: parseDecimal(_weight.text),
                ));
              },
              child: const Text('Guardar')),
        ],
      );
}

/// Edita todos los campos de un ítem (tarea) de la cotización.
class _ItemEditDialog extends StatefulWidget {
  const _ItemEditDialog({required this.item});
  final QuoteItem item;
  @override
  State<_ItemEditDialog> createState() => _ItemEditDialogState();
}

class _ItemEditDialogState extends State<_ItemEditDialog> {
  final _form = GlobalKey<FormState>();
  late final _description =
      TextEditingController(text: widget.item.description);
  late final _quantity =
      TextEditingController(text: _decimalText(widget.item.quantity));
  late final _unit = TextEditingController(text: widget.item.unit);
  late final _unitPrice = TextEditingController(
      text: formatThousands(widget.item.unitPrice));
  late final _observation =
      TextEditingController(text: widget.item.observation);
  late final _weight =
      TextEditingController(text: _decimalText(widget.item.weight));
  late final _internal = TextEditingController(
      text: widget.item.internalValue == null
          ? ''
          : formatThousands(widget.item.internalValue!));

  @override
  void dispose() {
    for (final controller in [
      _description,
      _quantity,
      _unit,
      _unitPrice,
      _observation,
      _weight,
      _internal
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  num get _value =>
      ((parseDecimal(_quantity.text) ?? 0) * (parseCurrency(_unitPrice.text) ?? 0))
          .round();

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Editar tarea'),
        scrollable: true,
        content: Form(
            key: _form,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextFormField(
                  controller: _description,
                  minLines: 1,
                  maxLines: 3,
                  inputFormatters: [
                    AppInputFormatters.text,
                    LengthLimitingTextInputFormatter(200),
                  ],
                  decoration: const InputDecoration(labelText: 'DESCRIPCIÓN *'),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Escribe la descripción'
                      : null),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                    child: TextFormField(
                        controller: _quantity,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters: [
                          AppInputFormatters.decimal(),
                          LengthLimitingTextInputFormatter(10),
                        ],
                        onChanged: (_) => setState(() {}),
                        decoration:
                            const InputDecoration(labelText: 'CANTIDAD'))),
                const SizedBox(width: 10),
                Expanded(
                    child: TextFormField(
                        controller: _unit,
                        inputFormatters: [
                          AppInputFormatters.text,
                          LengthLimitingTextInputFormatter(12),
                        ],
                        decoration:
                            const InputDecoration(labelText: 'UNIDAD'))),
              ]),
              const SizedBox(height: 12),
              TextFormField(
                  controller: _unitPrice,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    LengthLimitingTextInputFormatter(15),
                    AppInputFormatters.currency,
                  ],
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                      labelText: 'VALOR UNITARIO',
                      prefixText: '\$ ',
                      helperText:
                          'Valor cotizado al cliente: ${formatCop(_value)}')),
              const SizedBox(height: 12),
              TextFormField(
                  controller: _internal,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    LengthLimitingTextInputFormatter(15),
                    AppInputFormatters.currency,
                  ],
                  decoration: const InputDecoration(
                      labelText: 'COTIZACIÓN INTERNA (OPCIONAL)',
                      prefixText: '\$ ',
                      helperText:
                          'Lo que la tarea vale realmente. Solo la ve el administrador.',
                      helperMaxLines: 2)),
              const SizedBox(height: 12),
              TextFormField(
                  controller: _observation,
                  inputFormatters: [
                    AppInputFormatters.text,
                    LengthLimitingTextInputFormatter(200),
                  ],
                  decoration:
                      const InputDecoration(labelText: 'OBSERVACIÓN')),
              const SizedBox(height: 12),
              TextFormField(
                  controller: _weight,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [AppInputFormatters.decimal()],
                  decoration: const InputDecoration(
                      labelText: 'PESO EN LA ACTIVIDAD',
                      suffixText: '%',
                      helperText: 'Vacío: automático según el valor.'),
                  validator: _weightValidator),
            ])),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () {
                if (!_form.currentState!.validate()) return;
                final weight = parseDecimal(_weight.text);
                Navigator.of(context).pop(widget.item.copyWith(
                  description: _description.text.trim(),
                  quantity: parseDecimal(_quantity.text) ?? 0,
                  unit: _unit.text.trim(),
                  unitPrice: parseCurrency(_unitPrice.text) ?? 0,
                  observation: _observation.text.trim(),
                  weight: () => weight,
                  internalValue: () => _internal.text.trim().isEmpty
                      ? null
                      : parseCurrency(_internal.text),
                ));
              },
              child: const Text('Guardar')),
        ],
      );
}

/// Importa el Excel del cotizador en una obra existente (solo Admin).
class ProjectQuoteImportPage extends ConsumerStatefulWidget {
  const ProjectQuoteImportPage({required this.projectId, super.key});
  final String projectId;
  @override
  ConsumerState<ProjectQuoteImportPage> createState() =>
      _ProjectQuoteImportPageState();
}

class _ProjectQuoteImportPageState
    extends ConsumerState<ProjectQuoteImportPage> {
  ProjectQuote? _quote;
  String? _error;
  bool _saving = false;

  Future<void> _import(Project project, int existingObjectives) async {
    final quote = _quote!;
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
              title: const Text('Importar cotización'),
              content: Text(
                  'Se creará un objetivo con ${quote.includedChapters.length} actividades (capítulos) y ${quote.includedItemCount} tareas (ítems), con pesos proporcionales a su valor. '
                  'Las tareas quedan sin trabajadores y con fecha límite en la entrega estimada de la obra; asígnalas después.\n\n'
                  'El total cotizado queda como presupuesto del cliente en la información financiera.\n\n'
                  'La cotización solo se puede importar una vez por obra.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(false),
                    child: const Text('Cancelar')),
                FilledButton(
                    onPressed: () => Navigator.of(dialogContext).pop(true),
                    child: const Text('Importar')),
              ],
            ));
    if (confirmed != true || !mounted) return;
    final actor = ref.read(currentUserProvider);
    if (actor == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(projectQuoteRepositoryProvider).importQuote(
          project: project,
          quote: quote,
          existingObjectiveCount: existingObjectives,
          actor: actor);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              'Cotización importada: ${quote.includedItemCount} tareas.')));
      context.pop();
    } catch (error, stack) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = AppErrorMapper.message(AppErrorMapper.map(error, stack));
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final project = ref.watch(projectProvider(widget.projectId)).valueOrNull;
    final objectives =
        ref.watch(projectObjectivesProvider(widget.projectId)).valueOrNull;
    final existing = ref.watch(projectQuoteProvider(widget.projectId));
    if (project == null || objectives == null || existing.isLoading)
      return const Scaffold(body: AppLoader());
    final quote = _quote;
    return Scaffold(
      appBar: AppBar(title: const Text('Cargar cotización')),
      body: existing.valueOrNull != null
          ? const Center(
              child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('Esta obra ya tiene una cotización importada.',
                      textAlign: TextAlign.center)))
          : ListView(padding: const EdgeInsets.all(18), children: [
              Text('Obra ${project.projectNumber} · ${project.name}',
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 6),
              const Text(
                  'Selecciona el Excel del cotizador (.xlsx). Cada capítulo será una actividad y cada ítem con cantidad una tarea. Los valores solo los ven Admin y Gestor.',
                  style: TextStyle(color: AppColors.muted, fontSize: 12)),
              const SizedBox(height: 12),
              QuoteFileEditor(
                  enabled: !_saving,
                  onChanged: (value) => setState(() => _quote = value)),
              if (_error != null)
                Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(_error!,
                        style: const TextStyle(
                            color: AppColors.danger, fontSize: 12))),
              if (quote != null) ...[
                const SizedBox(height: 18),
                if (objectives.isNotEmpty)
                  Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(
                          'La obra ya tiene ${objectives.length} objetivo(s). La cotización se agrega como un objetivo más; revisa los pesos de los objetivos al terminar.',
                          style: const TextStyle(
                              color: AppColors.muted, fontSize: 12))),
                FilledButton(
                    onPressed: _saving ||
                            quote.includedItemCount == 0 ||
                            quote.validateWeights() != null
                        ? null
                        : () => _import(project, objectives.length),
                    child: Text(_saving
                        ? 'Importando...'
                        : 'Importar ${quote.includedItemCount} tareas en ${quote.includedChapters.length} actividades')),
              ],
            ]),
    );
  }
}
