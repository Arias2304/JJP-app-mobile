// ignore_for_file: curly_braces_in_flow_control_structures

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/errors/app_error_mapper.dart';
import '../../../shared/widgets/app_loader.dart';
import '../../users/domain/user_profile.dart';
import '../domain/project_member.dart';
import '../domain/project_policy.dart';
import '../domain/project_task.dart';
import '../../../shared/widgets/input_formatters.dart';
import 'project_providers.dart';
import 'task_admin_options.dart';

class TaskEditPage extends ConsumerStatefulWidget {
  const TaskEditPage(
      {required this.projectId, required this.taskId, super.key});
  final String projectId, taskId;
  @override
  ConsumerState<TaskEditPage> createState() => _TaskEditPageState();
}

class _TaskEditPageState extends ConsumerState<TaskEditPage> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _assigned = <String>{};
  DateTime _due = DateTime.now();
  DateTime? _scheduledStart;
  DateTime? _scheduledEnd;
  TaskPriority _priority = TaskPriority.medium;
  bool _loaded = false;
  TaskAdminOptionsValue? _adminOptions;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _adminOptions?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final project = ref.watch(projectProvider(widget.projectId)).valueOrNull;
    final task = ref.watch(taskProvider(widget.taskId)).valueOrNull;
    final actor = ref.watch(currentUserProvider);
    final members =
        ref.watch(projectMembersProvider(widget.projectId)).valueOrNull ?? [];
    final workers =
        ref.watch(activeUsersProvider(UserRole.worker)).valueOrNull ?? [];
    final isAdmin = actor?.role == UserRole.admin;
    // El Supervisor solo cambia el trabajador responsable.
    final onlyWorkers = actor?.role == UserRole.supervisor;
    final payment =
        isAdmin ? ref.watch(taskPaymentProvider(widget.taskId)) : null;
    if (project == null ||
        task == null ||
        actor == null ||
        (payment?.isLoading ?? false)) return const Scaffold(body: AppLoader());
    if (!ProjectPolicy.canManageTasks(actor, project))
      return const Scaffold(
          body:
              Center(child: Text('No tienes permiso para editar esta tarea.')));
    if (!_loaded) {
      _loaded = true;
      _title.text = task.title;
      _description.text = task.description;
      _assigned.addAll(task.assignedUserIds);
      _due = task.dueDate;
      _scheduledStart = task.scheduledStart?.toDate();
      _scheduledEnd = task.scheduledEnd?.toDate();
      _priority = task.priority;
      if (isAdmin) {
        final amount = payment?.valueOrNull?.amount;
        _adminOptions = TaskAdminOptionsValue(
            visibleToManagers: !task.hiddenFromManagers,
            visibleToSupervisors: !task.hiddenFromSupervisors,
            payText: amount == null ? '' : formatThousands(amount));
      }
    }
    final selectable = workers
        .where((user) => members.any((member) =>
            member.isActive &&
            member.role == ProjectMemberRole.worker &&
            member.userId == user.uid))
        .toList();
    final action = ref.watch(projectActionProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Editar tarea')),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.all(18), children: [
          if (onlyWorkers) ...[
            Text(task.title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            const Text(
                'Como supervisor puedes cambiar el trabajador responsable de la tarea.',
                style: TextStyle(color: AppColors.muted, fontSize: 12)),
          ] else ...[
            _textField(_title, 'TÍTULO'),
            _textField(_description, 'DESCRIPCIÓN', lines: 4),
            OutlinedButton.icon(
              onPressed: () async {
                final date = await showDatePicker(
                    context: context,
                    initialDate: _due,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2100));
                if (date != null) setState(() => _due = date);
              },
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text('Fecha límite: ${_date(_due)}'),
            ),
            _SchedulePicker(
                label: 'Inicio programado (opcional)',
                value: _scheduledStart,
                onChanged: (value) => setState(() => _scheduledStart = value)),
            _SchedulePicker(
                label: 'Fin programado (opcional)',
                value: _scheduledEnd,
                onChanged: (value) => setState(() => _scheduledEnd = value)),
            const SizedBox(height: 12),
            Wrap(
                spacing: 7,
                children: TaskPriority.values
                    .map((priority) => ChoiceChip(
                        label: Text(priority.label),
                        selected: priority == _priority,
                        onSelected: (_) =>
                            setState(() => _priority = priority)))
                    .toList()),
          ],
          const SizedBox(height: 22),
          Text('Trabajador responsable',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Wrap(
              spacing: 7,
              runSpacing: 5,
              children: selectable
                  .map((worker) => FilterChip(
                      label: Text(worker.fullName),
                      selected: _assigned.contains(worker.uid),
                      onSelected: (selected) => setState(() {
                            selected
                                ? _assigned.add(worker.uid)
                                : _assigned.remove(worker.uid);
                          })))
                  .toList()),
          if (selectable.isEmpty)
            const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                    'La obra aún no tiene trabajadores. Puedes asignarlos después.',
                    style: TextStyle(color: AppColors.muted, fontSize: 12))),
          if (_adminOptions != null)
            TaskAdminOptions(
                value: _adminOptions!, onChanged: () => setState(() {})),
          if (action.hasError)
            Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(AppErrorMapper.message(action.error!),
                    style: const TextStyle(color: AppColors.danger))),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: action.isLoading
                ? null
                : () async {
                    if (!_form.currentState!.validate()) return;
                    final ok = await ref
                        .read(projectActionProvider.notifier)
                        .updateTask(
                            project,
                            task,
                            TaskDraft(
                                title: _title.text,
                                description: _description.text,
                                assignedUserIds: _assigned.toList(),
                                priority: _priority,
                                dueDate: _due,
                                scheduledStart: _scheduledStart,
                                scheduledEnd: _scheduledEnd,
                                objectives: const [],
                                hiddenFromManagers:
                                    !(_adminOptions?.visibleToManagers ?? true),
                                hiddenFromSupervisors:
                                    !(_adminOptions?.visibleToSupervisors ??
                                        true),
                                workerPayAmount: _adminOptions?.payAmount),
                            selectable.map((worker) => worker.uid).toList());
                    if (!context.mounted || !ok) return;
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                        content: Text('Cambios de la tarea guardados.')));
                    Navigator.of(context).pop();
                  },
            child: Text(action.isLoading ? 'Guardando...' : 'Guardar cambios'),
          ),
        ]),
      ),
    );
  }
}

Widget _textField(TextEditingController controller, String label,
        {int lines = 1}) =>
    Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
          controller: controller,
          maxLines: lines,
          decoration: InputDecoration(labelText: label),
          validator: (value) => value == null || value.trim().isEmpty
              ? 'Este campo es obligatorio'
              : null),
    );

String _date(DateTime value) =>
    '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year}';

class _SchedulePicker extends StatelessWidget {
  const _SchedulePicker(
      {required this.label, required this.value, required this.onChanged});
  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(children: [
        Expanded(
            child: OutlinedButton.icon(
          icon: const Icon(Icons.schedule_outlined),
          label: Text(value == null ? label : '$label: ${_dateTime(value!)}'),
          onPressed: () async {
            final today = DateTime.now();
            final date = await showDatePicker(
                context: context,
                initialDate: value ?? today,
                firstDate: DateTime(2020),
                lastDate: DateTime(2100));
            if (date == null || !context.mounted) return;
            final time = await showTimePicker(
                context: context,
                initialTime: TimeOfDay.fromDateTime(value ?? today));
            if (time != null) {
              onChanged(DateTime(
                  date.year, date.month, date.day, time.hour, time.minute));
            }
          },
        )),
        if (value != null)
          IconButton(
              tooltip: 'Quitar programación',
              onPressed: () => onChanged(null),
              icon: const Icon(Icons.clear)),
      ]));
}

String _dateTime(DateTime value) =>
    '${_date(value)} ${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
