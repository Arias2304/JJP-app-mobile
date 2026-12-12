// ignore_for_file: curly_braces_in_flow_control_structures

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/errors/app_error_mapper.dart';
import '../../../core/utils/colombian_business_days.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_error_state.dart';
import '../../../shared/widgets/app_loader.dart';
import '../../../shared/widgets/app_navigation_drawer.dart';
import '../../users/domain/user_profile.dart';
import '../../progress_reports/presentation/progress_report_page.dart';
import '../../progress_reports/presentation/progress_report_providers.dart';
import '../../progress_reports/domain/task_progress_report.dart';
import '../domain/internal_progress.dart';
import '../../client/presentation/client_publication_widgets.dart';
import '../../client/presentation/client_gallery_widgets.dart';
import '../../client/domain/client_project.dart';
import '../../client/presentation/client_project_providers.dart'
    show workerProjectsProvider;
import '../../task_comments/presentation/task_comments_section.dart';
import '../../task_history/presentation/task_history_section.dart';
import '../data/project_repository.dart';
import '../domain/project.dart';
import '../../project_timeline/presentation/project_timeline_section.dart';
import '../domain/project_member.dart';
import '../domain/project_policy.dart';
import '../domain/project_task.dart';
import '../domain/task_objective.dart';
import '../domain/project_objective.dart';
import '../domain/project_activity.dart';
import 'project_providers.dart';
import 'project_financials_page.dart';
import 'project_progress_tree.dart';
import '../../quotes/data/project_quote_repository.dart';
import '../../quotes/domain/project_quote.dart';
import '../../quotes/presentation/project_quote_pages.dart';
import 'project_form_widgets.dart';
import 'task_admin_options.dart';
import 'task_objectives_widgets.dart';

class ProjectsPage extends ConsumerStatefulWidget {
  const ProjectsPage({super.key});
  @override
  ConsumerState<ProjectsPage> createState() => _ProjectsPageState();
}

class _ProjectsPageState extends ConsumerState<ProjectsPage> {
  String _query = '';
  ProjectStatus? _filter;
  bool _showDeleted = false;
  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final isAdmin = user?.role == UserRole.admin;
    final deleted = isAdmin
        ? ref.watch(deletedProjectsProvider).valueOrNull ?? const <Project>[]
        : const <Project>[];
    final projects = _showDeleted && isAdmin
        ? ref.watch(deletedProjectsProvider)
        : ref.watch(projectsProvider);
    return AppNavigationScaffold(
        body: projects.when(
            loading: () => const AppLoader(),
            error: (e, _) => _ErrorBody(message: '$e'),
            data: (items) {
              final shown = items
                  .where((p) =>
                      (_showDeleted ||
                          _filter == null ||
                          p.status == _filter) &&
                      ('${p.name} ${p.address} ${p.projectNumber}'
                          .toLowerCase()
                          .contains(_query.toLowerCase())))
                  .toList();
              return ListView(
                  padding: const EdgeInsets.fromLTRB(18, 22, 18, 20),
                  children: [
                    Row(children: [
                      Expanded(
                          child: Text('Obras',
                              style:
                                  Theme.of(context).textTheme.headlineMedium)),
                      if (user?.role == UserRole.admin)
                        IconButton(
                            onPressed: () => context.push('/projects/new'),
                            icon: const Icon(Icons.add_circle,
                                color: AppColors.primary, size: 29),
                            tooltip: 'Nueva obra')
                    ]),
                    const SizedBox(height: 12),
                    TextField(
                        onChanged: (value) => setState(() => _query = value),
                        decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.search),
                            hintText: 'Buscar por nombre o dirección')),
                    const SizedBox(height: 12),
                    SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(children: [
                          _FilterChip(
                              _showDeleted
                                  ? 'Todas'
                                  : 'Todas · ${items.length}',
                              !_showDeleted && _filter == null,
                              () => setState(() {
                                    _filter = null;
                                    _showDeleted = false;
                                  })),
                          ...ProjectStatus.values.map((s) => _FilterChip(
                              s.label,
                              !_showDeleted && _filter == s,
                              () => setState(() {
                                    _filter = s;
                                    _showDeleted = false;
                                  }))),
                          if (isAdmin)
                            _FilterChip(
                                'Eliminadas · ${deleted.length}',
                                _showDeleted,
                                () => setState(() => _showDeleted = true)),
                        ])),
                    if (_showDeleted)
                      const Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: Text(
                              'Estas obras están ocultas para todos los usuarios. Sus datos se conservan y puedes restaurarlas desde el detalle.',
                              style: TextStyle(
                                  color: AppColors.muted, fontSize: 12))),
                    const SizedBox(height: 4),
                    if (shown.isEmpty)
                      _EmptyState(_showDeleted
                          ? 'No hay obras eliminadas.'
                          : 'No hay obras que coincidan con los filtros.')
                    else
                      ...shown.map((project) => _ProjectCard(project: project)),
                  ]);
            }));
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip(this.label, this.selected, this.onTap);
  final String label;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(right: 7),
      child: ChoiceChip(
          label: Text(label),
          selected: selected,
          onSelected: (_) => onTap(),
          selectedColor: AppColors.primary,
          labelStyle: TextStyle(
              color: selected ? Colors.white : AppColors.muted,
              fontWeight: FontWeight.w700,
              fontSize: 11),
          side: const BorderSide(color: AppColors.border)));
}

class _ProjectCard extends ConsumerWidget {
  const _ProjectCard({required this.project});
  final Project project;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canSeeAdministrativeProgress =
        ref.watch(currentUserProvider)?.role == UserRole.admin ||
            ref.watch(currentUserProvider)?.role == UserRole.manager;
    final supervisors = ref
            .watch(activeUsersProvider(UserRole.supervisor))
            .valueOrNull
            ?.where((u) => project.isSupervisedBy(u.uid))
            .map((u) => u.fullName)
            .toList() ??
        const <String>[];
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: InkWell(
        onTap: () => context.push('/projects/${project.id}'),
        borderRadius: BorderRadius.circular(14),
        child: AppCard(
          padding: EdgeInsets.zero,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
                height: 96,
                padding: const EdgeInsets.all(12),
                decoration: const BoxDecoration(
                    gradient: LinearGradient(
                        colors: [Color(0xFF9EB6B4), Color(0xFF456D72)]),
                    borderRadius:
                        BorderRadius.vertical(top: Radius.circular(14))),
                child: Align(
                    alignment: Alignment.topLeft,
                    child: _StatusBadge(project.status))),
            Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(project.name,
                          style: const TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 15)),
                      const SizedBox(height: 3),
                      Text(
                          'Obra ${project.projectNumber} · ${project.address}, ${project.city}',
                          style: const TextStyle(
                              color: AppColors.muted, fontSize: 11)),
                      const SizedBox(height: 12),
                      if (canSeeAdministrativeProgress)
                        LinearProgressIndicator(
                            value: project.progressPercentage / 100,
                            minHeight: 8,
                            borderRadius: BorderRadius.circular(9),
                            backgroundColor: AppColors.soft,
                            valueColor:
                                const AlwaysStoppedAnimation(AppColors.accent)),
                      if (canSeeAdministrativeProgress)
                        const SizedBox(height: 6),
                      Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                                canSeeAdministrativeProgress
                                    ? '${project.progressPercentage}% completada'
                                    : 'Seguimiento operativo',
                                style: const TextStyle(
                                    fontSize: 11, color: AppColors.muted)),
                            const SizedBox(width: 8),
                            Flexible(
                                child: Text(
                                    '${supervisors.isEmpty ? 'Supervisor' : supervisors.join(', ')}  ›',
                                    textAlign: TextAlign.end,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontSize: 11, color: AppColors.muted)))
                          ]),
                    ])),
          ]),
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge(this.status);
  final ProjectStatus status;
  @override
  Widget build(BuildContext context) {
    final color = status == ProjectStatus.completed
        ? AppColors.green
        : status == ProjectStatus.inProgress
            ? AppColors.accent
            : AppColors.primary;
    return Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: .88),
            borderRadius: BorderRadius.circular(99)),
        child: Text(status.label,
            style: TextStyle(
                color: color, fontSize: 10, fontWeight: FontWeight.w800)));
  }
}

class ProjectFormPage extends ConsumerStatefulWidget {
  const ProjectFormPage({super.key});
  @override
  ConsumerState<ProjectFormPage> createState() => _ProjectFormPageState();
}

class _ProjectFormPageState extends ConsumerState<ProjectFormPage> {
  final _form = GlobalKey<FormState>();
  final _number = TextEditingController();
  final _name = TextEditingController();
  final _complex = TextEditingController();
  final _address = TextEditingController();
  final _city = TextEditingController();
  final _objectiveTitle = TextEditingController();
  final _objectiveDescription = TextEditingController();
  final _activityTitle = TextEditingController();
  final _activityDescription = TextEditingController();
  final _taskTitle = TextEditingController();
  final _taskDescription = TextEditingController();
  final _businessDays = TextEditingController();
  DateTime _start = DateUtils.dateOnly(DateTime.now()),
      _due = DateTime.now().add(const Duration(days: 7));
  final _managers = <String>{};
  final _supervisors = <String>{};
  bool _managersError = false;

  /// Fin calculado: inicio + días hábiles (lunes a viernes sin festivos).
  DateTime? get _end => BusinessDaysField.endDate(_start, _businessDays.text);
  TaskPriority _priority = TaskPriority.medium;
  _StructureMode _mode = _StructureMode.manual;
  ProjectQuote? _quote;
  String? _quoteError;
  bool _importing = false;
  @override
  void dispose() {
    for (final c in [
      _number,
      _name,
      _complex,
      _address,
      _city,
      _objectiveTitle,
      _objectiveDescription,
      _activityTitle,
      _activityDescription,
      _taskTitle,
      _taskDescription,
      _businessDays
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Al crear la obra se eligen gestores (al menos uno) y supervisores.
    // Clientes y trabajadores se asignan después desde "Gestionar equipo".
    final managers = ref.watch(activeUsersProvider(UserRole.manager));
    final supervisors =
        ref.watch(activeUsersProvider(UserRole.supervisor)).valueOrNull ??
            const <UserProfile>[];
    final action = ref.watch(projectActionProvider);
    final busy = action.isLoading || _importing;
    return Scaffold(
        appBar: AppBar(title: const Text('Nueva obra')),
        body: managers.isLoading
            ? const AppLoader()
            : Form(
                key: _form,
                child: ListView(padding: const EdgeInsets.all(18), children: [
                  Text('Registra un proyecto en JJP Ingeniería',
                      style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 6),
                  const _RequiredFieldsNote(),
                  const SizedBox(height: 18),
                  _numericField(_number, 'NÚMERO DE OBRA'),
                  _field(_name, 'NOMBRE DE LA OBRA'),
                  _field(_complex, 'CONJUNTO'),
                  _field(_address, 'DIRECCIÓN'),
                  CityField(controller: _city),
                  _DateRow(
                      label: 'Inicio *',
                      value: _start,
                      onChanged: (d) => setState(() => _start = d)),
                  BusinessDaysField(
                      controller: _businessDays,
                      start: _start,
                      onChanged: () => setState(() {})),
                  const _FormHeading('Equipo responsable'),
                  PeopleChips(
                      title: 'Gestores *',
                      users: managers.valueOrNull ?? const [],
                      selected: _managers,
                      errorText: _managersError
                          ? 'Selecciona al menos un gestor.'
                          : null,
                      onChanged: () => setState(() => _managersError = false)),
                  PeopleChips(
                      title: 'Supervisores',
                      users: supervisors,
                      selected: _supervisors,
                      onChanged: () => setState(() {})),
                  const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text(
                          'Puedes elegir varios gestores y supervisores. Los clientes y los trabajadores se asignan después desde "Gestionar equipo".',
                          style:
                              TextStyle(color: AppColors.muted, fontSize: 12))),
                  const _FormHeading('Estructura de la obra'),
                  SegmentedButton<_StructureMode>(
                      segments: const [
                        ButtonSegment(
                            value: _StructureMode.manual,
                            icon: Icon(Icons.edit_note),
                            label: Text('A mano')),
                        ButtonSegment(
                            value: _StructureMode.quote,
                            icon: Icon(Icons.upload_file),
                            label: Text('Cotización')),
                      ],
                      selected: {
                        _mode
                      },
                      onSelectionChanged: busy
                          ? null
                          : (value) => setState(() {
                                _mode = value.single;
                                _quoteError = null;
                              })),
                  if (_mode == _StructureMode.quote) ...[
                    const Padding(
                        padding: EdgeInsets.only(top: 10, bottom: 12),
                        child: Text(
                            'Carga el Excel del cotizador (.xlsx). Cada capítulo será una actividad y cada ítem una tarea (sin trabajadores; se asignan después). El total cotizado queda como presupuesto del cliente.',
                            style: TextStyle(
                                color: AppColors.muted, fontSize: 12))),
                    QuoteFileEditor(enabled: !busy, onChanged: _onQuote),
                    if (_quoteError != null) _ErrorText(_quoteError!),
                  ],
                  if (_mode == _StructureMode.manual) ...[
                    const _FormHeading('Estructura inicial obligatoria'),
                    _field(_objectiveTitle, 'OBJETIVO'),
                    _field(_objectiveDescription, 'DESCRIPCIÓN DEL OBJETIVO',
                        lines: 2),
                    _field(_activityTitle, 'ACTIVIDAD'),
                    _field(_activityDescription, 'DESCRIPCIÓN DE LA ACTIVIDAD',
                        lines: 2),
                    const _FormHeading('Tarea inicial'),
                    _field(_taskTitle, 'TÍTULO DE LA TAREA'),
                    _field(_taskDescription, 'DESCRIPCIÓN', lines: 3),
                    _DateRow(
                        label: 'Fecha límite *',
                        value: _due,
                        onChanged: (d) => setState(() => _due = d)),
                    _PrioritySelector(
                        value: _priority,
                        onChanged: (p) => setState(() => _priority = p)),
                    const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text(
                            'Los trabajadores de la tarea se asignan cuando la obra tenga equipo.',
                            style: TextStyle(
                                color: AppColors.muted, fontSize: 12))),
                  ],
                  if (action.hasError)
                    _ErrorText(AppErrorMapper.message(action.error!)),
                  const SizedBox(height: 10),
                  FilledButton(
                      onPressed: busy ? null : _save,
                      child: Text(_importing
                          ? 'Importando cotización...'
                          : action.isLoading
                              ? 'Guardando...'
                              : 'Crear obra'))
                ])));
  }

  /// Precarga datos del Excel: conjunto (si está vacío) y fecha estimada
  /// según el plazo cotizado en días hábiles.
  void _onQuote(ProjectQuote? quote) => setState(() {
        _quote = quote;
        _quoteError = null;
        if (quote == null) return;
        if (_complex.text.trim().isEmpty && quote.projectName.isNotEmpty)
          _complex.text = quote.projectName;
        final days = quote.executionBusinessDays;
        if (days != null && days > 0) _businessDays.text = '$days';
      });

  Future<void> _save() async {
    setState(() => _managersError = _managers.isEmpty);
    final formValid = _form.currentState!.validate() && _managers.isNotEmpty;
    if (_mode == _StructureMode.quote) {
      final quote = _quote;
      final quoteError = quote == null
          ? 'Selecciona el Excel de la cotización.'
          : quote.includedItemCount == 0
              ? 'Selecciona al menos un ítem de la cotización.'
              : quote.validateWeights();
      setState(() => _quoteError = quoteError);
      if (!formValid || quoteError != null) return;
      await _saveWithQuote(quote!);
      return;
    }
    if (!formValid) return;
    final draft = ProjectDraft(
        projectNumber: _number.text,
        name: _name.text,
        complexName: _complex.text,
        address: _address.text,
        city: _city.text,
        startDate: _start,
        estimatedEndDate: _end!,
        executionBusinessDays: int.tryParse(_businessDays.text.trim()),
        managerIds: _managers.toList(),
        supervisorIds: _supervisors.toList(),
        // New projects do not write projects.budgetAmount. Financial values
        // are configured separately in project_financials.
        initialObjective: ProjectObjectiveDraft(
            title: _objectiveTitle.text,
            description: _objectiveDescription.text),
        initialActivity: ProjectActivityDraft(
            title: _activityTitle.text, description: _activityDescription.text),
        initialTasks: [
          TaskDraft(
              title: _taskTitle.text,
              description: _taskDescription.text,
              assignedUserIds: const [],
              priority: _priority,
              dueDate: _due)
        ]);
    final id = await ref.read(projectActionProvider.notifier).create(draft);
    if (!mounted || id == null) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Obra creada.')));
    context.pushReplacement('/projects/$id');
  }

  ProjectDraft _baseDraft() => ProjectDraft(
      projectNumber: _number.text,
      name: _name.text,
      complexName: _complex.text,
      address: _address.text,
      city: _city.text,
      startDate: _start,
      estimatedEndDate: _end!,
      executionBusinessDays: int.tryParse(_businessDays.text.trim()),
      managerIds: _managers.toList(),
      supervisorIds: _supervisors.toList(),
      initialTasks: const [],
      structureFromQuote: true);

  /// Crea la obra y luego importa la cotización. Si la importación falla, la
  /// obra queda creada y la cotización se puede cargar desde su detalle.
  Future<void> _saveWithQuote(ProjectQuote quote) async {
    final id =
        await ref.read(projectActionProvider.notifier).create(_baseDraft());
    if (!mounted || id == null) return;
    final actor = ref.read(currentUserProvider);
    setState(() => _importing = true);
    String? importError;
    try {
      final project = await ref
          .read(projectRepositoryProvider)
          .watchById(id)
          .firstWhere((project) => project != null);
      await ref.read(projectQuoteRepositoryProvider).importQuote(
          project: project!,
          quote: quote,
          existingObjectiveCount: 0,
          actor: actor!);
    } catch (error, stack) {
      importError = AppErrorMapper.message(AppErrorMapper.map(error, stack));
    }
    if (!mounted) return;
    setState(() => _importing = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(importError == null
            ? 'Obra creada con ${quote.includedItemCount} tareas de la cotización.'
            : 'La obra se creó, pero la cotización no se importó: $importError Puedes cargarla desde el detalle de la obra.')));
    context.pushReplacement('/projects/$id');
  }
}

enum _StructureMode { manual, quote }

class ProjectDetailPage extends ConsumerWidget {
  const ProjectDetailPage({required this.projectId, super.key});
  final String projectId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final project = ref.watch(projectProvider(projectId));
    final user = ref.watch(currentUserProvider);
    return project.when(
        loading: () => const Scaffold(body: AppLoader()),
        error: (e, _) => Scaffold(body: _ErrorBody(message: '$e')),
        data: (item) {
          if (item == null)
            return const Scaffold(body: _EmptyState('La obra ya no existe.'));
          final isAdmin = user?.role == UserRole.admin;
          if (item.isDeleted && !isAdmin)
            return const Scaffold(
                body: _EmptyState('Esta obra fue eliminada.'));
          final editable = user != null &&
              !item.isDeleted &&
              ProjectPolicy.canEditProject(user, item);
          final canManageTeam = user != null &&
              !item.isDeleted &&
              ProjectPolicy.canManageProjectTeam(user, item);
          return Scaffold(
              appBar: AppBar(
                  leading: IconButton(
                      tooltip: 'Volver',
                      icon: const Icon(Icons.arrow_back),
                      onPressed: () {
                        if (Navigator.of(context).canPop()) {
                          Navigator.of(context).pop();
                        } else if (user?.role == UserRole.client) {
                          context.go('/');
                        } else {
                          context.go('/projects');
                        }
                      }),
                  title: Text(item.name),
                  actions: [
                    if (canManageTeam)
                      IconButton(
                          onPressed: () =>
                              context.push('/projects/$projectId/team'),
                          tooltip: 'Gestionar equipo',
                          icon: const Icon(Icons.groups_outlined)),
                    if (editable)
                      IconButton(
                          onPressed: () =>
                              context.push('/projects/$projectId/edit'),
                          icon: const Icon(Icons.edit_outlined)),
                    if (isAdmin && !item.isDeleted)
                      IconButton(
                          onPressed: () => _confirmDelete(context, ref, item),
                          tooltip: 'Eliminar obra',
                          icon: const Icon(Icons.delete_outline))
                  ]),
              body: item.isDeleted
                  ? _DeletedProjectBody(project: item)
                  : _ProjectDetailBody(project: item, editable: editable));
        });
  }
}

Future<void> _confirmDelete(
    BuildContext context, WidgetRef ref, Project project) async {
  final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
              title: const Text('Eliminar obra'),
              content: Text(
                  '¿Eliminar la obra ${project.projectNumber} · ${project.name}?\n\n'
                  'Dejará de verse para gestor, supervisor, trabajadores y cliente. '
                  'Sus datos (tareas, reportes, fotos y finanzas) se conservan y '
                  'podrás restaurarla desde Obras › Eliminadas.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(false),
                    child: const Text('Cancelar')),
                FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: AppColors.danger),
                    onPressed: () => Navigator.of(dialogContext).pop(true),
                    child: const Text('Eliminar')),
              ]));
  if (confirmed != true || !context.mounted) return;
  final ok = await ref.read(projectActionProvider.notifier).softDelete(project);
  if (!context.mounted) return;
  if (ok) {
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Obra eliminada. Puedes restaurarla.')));
    context.go('/projects');
  } else {
    final error = ref.read(projectActionProvider).error;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(error == null
            ? 'No fue posible eliminar la obra.'
            : AppErrorMapper.message(error))));
  }
}

/// Vista de Admin para una obra eliminada: datos básicos y opción de restaurar.
class _DeletedProjectBody extends ConsumerWidget {
  const _DeletedProjectBody({required this.project});
  final Project project;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final action = ref.watch(projectActionProvider);
    final deletedAt = project.deletedAt?.toDate();
    return ListView(padding: const EdgeInsets.all(18), children: [
      AppCard(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Row(children: [
          Icon(Icons.delete_outline, color: AppColors.danger),
          SizedBox(width: 8),
          Text('Obra eliminada',
              style: TextStyle(
                  fontWeight: FontWeight.w800, color: AppColors.danger)),
        ]),
        const SizedBox(height: 8),
        Text(
            'Está oculta para todos los usuarios. Sus datos se conservan.${deletedAt == null ? '' : ' Eliminada el ${_date(deletedAt)}.'}',
            style: const TextStyle(color: AppColors.muted, fontSize: 12)),
      ])),
      const _FormHeading('Información de obra'),
      AppCard(
          child: Column(children: [
        _InfoRow('Obra', project.projectNumber),
        _InfoRow('Conjunto', project.complexName),
        _InfoRow('Dirección', '${project.address}, ${project.city}'),
        _InfoRow('Inicio', _date(project.startDate)),
        _InfoRow('Entrega estimada', _date(project.estimatedEndDate)),
      ])),
      if (action.hasError) _ErrorText(AppErrorMapper.message(action.error!)),
      const SizedBox(height: 16),
      FilledButton.icon(
          onPressed: action.isLoading
              ? null
              : () async {
                  final ok = await ref
                      .read(projectActionProvider.notifier)
                      .restore(project);
                  if (context.mounted && ok)
                    ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Obra restaurada.')));
                },
          icon: const Icon(Icons.restore),
          label: Text(action.isLoading ? 'Restaurando...' : 'Restaurar obra')),
    ]);
  }
}

class _ProjectDetailBody extends ConsumerWidget {
  const _ProjectDetailBody({required this.project, required this.editable});
  final Project project;
  final bool editable;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final members = ref.watch(projectMembersProvider(project.id));
    final user = ref.watch(currentUserProvider);
    final clientReadOnly = user?.role == UserRole.client;
    final canSeeAdministrativeProgress =
        user?.role == UserRole.admin || user?.role == UserRole.manager;
    final isManager = user?.role == UserRole.manager;
    final isWorker = user?.role == UserRole.worker;
    // El Gestor ve una obra simplificada (QA 2026-12-12): sin información de
    // obra, equipo ni valores de la cotización; su sección "Actividades obra" es el
    // avance por objetivo y actividad.
    final showProjectInfo = !isManager;
    // Un trabajador solo consulta las tareas que le fueron asignadas. Esto
    // también permite que las reglas de Firestore autoricen la consulta.
    final objectives = clientReadOnly || !isWorker
        ? const AsyncData<List<ProjectObjective>>([])
        : ref.watch(projectObjectivesProvider(project.id));
    // Existing tasks without activityId stay available during the migration.
    final legacyTasks = clientReadOnly || user?.role == UserRole.worker
        ? const AsyncData<List<ProjectTask>>([])
        : ref.watch(projectTasksProvider(project.id));
    final profiles = <String, UserProfile>{};
    for (final role in UserRole.values) {
      for (final profile
          in ref.watch(activeUsersProvider(role)).valueOrNull ?? []) {
        profiles[profile.uid] = profile;
      }
    }
    return ListView(padding: const EdgeInsets.all(18), children: [
      AppCard(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
              child: Text('Obra ${project.projectNumber}',
                  style: Theme.of(context).textTheme.titleLarge)),
          _StatusBadge(project.status)
        ]),
        const SizedBox(height: 8),
        Text(project.complexName,
            style: const TextStyle(fontWeight: FontWeight.w800)),
        Text('${project.address}, ${project.city}',
            style: const TextStyle(color: AppColors.muted)),
        if (canSeeAdministrativeProgress)
          ProjectActivitiesProgressSummary(project: project),
      ])),
      if (showProjectInfo) const _FormHeading('Información de obra'),
      if (showProjectInfo)
        AppCard(
            child: Column(children: [
          _InfoRow('Inicio', _date(project.startDate)),
          _InfoRow('Entrega estimada', _date(project.estimatedEndDate)),
          if (project.executionBusinessDays != null)
            _InfoRow('Plazo', '${project.executionBusinessDays} días hábiles'),
          // budgetAmount is legacy and intentionally not displayed: its meaning
          // cannot be classified as internal or commercial safely.
          _InfoRow(
              project.supervisors.length > 1 ? 'Supervisores' : 'Supervisor',
              project.supervisors.isEmpty
                  ? 'Pendiente de asignación'
                  : project.supervisors
                      .map((id) => profiles[id]?.fullName ?? id)
                      .join(', ')),
          if (user?.role == UserRole.admin)
            _InfoRow(
                project.managers.length > 1 ? 'Gestores' : 'Gestor',
                project.managers.isEmpty
                    ? 'Gestor pendiente de asignación'
                    : project.managers
                        .map((id) => profiles[id]?.fullName ?? id)
                        .join(', '))
        ])),
      if (!clientReadOnly && showProjectInfo) const _FormHeading('Equipo'),
      if (!clientReadOnly && showProjectInfo)
        members.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => _ErrorText(AppErrorMapper.message(e)),
            data: (list) => AppCard(
                child: Column(
                    children: list
                        .map((m) => _InfoRow(_memberLabel(m.role),
                            profiles[m.userId]?.fullName ?? m.userId))
                        .toList()))),
      // Información financiera: solo Admin (QA 2026-12-12).
      if (user?.role == UserRole.admin)
        ProjectFinancialsSummaryCard(projectId: project.id),
      if (user?.role == UserRole.admin) ProjectQuoteSection(project: project),
      if (!clientReadOnly && !isWorker)
        ProjectProgressTree(
            project: project,
            title: isManager ? 'Actividades obra' : 'Objetivos y actividades'),
      if (user?.role == UserRole.admin)
        ClientStatusPublicationCard(project: project),
      if (user?.role == UserRole.admin || user?.role == UserRole.manager)
        ClientGalleryManagementSection(project: project),
      if (user?.role == UserRole.admin || user?.role == UserRole.manager)
        ProjectTimelineSection(projectId: project.id),
      if (isWorker)
        Text('Objetivos', style: Theme.of(context).textTheme.titleMedium),
      if (isWorker)
        objectives.when(
            loading: () => const AppLoader(),
            error: (e, _) => _ErrorText(AppErrorMapper.message(e)),
            data: (list) => list.isEmpty
                ? const _EmptyState('No hay objetivos registrados.')
                : Column(
                    children: list
                        .map((objective) => Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: AppCard(
                                  child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                onTap: () => context.push(
                                    '/projects/${project.id}/objectives/${objective.id}'),
                                title: Text(objective.title),
                                subtitle: Text(objective.status.label),
                                trailing: const Icon(Icons.chevron_right),
                              )),
                            ))
                        .toList())),
      if (!clientReadOnly)
        legacyTasks.when(
            loading: () => const SizedBox.shrink(),
            error: (_, __) => const SizedBox.shrink(),
            data: (items) {
              final legacy =
                  items.where((task) => task.activityId == null).toList();
              return legacy.isEmpty
                  ? const SizedBox.shrink()
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                          const _FormHeading('Tareas heredadas'),
                          ...legacy.map((task) => _TaskCard(
                              project: project,
                              task: task,
                              editable: editable)),
                        ]);
            }),
      if (editable)
        Padding(
            padding: const EdgeInsets.only(top: 16),
            child: OutlinedButton(
                onPressed: project.progressPercentage == 100 &&
                        project.status != ProjectStatus.completed
                    ? () => _completeProject(context, ref)
                    : null,
                child: const Text('Finalizar obra')))
    ]);
  }

  Future<void> _completeProject(BuildContext context, WidgetRef ref) async {
    final ok = await ref
        .read(projectActionProvider.notifier)
        .update(project, {'status': ProjectStatus.completed.value});
    if (context.mounted && !ok)
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'No puedes finalizar la obra mientras existan tareas pendientes.')));
  }
}

/// Avance de la actividad: "X % · N de M tareas terminadas".
class _ActivityProgress extends StatelessWidget {
  const _ActivityProgress({required this.activity, required this.tasks});
  final ProjectActivity activity;
  final List<ProjectTask> tasks;
  @override
  Widget build(BuildContext context) {
    final progress =
        InternalProgressCalculation.activityDisplayProgress(activity, tasks);
    final active =
        tasks.where((task) => task.status != TaskStatus.cancelled).toList();
    final done =
        active.where((task) => task.status == TaskStatus.completed).length;
    return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          LinearProgressIndicator(
              value: progress.clamp(0, 100) / 100,
              minHeight: 8,
              borderRadius: BorderRadius.circular(8),
              backgroundColor: AppColors.soft,
              valueColor: const AlwaysStoppedAnimation(AppColors.accent)),
          const SizedBox(height: 6),
          Text(
              '${progress.clamp(0, 100).round()} % · $done de ${active.length} tareas terminadas',
              style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        ]));
  }
}

/// Último avance reportado por el trabajador y en qué etapa de revisión va
/// (supervisor, gestor, admin). Tocar la tarjeta abre todos los avances.
class _LastReportLine extends ConsumerWidget {
  const _LastReportLine({required this.taskId});
  final String taskId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reports =
        ref.watch(taskProgressReportsProvider(taskId)).valueOrNull ?? const [];
    if (reports.isEmpty)
      return const Text('Sin avances reportados',
          style: TextStyle(fontSize: 11, color: AppColors.muted));
    final last = reports.first;
    final pending = reports
        .where((report) =>
            report.status != TaskProgressReportStatus.approved &&
            report.status != TaskProgressReportStatus.rejected)
        .length;
    return Text(
        'Último avance ${_date(last.workDate)}: ${last.status.label}'
        '${reports.length > 1 ? ' · ${reports.length} avances' : ''}'
        '${pending > 0 ? ' · $pending por revisar' : ''}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: pending > 0 ? AppColors.accent : AppColors.muted));
  }
}

class _TaskCard extends ConsumerWidget {
  const _TaskCard(
      {required this.project,
      required this.task,
      required this.editable,
      this.showProgress = false});
  final Project project;
  final ProjectTask task;
  final bool editable;
  final bool showProgress;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: InkWell(
          onTap: () => context.push('/projects/${project.id}/tasks/${task.id}'),
          child: AppCard(
              child: Row(children: [
            Icon(
                task.status == TaskStatus.completed
                    ? Icons.check_circle
                    : Icons.radio_button_unchecked,
                color: task.status == TaskStatus.completed
                    ? AppColors.green
                    : AppColors.muted),
            const SizedBox(width: 10),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(task.title,
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 3),
                  Text(
                      '${task.priority.label} · vence ${_date(task.dueDate)}${task.scheduledStart == null ? '' : ' · ${_dateTime(task.scheduledStart!.toDate())}${task.scheduledEnd == null ? '' : ' - ${_time(task.scheduledEnd!.toDate())}'}'} · ${task.status.label}',
                      style: const TextStyle(
                          fontSize: 11, color: AppColors.muted)),
                  if (showProgress) ...[
                    const SizedBox(height: 6),
                    Row(children: [
                      Expanded(
                          child: LinearProgressIndicator(
                              value: (task.status == TaskStatus.completed
                                          ? 100
                                          : task.progressPercentage)
                                      .clamp(0, 100) /
                                  100,
                              minHeight: 5,
                              borderRadius: BorderRadius.circular(8),
                              backgroundColor: AppColors.soft,
                              valueColor: const AlwaysStoppedAnimation(
                                  AppColors.accent))),
                      const SizedBox(width: 8),
                      Text(
                          '${(task.status == TaskStatus.completed ? 100 : task.progressPercentage).clamp(0, 100).round()} %',
                          style: const TextStyle(
                              fontSize: 11, fontWeight: FontWeight.w700)),
                    ]),
                    const SizedBox(height: 4),
                    _LastReportLine(taskId: task.id),
                  ],
                ])),
            if (editable)
              PopupMenuButton<TaskStatus>(
                  onSelected: (status) => ref
                      .read(projectActionProvider.notifier)
                      .changeTaskStatus(project, task, status),
                  itemBuilder: (_) => [
                        if (task.status != TaskStatus.completed &&
                            (task.activityId != null ||
                                task.progressPercentage == 100))
                          const PopupMenuItem(
                              value: TaskStatus.completed,
                              child: Text('Marcar terminada')),
                        if (task.status == TaskStatus.completed)
                          const PopupMenuItem(
                              value: TaskStatus.inProgress,
                              child: Text('Reabrir')),
                        if (task.status != TaskStatus.cancelled)
                          const PopupMenuItem(
                              value: TaskStatus.cancelled,
                              child: Text('Cancelar'))
                      ])
          ]))));
}

class ProjectEditPage extends ConsumerStatefulWidget {
  const ProjectEditPage({required this.projectId, super.key});
  final String projectId;
  @override
  ConsumerState<ProjectEditPage> createState() => _ProjectEditPageState();
}

class _ProjectEditPageState extends ConsumerState<ProjectEditPage> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _number = TextEditingController();
  late final TextEditingController _name = TextEditingController();
  late final TextEditingController _complex = TextEditingController();
  late final TextEditingController _address = TextEditingController();
  late final TextEditingController _city = TextEditingController();
  final _businessDays = TextEditingController();
  bool _loaded = false;
  DateTime? _start;
  @override
  void dispose() {
    for (final c in [
      _number,
      _name,
      _complex,
      _address,
      _city,
      _businessDays
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final project = ref.watch(projectProvider(widget.projectId)).valueOrNull;
    final user = ref.watch(currentUserProvider);
    if (project == null || user == null)
      return const Scaffold(body: AppLoader());
    if (!ProjectPolicy.canEditProject(user, project))
      return const Scaffold(
          body: _EmptyState('No tienes permiso para editar esta obra.'));
    if (!_loaded) {
      _loaded = true;
      _number.text = project.projectNumber;
      _name.text = project.name;
      _complex.text = project.complexName;
      _address.text = project.address;
      _city.text = project.city;
      _start = DateUtils.dateOnly(project.startDate);
      // Obras antiguas sin plazo registrado: se deduce de sus fechas.
      _businessDays.text =
          '${project.executionBusinessDays ?? ColombianBusinessDays.count(project.startDate, project.estimatedEndDate)}';
    }
    final action = ref.watch(projectActionProvider);
    return Scaffold(
        appBar: AppBar(title: const Text('Editar obra')),
        body: Form(
            key: _form,
            child: ListView(padding: const EdgeInsets.all(18), children: [
              const _RequiredFieldsNote(),
              const SizedBox(height: 14),
              if (user.role == UserRole.admin)
                _numericField(_number, 'NÚMERO DE OBRA'),
              _field(_name, 'NOMBRE DE LA OBRA'),
              _field(_complex, 'CONJUNTO'),
              _field(_address, 'DIRECCIÓN'),
              CityField(controller: _city),
              _DateRow(
                  label: 'Inicio *',
                  value: _start!,
                  onChanged: (d) => setState(() => _start = d)),
              BusinessDaysField(
                  controller: _businessDays,
                  start: _start!,
                  onChanged: () => setState(() {})),
              const SizedBox(height: 12),
              DropdownButtonFormField<ProjectStatus>(
                  initialValue: _status ?? project.status,
                  decoration: const InputDecoration(labelText: 'ESTADO'),
                  items: ProjectStatus.values
                      .map((s) =>
                          DropdownMenuItem(value: s, child: Text(s.label)))
                      .toList(),
                  onChanged: (s) => setState(() => _status = s)),
              if (action.hasError)
                _ErrorText(AppErrorMapper.message(action.error!)),
              const SizedBox(height: 12),
              FilledButton(
                  onPressed: action.isLoading ? null : () => _save(project),
                  child: const Text('Guardar cambios'))
            ])));
  }

  ProjectStatus? _status;
  Future<void> _save(Project project) async {
    if (!_form.currentState!.validate()) return;
    final status = _status ?? project.status;
    if (status == ProjectStatus.completed &&
        project.progressPercentage != 100) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'No puedes finalizar la obra mientras existan tareas pendientes.')));
      return;
    }
    final changes = <String, dynamic>{
      if (ref.read(currentUserProvider)?.role == UserRole.admin)
        'projectNumber': _number.text.trim(),
      'name': _name.text.trim(),
      'complexName': _complex.text.trim(),
      'address': _address.text.trim(),
      'city': _city.text.trim(),
      'startDate': Timestamp.fromDate(_start!),
      'estimatedEndDate': Timestamp.fromDate(
          BusinessDaysField.endDate(_start!, _businessDays.text)!),
      'executionBusinessDays': int.parse(_businessDays.text.trim()),
      'status': status.value
    };
    final ok =
        await ref.read(projectActionProvider.notifier).update(project, changes);
    if (mounted && ok) context.pop();
  }
}

class ProjectObjectivePage extends ConsumerWidget {
  const ProjectObjectivePage(
      {required this.projectId, required this.objectiveId, super.key});
  final String projectId, objectiveId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final project = ref.watch(projectProvider(projectId)).valueOrNull;
    final objective =
        ref.watch(projectObjectiveProvider(objectiveId)).valueOrNull;
    if (project == null ||
        objective == null ||
        objective.projectId != projectId)
      return const Scaffold(body: AppLoader());
    final editable = ref.watch(currentUserProvider) is UserProfile &&
        ProjectPolicy.canManageTasks(ref.watch(currentUserProvider)!, project);
    final activities = ref.watch(projectActivitiesProvider(
        (objectiveId: objectiveId, projectId: projectId)));
    final user = ref.watch(currentUserProvider);
    final canDelete = user != null &&
        !project.isDeleted &&
        ProjectPolicy.canDeleteObjective(user);
    return Scaffold(
        appBar: AppBar(title: const Text('Objetivo'), actions: [
          if (canDelete)
            IconButton(
                tooltip: 'Eliminar objetivo',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _confirmDeleteObjective(
                    context, ref, project, objective,
                    activityCount: activities.valueOrNull?.length)),
        ]),
        body: ListView(padding: const EdgeInsets.all(18), children: [
          AppCard(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(objective.title,
                    style: Theme.of(context).textTheme.titleLarge),
                if (objective.description.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(objective.description)
                ],
                const SizedBox(height: 8),
                _Tag(objective.status.label),
              ])),
          Row(children: [
            Text('Actividades', style: Theme.of(context).textTheme.titleMedium),
            const Spacer(),
            if (editable)
              TextButton.icon(
                  onPressed: () => context.push(
                      '/projects/$projectId/objectives/$objectiveId/activities/new'),
                  icon: const Icon(Icons.add),
                  label: const Text('Agregar'))
          ]),
          activities.when(
              loading: () => const AppLoader(),
              error: (e, _) => _ErrorText(AppErrorMapper.message(e)),
              data: (items) => items.isEmpty
                  ? const _EmptyState('No hay actividades registradas.')
                  : Column(
                      children: items
                          .map((activity) => Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: AppCard(
                                  child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(activity.title),
                                subtitle: Text(activity.status.label),
                                onTap: () => context.push(
                                    '/projects/$projectId/objectives/$objectiveId/activities/${activity.id}'),
                                trailing: const Icon(Icons.chevron_right),
                              ))))
                          .toList())),
        ]));
  }
}

Future<void> _confirmDeleteObjective(BuildContext context, WidgetRef ref,
    Project project, ProjectObjective objective,
    {int? activityCount}) async {
  final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
              title: const Text('Eliminar objetivo'),
              content: Text('¿Eliminar el objetivo "${objective.title}"'
                  '${activityCount == null || activityCount == 0 ? '' : ' y sus $activityCount actividades'}?\n\n'
                  'Solo se puede eliminar si no tiene tareas. Esta acción no se puede deshacer. '
                  'Al terminar, revisa los pesos de los objetivos restantes.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(false),
                    child: const Text('Cancelar')),
                FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: AppColors.danger),
                    onPressed: () => Navigator.of(dialogContext).pop(true),
                    child: const Text('Eliminar')),
              ]));
  if (confirmed != true || !context.mounted) return;
  final router = GoRouter.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final ok = await ref
      .read(projectActionProvider.notifier)
      .deleteObjective(project, objective);
  if (ok) {
    messenger
        .showSnackBar(const SnackBar(content: Text('Objetivo eliminado.')));
    router.go('/projects/${project.id}');
  } else {
    final error = ref.read(projectActionProvider).error;
    messenger.showSnackBar(SnackBar(
        content: Text(error == null
            ? 'No fue posible eliminar el objetivo.'
            : AppErrorMapper.message(error))));
  }
}

class ProjectActivityPage extends ConsumerWidget {
  const ProjectActivityPage(
      {required this.projectId,
      required this.objectiveId,
      required this.activityId,
      super.key});
  final String projectId, objectiveId, activityId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final project = ref.watch(projectProvider(projectId)).valueOrNull;
    final activity = ref.watch(projectActivityProvider(activityId)).valueOrNull;
    if (project == null ||
        activity == null ||
        activity.projectId != projectId ||
        activity.objectiveId != objectiveId)
      return const Scaffold(body: AppLoader());
    final user = ref.watch(currentUserProvider);
    final editable =
        user != null && ProjectPolicy.canManageTasks(user, project);
    final tasks = user?.role == UserRole.worker
        ? ref.watch(myActivityTasksProvider(
            (activityId: activityId, projectId: projectId)))
        : ref.watch(activityTasksProvider(
            (activityId: activityId, projectId: projectId)));
    return Scaffold(
        appBar: AppBar(title: const Text('Actividad')),
        body: ListView(padding: const EdgeInsets.all(18), children: [
          AppCard(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(activity.title,
                    style: Theme.of(context).textTheme.titleLarge),
                if (activity.description.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(activity.description)
                ],
                const SizedBox(height: 8),
                _Tag(activity.status.label),
                if (user?.role == UserRole.admin ||
                    user?.role == UserRole.manager)
                  _ActivityProgress(
                      activity: activity, tasks: tasks.valueOrNull ?? const []),
              ])),
          if (user?.role == UserRole.admin) ...[
            const SizedBox(height: 12),
            ClientMilestonePublicationCard(
                project: project, activity: activity),
          ],
          Row(children: [
            Text('Tareas', style: Theme.of(context).textTheme.titleMedium),
            const Spacer(),
            if (editable)
              TextButton.icon(
                  onPressed: () => context.push(
                      '/projects/$projectId/objectives/$objectiveId/activities/$activityId/tasks/new'),
                  icon: const Icon(Icons.add),
                  label: const Text('Agregar tarea'))
          ]),
          tasks.when(
              loading: () => const AppLoader(),
              error: (e, _) => _ErrorText(AppErrorMapper.message(e)),
              data: (items) => items.isEmpty
                  ? const _EmptyState('No hay tareas registradas.')
                  : Column(
                      children: items
                          .map((task) => _TaskCard(
                              project: project,
                              task: task,
                              editable: editable,
                              showProgress: user?.role != UserRole.worker))
                          .toList())),
        ]));
  }
}

class ObjectiveFormPage extends ConsumerStatefulWidget {
  const ObjectiveFormPage({required this.projectId, super.key});
  final String projectId;
  @override
  ConsumerState<ObjectiveFormPage> createState() => _ObjectiveFormPageState();
}

class _ObjectiveFormPageState extends ConsumerState<ObjectiveFormPage> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _weight = TextEditingController();
  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _weight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final project = ref.watch(projectProvider(widget.projectId)).valueOrNull;
    final action = ref.watch(projectActionProvider);
    if (project == null) return const Scaffold(body: AppLoader());
    return Scaffold(
        appBar: AppBar(title: const Text('Nuevo objetivo')),
        body: Form(
            key: _form,
            child: ListView(padding: const EdgeInsets.all(18), children: [
              _field(_title, 'TÍTULO'),
              _field(_description, 'DESCRIPCIÓN', lines: 3),
              _weightField(_weight, 'PESO EN LA OBRA %'),
              if (action.hasError)
                _ErrorText(AppErrorMapper.message(action.error!)),
              FilledButton(
                  onPressed: action.isLoading
                      ? null
                      : () async {
                          if (!_form.currentState!.validate()) return;
                          final ok = await ref
                              .read(projectActionProvider.notifier)
                              .createObjective(
                                  project,
                                  ProjectObjectiveDraft(
                                      title: _title.text,
                                      description: _description.text,
                                      weight: _numberOrNull(_weight.text)));
                          if (context.mounted && ok) context.pop();
                        },
                  child: const Text('Crear objetivo')),
            ])));
  }
}

class ActivityFormPage extends ConsumerStatefulWidget {
  const ActivityFormPage(
      {required this.projectId, required this.objectiveId, super.key});
  final String projectId, objectiveId;
  @override
  ConsumerState<ActivityFormPage> createState() => _ActivityFormPageState();
}

class _ActivityFormPageState extends ConsumerState<ActivityFormPage> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _weight = TextEditingController();
  bool _fromCatalog = true;
  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _weight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final project = ref.watch(projectProvider(widget.projectId)).valueOrNull;
    final objective =
        ref.watch(projectObjectiveProvider(widget.objectiveId)).valueOrNull;
    final action = ref.watch(projectActionProvider);
    if (project == null || objective == null)
      return const Scaffold(body: AppLoader());
    final selection = ref.watch(selectedActivityTemplateIdsProvider(
        '${widget.projectId}/${widget.objectiveId}'));
    final activeTemplates = ref.watch(activeActivityTemplatesProvider);
    final activities = ref.watch(projectActivitiesProvider(
        (objectiveId: widget.objectiveId, projectId: widget.projectId)));
    final existingTemplateIds = (activities.valueOrNull ?? const [])
        .map((activity) => activity.templateId)
        .whereType<String>()
        .toSet();
    final catalogueSelector = activeTemplates.when(
        loading: () => const AppLoader(),
        error: (error, _) => _ErrorText(AppErrorMapper.message(error)),
        data: (templates) {
          final available = templates
              .where((template) => !existingTemplateIds.contains(template.id))
              .toList();
          if (available.isEmpty) {
            return const _EmptyState(
                'No hay plantillas activas disponibles para este objetivo.');
          }
          return Column(children: [
            const Text('Selecciona una o varias actividades estándar.'),
            ...available.map((template) => CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: selection.contains(template.id),
                  title: Text(template.name),
                  subtitle: template.description.isEmpty
                      ? null
                      : Text(template.description),
                  onChanged: (selected) {
                    final next = {...selection};
                    selected == true
                        ? next.add(template.id)
                        : next.remove(template.id);
                    ref
                        .read(selectedActivityTemplateIdsProvider(
                                '${widget.projectId}/${widget.objectiveId}')
                            .notifier)
                        .state = next;
                  },
                )),
          ]);
        });
    return Scaffold(
        appBar: AppBar(title: const Text('Agregar actividad')),
        body: Form(
            key: _form,
            child: ListView(padding: const EdgeInsets.all(18), children: [
              SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, label: Text('Del catálogo')),
                    ButtonSegment(value: false, label: Text('Personalizada')),
                  ],
                  selected: {
                    _fromCatalog
                  },
                  onSelectionChanged: (value) =>
                      setState(() => _fromCatalog = value.first)),
              if (_fromCatalog) catalogueSelector,
              _field(_title, 'TÍTULO'),
              _field(_description, 'DESCRIPCIÓN', lines: 3),
              if (!_fromCatalog) _weightField(_weight, 'PESO EN EL OBJETIVO %'),
              if (action.hasError)
                _ErrorText(AppErrorMapper.message(action.error!)),
              FilledButton(
                  onPressed: action.isLoading
                      ? null
                      : () async {
                          if (!_fromCatalog && !_form.currentState!.validate())
                            return;
                          final ok = _fromCatalog
                              ? await ref
                                  .read(projectActionProvider.notifier)
                                  .addTemplatesToObjective(
                                      project, objective, selection)
                              : await ref
                                  .read(projectActionProvider.notifier)
                                  .createCustomActivity(
                                      project,
                                      objective,
                                      ProjectActivityDraft(
                                          title: _title.text,
                                          description: _description.text,
                                          weight: _numberOrNull(_weight.text)));
                          if (context.mounted && ok) context.pop();
                        },
                  child: const Text('Crear actividad')),
            ])));
  }
}

class TaskFormPage extends ConsumerStatefulWidget {
  const TaskFormPage(
      {required this.projectId,
      required this.objectiveId,
      required this.activityId,
      super.key});
  final String projectId, objectiveId, activityId;
  @override
  ConsumerState<TaskFormPage> createState() => _TaskFormPageState();
}

class _TaskFormPageState extends ConsumerState<TaskFormPage> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _weight = TextEditingController();
  final _assigned = <String>{};
  DateTime _due = DateTime.now().add(const Duration(days: 7));
  DateTime? _scheduledStart;
  DateTime? _scheduledEnd;
  TaskPriority _priority = TaskPriority.medium;
  final _adminOptions = TaskAdminOptionsValue();
  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _weight.dispose();
    _adminOptions.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final project = ref.watch(projectProvider(widget.projectId)).valueOrNull;
    final members =
        ref.watch(projectMembersProvider(widget.projectId)).valueOrNull ?? [];
    if (project == null) return const Scaffold(body: AppLoader());
    final workers = ref
            .watch(projectAssignableUsersProvider(
                (projectId: project.id, role: UserRole.worker)))
            .valueOrNull ??
        [];
    final user = ref.watch(currentUserProvider);
    final allowed = user != null && ProjectPolicy.canManageTasks(user, project);
    if (!allowed)
      return const Scaffold(
          body: _EmptyState('No tienes permiso para crear tareas.'));
    final selectable = workers
        .where((u) => members.any((m) =>
            m.isActive &&
            m.role == ProjectMemberRole.worker &&
            m.userId == u.uid))
        .toList();
    final action = ref.watch(projectActionProvider);
    return Scaffold(
        appBar: AppBar(title: const Text('Nueva tarea')),
        body: Form(
            key: _form,
            child: ListView(padding: const EdgeInsets.all(18), children: [
              _field(_title, 'TÍTULO'),
              _field(_description, 'DESCRIPCIÓN', lines: 4),
              _weightField(_weight, 'PESO EN LA ACTIVIDAD %'),
              _DateRow(
                  label: 'Fecha límite',
                  value: _due,
                  onChanged: (d) => setState(() => _due = d)),
              _DateTimeRow(
                  label: 'Inicio programado (opcional)',
                  value: _scheduledStart,
                  onChanged: (d) => setState(() => _scheduledStart = d)),
              _DateTimeRow(
                  label: 'Fin programado (opcional)',
                  value: _scheduledEnd,
                  onChanged: (d) => setState(() => _scheduledEnd = d)),
              _PrioritySelector(
                  value: _priority,
                  onChanged: (p) => setState(() => _priority = p)),
              _PersonSelector(
                  title: 'Trabajadores asignados (opcional)',
                  users: selectable,
                  selected: _assigned,
                  onChanged: () => setState(() {})),
              if (user.role == UserRole.admin)
                TaskAdminOptions(
                    value: _adminOptions, onChanged: () => setState(() {})),
              if (action.hasError)
                _ErrorText(AppErrorMapper.message(action.error!)),
              const SizedBox(height: 10),
              FilledButton(
                  onPressed: action.isLoading
                      ? null
                      : () async {
                          if (!_form.currentState!.validate()) return;
                          final isAdmin = user.role == UserRole.admin;
                          final ok = await ref
                              .read(projectActionProvider.notifier)
                              .createTask(
                                  project,
                                  TaskDraft(
                                      title: _title.text,
                                      description: _description.text,
                                      assignedUserIds: _assigned.toList(),
                                      priority: _priority,
                                      dueDate: _due,
                                      scheduledStart: _scheduledStart,
                                      scheduledEnd: _scheduledEnd,
                                      weight: _numberOrNull(_weight.text),
                                      objectiveId: widget.objectiveId,
                                      activityId: widget.activityId,
                                      hiddenFromManagers: isAdmin &&
                                          !_adminOptions.visibleToManagers,
                                      hiddenFromSupervisors: isAdmin &&
                                          !_adminOptions.visibleToSupervisors,
                                      workerPayAmount: isAdmin
                                          ? _adminOptions.payAmount
                                          : null),
                                  selectable.map((u) => u.uid).toList());
                          if (!context.mounted || !ok) return;
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content: Text(
                                  'Tarea "${_title.text.trim()}" creada.')));
                          context.pop();
                        },
                  child: const Text('Crear tarea'))
            ])));
  }
}

class TaskDetailPage extends ConsumerWidget {
  const TaskDetailPage(
      {required this.projectId, required this.taskId, super.key});
  final String projectId, taskId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final taskState = ref.watch(taskProvider(taskId));
    final user = ref.watch(currentUserProvider);
    final isWorker = user?.role == UserRole.worker;
    if (taskState.hasError) {
      return Scaffold(
        appBar: AppBar(title: const Text('Detalle de tarea')),
        body: AppErrorState(
          error: taskState.error!,
          title: 'No fue posible abrir esta tarea.',
          onRetry: () => ref.invalidate(taskProvider(taskId)),
        ),
      );
    }
    final task = taskState.valueOrNull;
    if (task == null) {
      return taskState.isLoading
          ? const Scaffold(body: AppLoader())
          : Scaffold(
              appBar: AppBar(title: const Text('Detalle de tarea')),
              body: const AppErrorState(
                error: 'No tienes permiso para consultar esta tarea.',
                title: 'Tarea no disponible.',
              ),
            );
    }
    final projectState =
        isWorker ? null : ref.watch(projectProvider(projectId));
    if (projectState?.hasError == true) {
      return Scaffold(
        appBar: AppBar(title: const Text('Detalle de tarea')),
        body: AppErrorState(
          error: projectState!.error!,
          title: 'No fue posible abrir la obra de esta tarea.',
          onRetry: () => ref.invalidate(projectProvider(projectId)),
        ),
      );
    }
    final project = projectState?.valueOrNull;
    if (!isWorker && project == null) return const Scaffold(body: AppLoader());
    final editable = !isWorker &&
        user != null &&
        ProjectPolicy.canManageTasks(user, project!);
    final objective = isWorker || task.objectiveId == null
        ? null
        : ref.watch(projectObjectiveProvider(task.objectiveId!)).valueOrNull;
    final activity = isWorker || task.activityId == null
        ? null
        : ref.watch(projectActivityProvider(task.activityId!)).valueOrNull;
    return Scaffold(
        appBar: AppBar(title: const Text('Detalle de tarea'), actions: [
          if (editable)
            IconButton(
                tooltip: 'Editar tarea',
                onPressed: () =>
                    context.push('/projects/$projectId/tasks/$taskId/edit'),
                icon: const Icon(Icons.edit_outlined))
        ]),
        body: ListView(padding: const EdgeInsets.all(18), children: [
          AppCard(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(task.title, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 7),
                Text(
                    isWorker
                        ? (task.projectName ?? 'Obra asignada')
                        : project!.name,
                    style: const TextStyle(color: AppColors.muted)),
                if (isWorker || objective != null || activity != null) ...[
                  const SizedBox(height: 4),
                  Text(
                      isWorker
                          ? '${task.objectiveTitle ?? 'Objetivo'} · ${task.activityTitle ?? 'Actividad'}'
                          : '${objective?.title ?? 'Objetivo'} · ${activity?.title ?? 'Actividad'}',
                      style: const TextStyle(
                          color: AppColors.muted, fontSize: 12)),
                ],
                const SizedBox(height: 12),
                Wrap(spacing: 7, children: [
                  _Tag(task.priority.label),
                  _Tag(task.status.label),
                  _Tag('Vence ${_date(task.dueDate)}')
                ]),
                if (task.scheduledStart != null) ...[
                  const SizedBox(height: 10),
                  Text(
                      'Programación: ${_dateTime(task.scheduledStart!.toDate())}${task.scheduledEnd == null ? '' : ' - ${_dateTime(task.scheduledEnd!.toDate())}'}',
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.muted)),
                ],
                if (user?.role != UserRole.worker) ...[
                  const SizedBox(height: 12),
                  LinearProgressIndicator(
                      value: task.progressPercentage / 100,
                      minHeight: 8,
                      borderRadius: BorderRadius.circular(8),
                      backgroundColor: AppColors.soft,
                      valueColor:
                          const AlwaysStoppedAnimation(AppColors.accent)),
                  const SizedBox(height: 5),
                  Text('${task.progressPercentage}% de avance',
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.muted)),
                ],
                const SizedBox(height: 14),
                Text(task.description)
              ])),
          if (!isWorker && task.activityId == null)
            TaskObjectivesSection(
                project: project!, task: task, editable: editable),
          if (user?.role != UserRole.client)
            TaskHistorySection(taskId: task.id),
          if (user?.role != UserRole.client) TaskProgressHistory(task: task),
          if (user?.role != UserRole.client) TaskCommentsSection(task: task),
          if (user?.role == UserRole.worker &&
              task.assignedUserIds.contains(user?.uid) &&
              task.status != TaskStatus.completed &&
              task.status != TaskStatus.cancelled)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: FilledButton.icon(
                onPressed: () => context.push(
                    '/projects/$projectId/tasks/$taskId/progress-reports/new'),
                icon: const Icon(Icons.add_a_photo_outlined),
                label: const Text('Registrar avance'),
              ),
            ),
          if (editable && task.status != TaskStatus.completed)
            FilledButton(
                onPressed: task.activityId != null ||
                        task.progressPercentage == 100
                    ? () => ref
                        .read(projectActionProvider.notifier)
                        .changeTaskStatus(project, task, TaskStatus.completed)
                    : null,
                child: const Text('Marcar como terminada'))
        ]));
  }
}

class TasksPage extends ConsumerWidget {
  const TasksPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    if (user?.role == UserRole.admin) {
      return const ProjectsPage();
    }
    if (user?.role == UserRole.supervisor) {
      return const _SupervisorTasksPage();
    }
    if (user?.role == UserRole.manager) {
      return const _SupervisorTasksPage();
    }
    if (user?.role == UserRole.worker) return const _WorkerTasksPage();
    final tasks = ref.watch(myTasksProvider);
    final projects = user?.role == UserRole.worker
        ? const <Project>[]
        : ref.watch(projectsProvider).valueOrNull ?? const <Project>[];
    final projectsById = {for (final project in projects) project.id: project};
    return AppNavigationScaffold(
      title: 'Mis tareas',
      body: tasks.when(
        loading: () => const AppLoader(),
        error: (e, _) => _ErrorBody(message: '$e'),
        data: (items) => items.isEmpty
            ? const _EmptyState('No tienes tareas asignadas.')
            : ListView(
                padding: const EdgeInsets.all(18),
                children: items.map((task) {
                  final project = projectsById[task.projectId];
                  return AppCard(
                      child: ListTile(
                          onTap: () => context.push(
                              '/projects/${task.projectId}/tasks/${task.id}'),
                          contentPadding: EdgeInsets.zero,
                          title: Text(task.title),
                          subtitle: Text(
                              'Obra ${task.projectNumber ?? project?.projectNumber ?? task.projectId} · ${task.projectName ?? project?.name ?? 'Obra asignada'}\n${task.status.label} · ${_date(task.dueDate)}'),
                          isThreeLine: true,
                          trailing: _Tag(task.priority.label)));
                }).toList()),
      ),
    );
  }
}

/// "Mis tareas" del trabajador agrupadas por obra. Muestra también las obras
/// donde está asignado aunque aún no tenga tareas (QA 2026-12-12).
class _WorkerTasksPage extends ConsumerWidget {
  const _WorkerTasksPage();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasks = ref.watch(myTasksProvider);
    final projects = ref.watch(workerProjectsProvider).valueOrNull ??
        const <ClientProject>[];
    return AppNavigationScaffold(
      title: 'Mis tareas',
      body: tasks.when(
        loading: () => const AppLoader(),
        error: (e, stack) => AppErrorState(
            error: e,
            title: 'No fue posible cargar tus tareas.',
            onRetry: () => ref.invalidate(myTasksProvider)),
        data: (items) {
          final byProject = <String, List<ProjectTask>>{};
          for (final task in items) {
            (byProject[task.projectId] ??= []).add(task);
          }
          final names = {for (final p in projects) p.id: p};
          final ids = [
            ...projects.map((p) => p.id),
            ...byProject.keys.where((id) => !names.containsKey(id)),
          ];
          if (ids.isEmpty) {
            return const _EmptyState(
                'Aún no estás asignado a ninguna obra ni tienes tareas.');
          }
          return ListView(padding: const EdgeInsets.all(18), children: [
            for (final id in ids) ...[
              Builder(builder: (context) {
                final info = names[id];
                final first = byProject[id]?.firstOrNull;
                final number =
                    info?.projectNumber ?? first?.projectNumber ?? '';
                final name =
                    info?.name ?? first?.projectName ?? 'Obra asignada';
                return Padding(
                  padding: const EdgeInsets.only(top: 10, bottom: 6),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(number.isEmpty ? name : 'Obra $number · $name',
                            style: Theme.of(context).textTheme.titleMedium),
                        if (info != null)
                          Text('${info.complexName} · ${info.city}',
                              style: const TextStyle(
                                  fontSize: 12, color: AppColors.muted)),
                      ]),
                );
              }),
              if ((byProject[id] ?? const []).isEmpty)
                const AppCard(
                    child: Text('Aún no tienes tareas asignadas en esta obra.',
                        style: TextStyle(color: AppColors.muted)))
              else
                for (final task in byProject[id]!)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: AppCard(
                        child: ListTile(
                            onTap: () => context.push(
                                '/projects/${task.projectId}/tasks/${task.id}'),
                            contentPadding: EdgeInsets.zero,
                            title: Text(task.title),
                            subtitle: Text(
                                '${task.activityTitle ?? ''}${task.activityTitle == null ? '' : '\n'}${task.status.label} · vence ${_date(task.dueDate)}'),
                            isThreeLine: task.activityTitle != null,
                            trailing: _Tag(task.priority.label))),
                  ),
            ],
          ]);
        },
      ),
    );
  }
}

class _SupervisorTasksPage extends ConsumerWidget {
  const _SupervisorTasksPage();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final projects = ref.watch(projectsProvider);
    return AppNavigationScaffold(
      title: 'Tareas de mis obras',
      body: projects.when(
        loading: () => const AppLoader(),
        error: (error, _) => _ErrorBody(message: '$error'),
        data: (items) => items.isEmpty
            ? const _EmptyState('No tienes obras asignadas.')
            : ListView(
                padding: const EdgeInsets.all(18),
                children: items
                    .map((project) => _SupervisorProjectTasks(project: project))
                    .toList(),
              ),
      ),
    );
  }
}

class _SupervisorProjectTasks extends ConsumerWidget {
  const _SupervisorProjectTasks({required this.project});
  final Project project;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasks = ref.watch(projectTasksProvider(project.id));
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
              child: Text(project.name,
                  style: Theme.of(context).textTheme.titleMedium)),
          TextButton(
            onPressed: () => context.push('/projects/${project.id}'),
            child: const Text('Ver estructura'),
          ),
        ]),
        Text('Obra ${project.projectNumber}',
            style: const TextStyle(fontSize: 11, color: AppColors.muted)),
        const SizedBox(height: 6),
        tasks.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => _ErrorText(AppErrorMapper.message(error)),
          data: (items) => items.isEmpty
              ? const AppCard(child: Text('No hay tareas en esta obra.'))
              : Column(
                  children: items
                      .map((task) => Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: AppCard(
                                child: ListTile(
                              onTap: () => context.push(
                                  '/projects/${project.id}/tasks/${task.id}'),
                              contentPadding: EdgeInsets.zero,
                              title: Text(task.title),
                              subtitle: Text(
                                  '${task.status.label} · ${_date(task.dueDate)}'),
                              trailing: _Tag(task.priority.label),
                            )),
                          ))
                      .toList(),
                ),
        ),
      ]),
    );
  }
}

class _PersonSelector extends StatelessWidget {
  const _PersonSelector(
      {required this.title,
      required this.users,
      required this.selected,
      required this.onChanged});
  final String title;
  final List<UserProfile> users;
  final Set<String> selected;
  final VoidCallback onChanged;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
        const SizedBox(height: 7),
        if (users.isEmpty)
          const Text('No hay usuarios activos disponibles.',
              style: TextStyle(color: AppColors.muted, fontSize: 12))
        else
          Wrap(
              spacing: 7,
              runSpacing: 4,
              children: users
                  .map((user) => FilterChip(
                      label: Text(user.fullName),
                      selected: selected.contains(user.uid),
                      onSelected: (yes) {
                        yes
                            ? selected.add(user.uid)
                            : selected.remove(user.uid);
                        onChanged();
                      }))
                  .toList())
      ]));
}

class _PrioritySelector extends StatelessWidget {
  const _PrioritySelector({required this.value, required this.onChanged});
  final TaskPriority value;
  final ValueChanged<TaskPriority> onChanged;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Wrap(
          spacing: 7,
          children: TaskPriority.values
              .map((p) => ChoiceChip(
                  label: Text(p.label),
                  selected: p == value,
                  onSelected: (_) => onChanged(p)))
              .toList()));
}

class _DateRow extends StatelessWidget {
  const _DateRow(
      {required this.label, required this.value, required this.onChanged});
  final String label;
  final DateTime value;
  final ValueChanged<DateTime> onChanged;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: OutlinedButton.icon(
          onPressed: () async {
            final date = await showDatePicker(
                context: context,
                initialDate: value,
                firstDate: DateTime(2020),
                lastDate: DateTime(2100));
            if (date != null) onChanged(date);
          },
          icon: const Icon(Icons.calendar_today_outlined),
          label: Text('$label: ${_date(value)}')));
}

class _DateTimeRow extends StatelessWidget {
  const _DateTimeRow(
      {required this.label, required this.value, required this.onChanged});
  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(children: [
        Expanded(
            child: OutlinedButton.icon(
                icon: const Icon(Icons.schedule_outlined),
                label: Text(
                    value == null ? label : '$label: ${_dateTime(value!)}'),
                onPressed: () async {
                  final now = DateTime.now();
                  final date = await showDatePicker(
                      context: context,
                      initialDate: value ?? now,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100));
                  if (date == null || !context.mounted) return;
                  final time = await showTimePicker(
                      context: context,
                      initialTime: TimeOfDay.fromDateTime(value ?? now));
                  if (time != null) {
                    onChanged(DateTime(date.year, date.month, date.day,
                        time.hour, time.minute));
                  }
                })),
        if (value != null)
          IconButton(
              tooltip: 'Quitar programación',
              onPressed: () => onChanged(null),
              icon: const Icon(Icons.clear)),
      ]));
}

Widget _field(TextEditingController controller, String label,
        {int lines = 1, TextInputType? keyboard}) =>
    Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
            controller: controller,
            maxLines: lines,
            keyboardType: keyboard,
            decoration: InputDecoration(labelText: '$label *'),
            validator: (v) => v == null || v.trim().isEmpty
                ? 'Este campo es obligatorio'
                : null));

Widget _numericField(TextEditingController controller, String label) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
        controller: controller,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(labelText: '$label *'),
        validator: (value) {
          if (value == null || value.isEmpty)
            return 'Este campo es obligatorio';
          return RegExp(r'^\d+$').hasMatch(value)
              ? null
              : 'Ingresa solo números';
        }));

Widget _weightField(TextEditingController controller, String label) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: label, suffixText: '%'),
        validator: (value) {
          if (value == null || value.trim().isEmpty) return null;
          final weight = _numberOrNull(value);
          return weight == null || weight <= 0 || weight > 100
              ? 'Ingresa un peso mayor que 0 y menor o igual a 100.'
              : null;
        }));

num? _numberOrNull(String value) => value.trim().isEmpty
    ? null
    : num.tryParse(value.trim().replaceAll(',', '.'));

// ignore: unused_element
Widget _currencyField(TextEditingController controller) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
        controller: controller,
        keyboardType: TextInputType.number,
        inputFormatters: [_CurrencyInputFormatter()],
        decoration: const InputDecoration(
            labelText: 'VALOR PRESUPUESTADO', prefixText: '\$ '),
        validator: (value) => _moneyValue(value ?? '') < 0
            ? 'Ingresa un valor presupuestado válido'
            : null));

num _moneyValue(String value) {
  final digits = value.replaceAll(RegExp(r'[^0-9]'), '');
  return digits.isEmpty ? -1 : num.tryParse(digits) ?? -1;
}

class _CurrencyInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return const TextEditingValue();
    final reversed = digits.split('').reversed.toList();
    final groups = <String>[];
    for (var index = 0; index < reversed.length; index += 3) {
      groups.add(reversed.skip(index).take(3).toList().reversed.join());
    }
    final text = groups.reversed.join('.');
    return TextEditingValue(
        text: text, selection: TextSelection.collapsed(offset: text.length));
  }
}

/// Indica cómo se marcan los campos obligatorios en los formularios de obra.
class _RequiredFieldsNote extends StatelessWidget {
  const _RequiredFieldsNote();
  @override
  Widget build(BuildContext context) =>
      const Text('Los campos marcados con * son obligatorios.',
          style: TextStyle(color: AppColors.muted, fontSize: 12));
}

class _FormHeading extends StatelessWidget {
  const _FormHeading(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(text, style: Theme.of(context).textTheme.titleMedium));
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
            width: 130,
            child: Text(label,
                style: const TextStyle(color: AppColors.muted, fontSize: 12))),
        Expanded(
            child: Text(value,
                style:
                    const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)))
      ]));
}

class _Tag extends StatelessWidget {
  const _Tag(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
          color: const Color(0xFFFFF0E8),
          borderRadius: BorderRadius.circular(99)),
      child: Text(text,
          style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              color: AppColors.accent)));
}

class _EmptyState extends StatelessWidget {
  const _EmptyState(this.message);
  final String message;
  @override
  Widget build(BuildContext context) => Center(
      child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.muted))));
}

class _ErrorBody extends StatelessWidget {
  const _ErrorBody({required this.message});
  final String message;
  @override
  Widget build(BuildContext context) => Center(
      child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
              'No fue posible cargar la información.\n${AppErrorMapper.message(message)}',
              textAlign: TextAlign.center)));
}

class _ErrorText extends StatelessWidget {
  const _ErrorText(this.message);
  final String message;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text(AppErrorMapper.message(message),
          style: const TextStyle(color: AppColors.danger, fontSize: 12)));
}

String _date(DateTime value) =>
    '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year}';
String _time(DateTime value) =>
    '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
String _dateTime(DateTime value) => '${_date(value)} ${_time(value)}';
String _memberLabel(ProjectMemberRole role) => switch (role) {
      ProjectMemberRole.manager => 'Gestor',
      ProjectMemberRole.supervisor => 'Supervisor',
      ProjectMemberRole.worker => 'Trabajador',
      ProjectMemberRole.client => 'Cliente'
    };
