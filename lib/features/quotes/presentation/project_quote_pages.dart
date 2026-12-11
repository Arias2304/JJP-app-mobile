// ignore_for_file: curly_braces_in_flow_control_structures

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/errors/app_error_mapper.dart';
import '../../../core/utils/colombian_business_days.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loader.dart';
import '../../../shared/widgets/text_input_dialog.dart';
import '../../projects/domain/project.dart';
import '../../projects/domain/project_financials.dart' show formatCop;
import '../../projects/presentation/project_providers.dart';
import '../../users/domain/user_profile.dart';
import '../data/document_picker.dart';
import '../data/project_quote_repository.dart';
import '../data/xlsx_reader.dart';
import '../domain/project_quote.dart';
import '../domain/quote_parser.dart';
import '../domain/quote_weights.dart';

/// La cotización tiene valores en pesos: solo Admin y el Gestor de la obra
/// hacen la consulta (las reglas la niegan al resto).
final projectQuoteProvider =
    StreamProvider.autoDispose.family<ProjectQuote?, String>((ref, projectId) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return Stream.value(null);
  if (user.role == UserRole.manager) {
    final project = ref.watch(projectProvider(projectId)).valueOrNull;
    if (project == null || project.managerId != user.uid) {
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
                      'Esta obra no tiene una cotización cargada. Al importar el Excel del cotizador, cada capítulo se crea como objetivo y cada ítem como actividad.',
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
          return _QuoteSummary(project: project, quote: data);
        },
      ),
    ]);
  }
}

class _QuoteSummary extends StatelessWidget {
  const _QuoteSummary({required this.project, required this.quote});
  final Project project;
  final ProjectQuote quote;

  @override
  Widget build(BuildContext context) {
    final days = quote.executionBusinessDays;
    final suggestedEnd = days == null
        ? null
        : ColombianBusinessDays.addBusinessDays(project.startDate, days);
    return AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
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

  Future<String?> _editText(String title, String value) =>
      showTextInputDialog(context, title: title, initialValue: value);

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
    final weights = QuoteWeights.distribute(
        chapter.includedItems.map((item) => item.value).toList());
    var next = 0;
    return [
      for (final item in chapter.items) item.included ? weights[next++] : null
    ];
  }

  List<Widget> _preview(ProjectQuote quote) {
    // Pesos alineados con capítulos e ítems (null si no se importan).
    final included = quote.includedChapters;
    final includedWeights =
        QuoteWeights.distribute(included.map((c) => c.subtotal).toList());
    final chapterWeights = [
      for (final chapter in quote.chapters)
        included.contains(chapter)
            ? includedWeights[included.indexOf(chapter)]
            : null
    ];
    final itemWeights = [
      for (final chapter in quote.chapters) _alignedItemWeights(chapter)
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
                          tooltip: 'Cambiar nombre del objetivo',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          onPressed: !_enabled
                              ? null
                              : () async {
                                  final value = await _editText(
                                      'Nombre del objetivo', chapter.title);
                                  if (!mounted) return;
                                  if (value != null && value.isNotEmpty)
                                    _updateChapter(
                                        c, chapter.copyWith(title: value));
                                }),
                    ]),
                    Text(
                        weight == null
                            ? 'Sin ítems seleccionados: no se crea'
                            : 'Objetivo · peso $weight % · ${formatCop(chapter.subtotal)}',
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
                                '${_quantity(item.quantity)} ${item.unit} · ${formatCop(item.value)}'
                                '${itemWeight == null ? '' : ' · peso $itemWeight %'}'
                                '${item.observation.isEmpty ? '' : ' · ${item.observation}'}',
                                style: const TextStyle(fontSize: 11)),
                            secondary: IconButton(
                                tooltip: 'Editar nombre de la actividad',
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.edit_outlined, size: 18),
                                onPressed: !_enabled
                                    ? null
                                    : () async {
                                        final value = await _editText(
                                            'Nombre de la actividad',
                                            item.description);
                                        if (!mounted ||
                                            value == null ||
                                            value.isEmpty) return;
                                        final items = [...chapter.items];
                                        items[i] =
                                            item.copyWith(description: value);
                                        _updateChapter(
                                            c, chapter.copyWith(items: items));
                                      }),
                          );
                        }),
                  ])));
        }),
    ];
  }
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
                  'Se crearán ${quote.includedChapters.length} objetivos y ${quote.includedItemCount} actividades con pesos proporcionales a su valor. '
                  'Las tareas se crean después a mano.\n\n'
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
              'Cotización importada: ${quote.includedItemCount} actividades.')));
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
                  'Selecciona el Excel del cotizador (.xlsx). Cada capítulo será un objetivo y cada ítem con cantidad una actividad. Los valores solo los ven Admin y Gestor.',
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
                          'La obra ya tiene ${objectives.length} objetivo(s). Los nuevos se agregan después; revisa los pesos de los objetivos al terminar.',
                          style: const TextStyle(
                              color: AppColors.muted, fontSize: 12))),
                FilledButton(
                    onPressed: _saving || quote.includedItemCount == 0
                        ? null
                        : () => _import(project, objectives.length),
                    child: Text(_saving
                        ? 'Importando...'
                        : 'Importar ${quote.includedItemCount} actividades en ${quote.includedChapters.length} objetivos')),
              ],
            ]),
    );
  }
}
