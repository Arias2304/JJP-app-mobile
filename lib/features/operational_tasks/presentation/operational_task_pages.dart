// ignore_for_file: curly_braces_in_flow_control_structures

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/constants/app_colors.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_empty_state.dart';
import '../../../shared/widgets/app_error_state.dart';
import '../../../shared/widgets/app_loader.dart';
import '../../../shared/widgets/app_navigation_drawer.dart';
import '../../../shared/widgets/text_input_dialog.dart';
import '../../projects/domain/project.dart';
import '../../projects/presentation/project_providers.dart';
import '../../users/domain/user_profile.dart';
import '../domain/operational_task.dart';
import 'operational_task_providers.dart';

class OperationalTasksPage extends ConsumerWidget {
  const OperationalTasksPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    final canCreate = user != null &&
        [UserRole.admin, UserRole.manager, UserRole.supervisor]
            .contains(user.role);
    return DefaultTabController(
      length: canCreate ? 2 : 1,
      child: AppNavigationScaffold(
        title: 'Tareas operativas',
        bottom: TabBar(tabs: [
          const Tab(text: 'Mis tareas'),
          if (canCreate) const Tab(text: 'Asignadas')
        ]),
        actions: [
          if (canCreate)
            IconButton(
                tooltip: 'Nueva tarea',
                onPressed: () => context.push('/operational-tasks/create'),
                icon: const Icon(Icons.add_task_outlined))
        ],
        body: TabBarView(children: [
          const _TaskListView(assigned: false),
          if (canCreate) const _TaskListView(assigned: true)
        ]),
      ),
    );
  }
}

class _TaskListView extends ConsumerWidget {
  const _TaskListView({required this.assigned});
  final bool assigned;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasks = ref.watch(assigned
        ? assignedOperationalTasksProvider
        : myOperationalTasksProvider);
    final projects =
        ref.watch(projectsProvider).valueOrNull ?? const <Project>[];
    final names = {for (final project in projects) project.id: project.name};
    return tasks.when(
      loading: () => const AppLoader(),
      error: (error, _) => AppErrorState(
        error: error,
        title: 'No fue posible cargar las tareas.',
        onRetry: () => ref.invalidate(
            assigned ? assignedOperationalTasksProvider : myOperationalTasksProvider),
      ),
      data: (items) {
        final groups = <OperationalTaskStatus, List<OperationalTask>>{};
        for (final task in items) {
          (groups[task.status] ??= []).add(task);
        }
        if (items.isEmpty) {
          return AppEmptyState(
            message: assigned
                ? 'No has asignado tareas operativas.'
                : 'No tienes tareas operativas asignadas.',
            actionLabel: assigned ? 'Crear tarea' : null,
            onAction: assigned ? () => context.push('/operational-tasks/create') : null,
          );
        }
        return ListView(padding: const EdgeInsets.all(18), children: [
          if (assigned &&
              items.any(
                  (item) => item.status == OperationalTaskStatus.pendingReview))
            AppCard(
                child: Text(
                    '${items.where((item) => item.status == OperationalTaskStatus.pendingReview).length} tarea(s) pendiente(s) de tu revisión.',
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, color: AppColors.accent))),
          for (final status in OperationalTaskStatus.values)
            if (groups[status]?.isNotEmpty ?? false) ...[
              Padding(
                  padding: const EdgeInsets.only(top: 16, bottom: 8),
                  child: Text(status.label,
                      style: Theme.of(context).textTheme.titleMedium)),
              ...groups[status]!.map((task) => Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: _TaskCard(
                      task: task,
                      projectName: task.projectId == null
                          ? null
                          : names[task.projectId!],
                      assigned: assigned))),
            ],
        ]);
      },
    );
  }
}

class _TaskCard extends StatelessWidget {
  const _TaskCard(
      {required this.task, required this.assigned, this.projectName});
  final OperationalTask task;
  final String? projectName;
  final bool assigned;
  @override
  Widget build(BuildContext context) => AppCard(
          child: ListTile(
        onTap: () => context.push('/operational-tasks/${task.id}'),
        contentPadding: EdgeInsets.zero,
        title: Row(children: [
          Expanded(child: Text(task.title)),
          const _Tag('Operativa')
        ]),
        subtitle: Text(
            '${assigned ? 'Responsable' : 'Asignada'} · ${task.assignedToRole.label}${projectName == null ? '' : '\n$projectName'}${task.dueDate == null ? '' : '\nVence ${_date(task.dueDate!.toDate())}'}'),
        isThreeLine: projectName != null || task.dueDate != null,
        trailing:
            Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          _Tag(task.priority.label),
          const SizedBox(height: 5),
          Text(task.status.label,
              style: const TextStyle(fontSize: 9, color: AppColors.muted))
        ]),
      ));
}

class OperationalTaskFormPage extends ConsumerStatefulWidget {
  const OperationalTaskFormPage({super.key});
  @override
  ConsumerState<OperationalTaskFormPage> createState() =>
      _OperationalTaskFormPageState();
}

class _OperationalTaskFormPageState
    extends ConsumerState<OperationalTaskFormPage> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _description = TextEditingController();
  OperationalTaskPriority _priority = OperationalTaskPriority.medium;
  UserRole? _role;
  String? _assignedTo, _projectId;
  DateTime? _dueDate, _scheduledStart, _scheduledEnd;
  bool _requiresEvidence = false;
  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  List<UserRole> _roles(UserRole? actor) => switch (actor) {
        UserRole.admin => [
            UserRole.manager,
            UserRole.supervisor,
            UserRole.worker
          ],
        UserRole.manager => [UserRole.supervisor, UserRole.worker],
        UserRole.supervisor => [UserRole.worker],
        _ => const []
      };
  @override
  Widget build(BuildContext context) {
    final actor = ref.watch(currentUserProvider);
    final roles = _roles(actor?.role);
    final role = _role ?? (roles.isEmpty ? null : roles.first);
    final roleUsers = role == null
        ? const <UserProfile>[]
        : ref.watch(activeUsersProvider(role)).valueOrNull ??
            const <UserProfile>[];
    final projectMemberIds = _projectId == null
        ? null
        : ref
            .watch(projectMembersProvider(_projectId!))
            .valueOrNull
            ?.map((member) => member.userId)
            .toSet();
    final users = projectMemberIds == null
        ? roleUsers
        : roleUsers
            .where((user) => projectMemberIds.contains(user.uid))
            .toList();
    final projects =
        ref.watch(projectsProvider).valueOrNull ?? const <Project>[];
    return Scaffold(
        appBar: AppBar(title: const Text('Nueva tarea operativa')),
        body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(18), children: [
            const _Tag('Operativa · independiente de las tareas de obra'),
            const SizedBox(height: 16),
            _field(_title, 'Título *'),
            _field(_description, 'Descripción *', lines: 3),
            Text('Responsable *',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            DropdownButtonFormField<UserRole>(
                initialValue: role,
                decoration: const InputDecoration(labelText: 'Rol'),
                items: roles
                    .map((item) =>
                        DropdownMenuItem(value: item, child: Text(item.label)))
                    .toList(),
                onChanged: (value) => setState(() {
                      _role = value;
                      _assignedTo = null;
                    })),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
                initialValue: users.any((item) => item.uid == _assignedTo)
                    ? _assignedTo
                    : null,
                decoration: const InputDecoration(labelText: 'Usuario'),
                items: users
                    .map((item) => DropdownMenuItem(
                        value: item.uid, child: Text(item.fullName)))
                    .toList(),
                onChanged: (value) => setState(() => _assignedTo = value),
                validator: (value) =>
                    value == null ? 'Selecciona un responsable' : null),
            const SizedBox(height: 20),
            Text('Obra relacionada (opcional)',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            DropdownButtonFormField<String?>(
                initialValue: _projectId,
                decoration: const InputDecoration(labelText: 'Obra'),
                items: [
                  const DropdownMenuItem<String?>(
                      value: null, child: Text('Sin obra relacionada')),
                  ...projects.map((item) => DropdownMenuItem<String?>(
                      value: item.id,
                      child: Text('${item.projectNumber} · ${item.name}')))
                ],
                onChanged: (value) => setState(() => _projectId = value)),
            const SizedBox(height: 20),
            Text('Prioridad', style: Theme.of(context).textTheme.titleMedium),
            Wrap(
                spacing: 8,
                children: OperationalTaskPriority.values
                    .map((item) => ChoiceChip(
                        label: Text(item.label),
                        selected: item == _priority,
                        onSelected: (_) => setState(() => _priority = item)))
                    .toList()),
            _DatePicker(
                label: 'Fecha límite',
                value: _dueDate,
                onChanged: (value) => setState(() => _dueDate = value),
                withTime: true),
            _DatePicker(
                label: 'Inicio programado',
                value: _scheduledStart,
                onChanged: (value) => setState(() => _scheduledStart = value),
                withTime: true),
            _DatePicker(
                label: 'Fin programado',
                value: _scheduledEnd,
                onChanged: (value) => setState(() => _scheduledEnd = value),
                withTime: true),
            SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Requiere evidencia fotográfica'),
                value: _requiresEvidence,
                onChanged: (value) =>
                    setState(() => _requiresEvidence = value)),
            const SizedBox(height: 20),
            FilledButton.icon(
                icon: const Icon(Icons.save_outlined),
                label: Text(ref.watch(operationalTaskActionProvider).isLoading
                    ? 'Creando...'
                    : 'Crear tarea'),
                onPressed: actor == null ||
                        role == null ||
                        ref.watch(operationalTaskActionProvider).isLoading
                    ? null
                    : () async {
                        if (!_form.currentState!.validate()) return;
                        if (_scheduledStart != null &&
                            _scheduledEnd != null &&
                            _scheduledEnd!.isBefore(_scheduledStart!)) {
                          _notice(
                              'El fin programado no puede ser anterior al inicio.');
                          return;
                        }
                        final assignee = users
                            .where((item) => item.uid == _assignedTo)
                            .firstOrNull;
                        if (assignee == null) {
                          _notice('Selecciona un responsable válido.');
                          return;
                        }
                        final ok = await ref
                            .read(operationalTaskActionProvider.notifier)
                            .create(
                                OperationalTaskDraft(
                                    title: _title.text,
                                    description: _description.text,
                                    assignedTo: assignee.uid,
                                    assignedToRole: assignee.role!,
                                    priority: _priority,
                                    requiresEvidence: _requiresEvidence,
                                    projectId: _projectId,
                                    dueDate: _dueDate,
                                    scheduledStart: _scheduledStart,
                                    scheduledEnd: _scheduledEnd),
                                assignee);
                        if (!context.mounted) return;
                        if (ok) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content: Text(
                                  'Tarea operativa "${_title.text.trim()}" creada y asignada a ${assignee.fullName}.')));
                          // Vuelve a la lista aunque el formulario se haya
                          // abierto sin pantalla anterior.
                          context.canPop()
                              ? context.pop()
                              : context.go('/operational-tasks');
                        } else {
                          _notice(
                              '${ref.read(operationalTaskActionProvider).error}');
                        }
                      }),
          ]),
        ));
  }

  void _notice(String message) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));
}

class OperationalTaskDetailPage extends ConsumerWidget {
  const OperationalTaskDetailPage({required this.taskId, super.key});
  final String taskId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(operationalTaskProvider(taskId));
    return value.when(
        loading: () => const Scaffold(body: AppLoader()),
        error: (e, _) =>
            Scaffold(appBar: AppBar(), body: Center(child: Text('$e'))),
        data: (task) {
          if (task == null)
            return const Scaffold(
                body: Center(child: Text('La tarea ya no está disponible.')));
          return _OperationalTaskDetail(task: task);
        });
  }
}

class _OperationalTaskDetail extends ConsumerWidget {
  const _OperationalTaskDetail({required this.task});
  final OperationalTask task;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    final projects =
        ref.watch(projectsProvider).valueOrNull ?? const <Project>[];
    final project = task.projectId == null
        ? null
        : projects.where((item) => item.id == task.projectId).firstOrNull;
    final history = ref.watch(operationalTaskHistoryProvider(task.id));
    final own = user?.uid == task.assignedTo;
    final reviewer = user?.uid == task.assignedBy;
    return Scaffold(
        appBar: AppBar(title: const Text('Tarea operativa')),
        body: ListView(padding: const EdgeInsets.all(18), children: [
          AppCard(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Row(children: [
                  Expanded(
                      child: Text(task.title,
                          style: Theme.of(context).textTheme.titleLarge)),
                  const _Tag('Operativa')
                ]),
                const SizedBox(height: 8),
                Text(task.description),
                const SizedBox(height: 13),
                Wrap(spacing: 7, runSpacing: 7, children: [
                  _Tag(task.status.label),
                  _Tag(task.priority.label),
                  if (task.requiresEvidence) const _Tag('Evidencia requerida')
                ]),
                const Divider(height: 26),
                _Info('Asignó', task.assignedByRole.label),
                _Info('Responsable', task.assignedToRole.label),
                if (project != null)
                  _Info('Obra', '${project.projectNumber} · ${project.name}'),
                if (task.dueDate != null)
                  _Info('Fecha límite', _dateTime(task.dueDate!.toDate())),
                if (task.scheduledStart != null)
                  _Info('Inicio programado',
                      _dateTime(task.scheduledStart!.toDate())),
                if (task.scheduledEnd != null)
                  _Info(
                      'Fin programado', _dateTime(task.scheduledEnd!.toDate())),
              ])),
          if (task.completionDescription?.isNotEmpty ?? false) ...[
            const _Heading('Cumplimiento'),
            AppCard(child: Text(task.completionDescription!))
          ],
          if (task.reviewComment?.isNotEmpty ?? false) ...[
            const _Heading('Revisión'),
            AppCard(child: Text(task.reviewComment!))
          ],
          if (task.evidence.isNotEmpty) ...[
            const _Heading('Evidencias'),
            AppCard(
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: task.evidence
                    .map((item) => InkWell(
                          onTap: () => _showImage(context, item.url),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.network(
                              item.url,
                              width: 88,
                              height: 88,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => const SizedBox(
                                width: 88,
                                height: 88,
                                child: Icon(Icons.image_not_supported_outlined),
                              ),
                            ),
                          ),
                        ))
                    .toList(),
              ),
            ),
          ],
          if (own) _ExecutorActions(task: task),
          if (reviewer && task.status == OperationalTaskStatus.pendingReview)
            _ReviewerActions(task: task),
          if (reviewer &&
              task.status != OperationalTaskStatus.approved &&
              task.status != OperationalTaskStatus.cancelled)
            Padding(
                padding: const EdgeInsets.only(top: 10),
                child: OutlinedButton.icon(
                    onPressed: () => _cancel(context, ref),
                    icon: const Icon(Icons.cancel_outlined),
                    label: const Text('Cancelar tarea'))),
          const _Heading('Historial'),
          history.when(
            loading: () => const AppCard(
                child: Center(child: CircularProgressIndicator())),
            error: (e, _) => AppCard(child: Text('$e')),
            data: (events) => events.isEmpty
                ? const AppCard(child: Text('Sin movimientos registrados.'))
                : AppCard(
                    child: Column(
                      children: events
                          .map((event) => ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.history,
                                    color: AppColors.accent),
                                title: Text(event.action.label),
                                subtitle: Text(
                                    '${event.userRole.label}${event.comment == null ? '' : ' · ${event.comment}'}\n${event.createdAt == null ? 'Registrando…' : _dateTime(event.createdAt!.toDate())}'),
                              ))
                          .toList(),
                    ),
                  ),
          ),
        ]));
  }

  void _showImage(BuildContext context, String url) => showDialog(
      context: context,
      builder: (_) =>
          Dialog(child: InteractiveViewer(child: Image.network(url))));
  Future<void> _cancel(BuildContext context, WidgetRef ref) async {
    final text = await _comment(context, 'Cancelar tarea', 'Motivo opcional');
    if (text == null) return;
    final ok = await ref
        .read(operationalTaskActionProvider.notifier)
        .cancel(task, text);
    if (context.mounted && !ok)
      _snack(context, '${ref.read(operationalTaskActionProvider).error}');
  }
}

class _ExecutorActions extends ConsumerWidget {
  const _ExecutorActions({required this.task});
  final OperationalTask task;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (task.status == OperationalTaskStatus.pending)
      return Padding(
          padding: const EdgeInsets.only(top: 14),
          child: FilledButton.icon(
              onPressed: () async {
                final ok = await ref
                    .read(operationalTaskActionProvider.notifier)
                    .start(task);
                if (context.mounted && !ok)
                  _snack(context,
                      '${ref.read(operationalTaskActionProvider).error}');
              },
              icon: const Icon(Icons.play_arrow),
              label: const Text('Iniciar tarea')));
    if (![
      OperationalTaskStatus.inProgress,
      OperationalTaskStatus.rejected,
      OperationalTaskStatus.pending
    ].contains(task.status)) return const SizedBox.shrink();
    return Padding(
        padding: const EdgeInsets.only(top: 14),
        child: FilledButton.icon(
            onPressed: () => _submit(context, ref),
            icon: const Icon(Icons.assignment_turned_in_outlined),
            label: Text(task.status == OperationalTaskStatus.rejected
                ? 'Corregir y reenviar'
                : 'Registrar cumplimiento')));
  }

  Future<void> _submit(BuildContext context, WidgetRef ref) async {
    final controller =
        TextEditingController(text: task.completionDescription ?? '');
    final photos = <XFile>[];
    final answer = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
            builder: (context, setModal) => AlertDialog(
                    title: Text(task.status == OperationalTaskStatus.rejected
                        ? 'Reenviar tarea'
                        : 'Registrar cumplimiento'),
                    content: SingleChildScrollView(
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                      TextField(
                          controller: controller,
                          maxLines: 4,
                          decoration:
                              const InputDecoration(labelText: 'Resultado *')),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                          onPressed: () async {
                            final picked = await ImagePicker()
                                .pickMultiImage(imageQuality: 80);
                            setModal(() => photos.addAll(picked));
                          },
                          icon: const Icon(Icons.add_a_photo_outlined),
                          label: Text('Adjuntar fotos (${photos.length})')),
                      if (task.requiresEvidence)
                        const Padding(
                            padding: EdgeInsets.only(top: 8),
                            child: Text(
                                'La evidencia fotográfica es obligatoria.',
                                style: TextStyle(
                                    fontSize: 12, color: AppColors.muted)))
                    ])),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('Cancelar')),
                      FilledButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('Enviar'))
                    ])));
    // Al cancelar no se libera el controlador aquí: el campo sigue montado
    // durante la animación de cierre y liberarlo rompe la app. Sin listeners,
    // el recolector de basura lo descarta.
    if (answer != true) return;
    final ok = await ref
        .read(operationalTaskActionProvider.notifier)
        .submit(task, controller.text, photos);
    controller.dispose();
    if (context.mounted && !ok)
      _snack(context, '${ref.read(operationalTaskActionProvider).error}');
  }
}

class _ReviewerActions extends ConsumerWidget {
  const _ReviewerActions({required this.task});
  final OperationalTask task;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Row(children: [
        Expanded(
            child: OutlinedButton(
                onPressed: () async {
                  final reason = await _comment(
                      context, 'Rechazar tarea', 'Motivo del rechazo *');
                  if (reason == null || reason.trim().isEmpty) return;
                  final ok = await ref
                      .read(operationalTaskActionProvider.notifier)
                      .reject(task, reason);
                  if (context.mounted && !ok)
                    _snack(context,
                        '${ref.read(operationalTaskActionProvider).error}');
                },
                child: const Text('Rechazar'))),
        const SizedBox(width: 10),
        Expanded(
            child: FilledButton(
                onPressed: () async {
                  final ok = await ref
                      .read(operationalTaskActionProvider.notifier)
                      .approve(task);
                  if (context.mounted && !ok)
                    _snack(context,
                        '${ref.read(operationalTaskActionProvider).error}');
                },
                child: const Text('Aprobar')))
      ]));
}

class _DatePicker extends StatelessWidget {
  const _DatePicker(
      {required this.label,
      required this.value,
      required this.onChanged,
      required this.withTime});
  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;
  final bool withTime;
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
                  final date = await showDatePicker(
                      context: context,
                      initialDate: value ?? DateTime.now(),
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100));
                  if (date == null || !context.mounted) return;
                  if (!withTime) return onChanged(date);
                  final time = await showTimePicker(
                      context: context,
                      initialTime:
                          TimeOfDay.fromDateTime(value ?? DateTime.now()));
                  if (time != null)
                    onChanged(DateTime(date.year, date.month, date.day,
                        time.hour, time.minute));
                })),
        if (value != null)
          IconButton(
              onPressed: () => onChanged(null), icon: const Icon(Icons.clear))
      ]));
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(text, style: Theme.of(context).textTheme.titleMedium));
}

class _Info extends StatelessWidget {
  const _Info(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        SizedBox(
            width: 130,
            child: Text(label,
                style: const TextStyle(fontSize: 12, color: AppColors.muted))),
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
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
          color: const Color(0xFFFFF0E8),
          borderRadius: BorderRadius.circular(99)),
      child: Text(text,
          style: const TextStyle(
              fontSize: 10,
              color: AppColors.accent,
              fontWeight: FontWeight.w800)));
}

Widget _field(TextEditingController c, String label, {int lines = 1}) =>
    Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
            controller: c,
            maxLines: lines,
            decoration: InputDecoration(labelText: label),
            validator: (value) => value == null || value.trim().isEmpty
                ? 'Este campo es obligatorio'
                : null));
Future<String?> _comment(BuildContext context, String title, String label) =>
    showTextInputDialog(context,
        title: title,
        label: label,
        confirmLabel: 'Confirmar',
        cancelLabel: 'Volver',
        maxLines: 3);

void _snack(BuildContext context, String message) =>
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
String _date(DateTime value) =>
    '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year}';
String _dateTime(DateTime value) =>
    '${_date(value)} ${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
