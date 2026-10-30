import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/errors/app_error_mapper.dart';
import '../../../shared/widgets/app_card.dart';
import '../domain/project.dart';
import '../domain/project_task.dart';
import '../domain/task_objective.dart';
import 'project_providers.dart';

class ObjectiveDraftEditor extends StatelessWidget {
  const ObjectiveDraftEditor({
    required this.objectives,
    required this.onChanged,
    super.key,
  });
  final List<TaskObjectiveDraft> objectives;
  final ValueChanged<List<TaskObjectiveDraft>> onChanged;

  @override
  Widget build(BuildContext context) {
    final total = TaskObjectiveCalculation.totalWeight(objectives);
    final valid = TaskObjectiveCalculation.hasValidConfiguration(objectives);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Objetivos', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 6),
      const Text('Define los hitos que calculan el avance de la tarea.',
          style: TextStyle(fontSize: 12, color: AppColors.muted)),
      const SizedBox(height: 10),
      ...objectives.asMap().entries.map((entry) => Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: AppCard(
                child: Row(children: [
              CircleAvatar(
                  radius: 15,
                  backgroundColor: AppColors.soft,
                  child: Text('${entry.value.order}',
                      style: const TextStyle(
                          fontSize: 11, fontWeight: FontWeight.w800))),
              const SizedBox(width: 10),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(entry.value.title,
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                    Text('${entry.value.weight}%',
                        style: const TextStyle(
                            fontSize: 12, color: AppColors.muted))
                  ])),
              IconButton(
                  tooltip: 'Editar objetivo',
                  onPressed: () => _editDraft(context, entry.key),
                  icon: const Icon(Icons.edit_outlined)),
              IconButton(
                  tooltip: 'Quitar objetivo',
                  onPressed: () {
                    final next = [...objectives]..removeAt(entry.key);
                    onChanged(next);
                  },
                  icon: const Icon(Icons.delete_outline,
                      color: AppColors.danger)),
            ])),
          )),
      OutlinedButton.icon(
          onPressed: () => _editDraft(context, null),
          icon: const Icon(Icons.add),
          label: const Text('Agregar objetivo')),
      const SizedBox(height: 8),
      Text(
          valid
              ? 'Peso total: 100%'
              : total < 100
                  ? 'Peso total: $total%. Falta: ${100 - total}%'
                  : 'Peso total: $total%. Excede: ${total - 100}%',
          style: TextStyle(
              color: valid ? AppColors.green : AppColors.danger,
              fontWeight: FontWeight.w700)),
      if (!valid)
        const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text('Los objetivos de la tarea deben sumar 100%.',
                style: TextStyle(color: AppColors.danger, fontSize: 12))),
    ]);
  }

  Future<void> _editDraft(BuildContext context, int? index) async {
    final draft = index == null
        ? TaskObjectiveDraft(
            title: '', description: '', weight: 0, order: objectives.length + 1)
        : objectives[index];
    final result = await showObjectiveDraftDialog(context, initial: draft);
    if (result == null) return;
    final next = [...objectives];
    if (index == null) {
      next.add(result);
    } else {
      next[index] = result;
    }
    onChanged(next);
  }
}

Future<TaskObjectiveDraft?> showObjectiveDraftDialog(BuildContext context,
    {TaskObjectiveDraft? initial}) {
  final title = TextEditingController(text: initial?.title ?? '');
  final description = TextEditingController(text: initial?.description ?? '');
  final weight = TextEditingController(text: initial?.weight.toString() ?? '');
  final order = TextEditingController(text: initial?.order.toString() ?? '1');
  final form = GlobalKey<FormState>();
  return showDialog<TaskObjectiveDraft>(
      context: context,
      builder: (dialogContext) => AlertDialog(
              title: Text(
                  initial == null ? 'Agregar objetivo' : 'Editar objetivo'),
              content: Form(
                  key: form,
                  child: SingleChildScrollView(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                    TextFormField(
                        controller: title,
                        decoration: const InputDecoration(labelText: 'TÍTULO'),
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                                ? 'El título es obligatorio'
                                : null),
                    TextFormField(
                        controller: description,
                        decoration:
                            const InputDecoration(labelText: 'DESCRIPCIÓN'),
                        maxLines: 2),
                    TextFormField(
                        controller: weight,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'PESO %'),
                        validator: (value) {
                          final parsed = num.tryParse(value ?? '');
                          return parsed == null || parsed <= 0 || parsed > 100
                              ? 'Ingresa un peso entre 1 y 100'
                              : null;
                        }),
                    TextFormField(
                        controller: order,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'ORDEN'),
                        validator: (value) =>
                            (int.tryParse(value ?? '') ?? 0) < 1
                                ? 'Ingresa un orden válido'
                                : null),
                  ]))),
              actions: [
                TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    child: const Text('Cancelar')),
                FilledButton(
                    onPressed: () {
                      if (!form.currentState!.validate()) return;
                      Navigator.of(dialogContext).pop(TaskObjectiveDraft(
                          title: title.text,
                          description: description.text,
                          weight: num.parse(weight.text),
                          order: int.parse(order.text)));
                    },
                    child: const Text('Guardar')),
              ]));
}

class TaskObjectivesSection extends ConsumerWidget {
  const TaskObjectivesSection({
    required this.project,
    required this.task,
    required this.editable,
    super.key,
  });
  final Project project;
  final ProjectTask task;
  final bool editable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final objectives = ref.watch(taskObjectivesProvider(task.id));
    final action = ref.watch(taskObjectiveActionProvider);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Objetivos', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      objectives.when(
          // This widget lives inside a ListView. A full Scaffold here takes
          // over the remaining viewport and hides progress history/actions.
          loading: () => const SizedBox(
              height: 48,
              child: Center(child: CircularProgressIndicator(strokeWidth: 2))),
          error: (error, _) => Text(AppErrorMapper.message(error),
              style: const TextStyle(color: AppColors.danger)),
          data: (items) {
            final total = TaskObjectiveCalculation.totalSavedWeight(items);
            final valid =
                TaskObjectiveCalculation.hasValidSavedConfiguration(items);
            return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (items.isEmpty)
                    AppCard(
                        child: Text(editable
                            ? 'Esta tarea aún no tiene objetivos configurados. Agrégalos para medir el avance.'
                            : 'Esta tarea aún no tiene objetivos configurados.')),
                  ...items.map((objective) => _ObjectiveCard(
                      project: project,
                      task: task,
                      objective: objective,
                      editable: editable)),
                  if (items.isNotEmpty)
                    Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                            valid
                                ? 'Peso total: 100%'
                                : total < 100
                                    ? 'Peso total: $total%. Falta: ${100 - total}%'
                                    : 'Peso total: $total%. Excede: ${total - 100}%',
                            style: TextStyle(
                                color:
                                    valid ? AppColors.green : AppColors.danger,
                                fontWeight: FontWeight.w700))),
                  if (editable)
                    OutlinedButton.icon(
                        onPressed: action.isLoading
                            ? null
                            : () async {
                                final draft = await showObjectiveDraftDialog(
                                    context,
                                    initial: TaskObjectiveDraft(
                                        title: '',
                                        description: '',
                                        weight: 0,
                                        order: items.length + 1));
                                if (draft == null) return;
                                await ref
                                    .read(taskObjectiveActionProvider.notifier)
                                    .create(project, task, draft);
                              },
                        icon: const Icon(Icons.add),
                        label: const Text('Agregar objetivo')),
                  if (action.hasError)
                    Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text('${action.error}',
                            style: const TextStyle(color: AppColors.danger))),
                ]);
          }),
    ]);
  }
}

class _ObjectiveCard extends ConsumerWidget {
  const _ObjectiveCard({
    required this.project,
    required this.task,
    required this.objective,
    required this.editable,
  });
  final Project project;
  final ProjectTask task;
  final TaskObjective objective;
  final bool editable;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(
            objective.status == TaskObjectiveStatus.completed
                ? Icons.check_circle
                : Icons.radio_button_unchecked,
            color: objective.status == TaskObjectiveStatus.completed
                ? AppColors.green
                : AppColors.muted),
        const SizedBox(width: 10),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${objective.order}. ${objective.title}',
              style: const TextStyle(fontWeight: FontWeight.w800)),
          if (objective.description.isNotEmpty)
            Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(objective.description,
                    style:
                        const TextStyle(fontSize: 12, color: AppColors.muted))),
          const SizedBox(height: 4),
          Text('${objective.weight}% · ${objective.status.label}',
              style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        ])),
        if (editable)
          PopupMenuButton<String>(
              onSelected: (value) => _select(context, ref, value),
              itemBuilder: (_) => [
                    const PopupMenuItem(value: 'edit', child: Text('Editar')),
                    const PopupMenuItem(
                        value: 'delete', child: Text('Eliminar')),
                  ])
      ])));

  Future<void> _select(
      BuildContext context, WidgetRef ref, String value) async {
    final controller = ref.read(taskObjectiveActionProvider.notifier);
    if (value == 'edit') {
      final draft = await showObjectiveDraftDialog(context,
          initial: TaskObjectiveDraft(
              title: objective.title,
              description: objective.description,
              weight: objective.weight,
              order: objective.order));
      if (draft != null) {
        await controller.update(project, task, objective, draft);
      }
    } else if (value == 'delete') {
      await controller.delete(project, task, objective);
    }
  }
}
