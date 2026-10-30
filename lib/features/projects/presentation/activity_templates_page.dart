import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/errors/app_error_mapper.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_empty_state.dart';
import '../../../shared/widgets/app_error_state.dart';
import '../../../shared/widgets/app_loader.dart';
import '../domain/activity_template.dart';
import 'project_providers.dart';

class ActivityTemplatesPage extends ConsumerWidget {
  const ActivityTemplatesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final templates = ref.watch(activityTemplatesProvider);
    final action = ref.watch(activityTemplateActionProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Catálogo de actividades')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: action.isLoading
            ? null
            : () => _showTemplateEditor(context, ref: ref),
        icon: const Icon(Icons.add),
        label: const Text('Crear'),
      ),
      body: templates.when(
        loading: () => const AppLoader(),
        error: (error, _) => AppErrorState(
          error: error,
          title: 'No fue posible cargar el catálogo.',
          onRetry: () => ref.invalidate(activityTemplatesProvider),
        ),
        data: (items) => items.isEmpty
            ? AppEmptyState(
                message: 'Aún no hay actividades estándar configuradas.',
                actionLabel: 'Crear actividad',
                onAction: action.isLoading
                    ? null
                    : () => _showTemplateEditor(context, ref: ref),
              )
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 96),
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (_, index) => _TemplateCard(template: items[index]),
              ),
      ),
    );
  }
}

class _TemplateCard extends ConsumerWidget {
  const _TemplateCard({required this.template});
  final ActivityTemplate template;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final action = ref.watch(activityTemplateActionProvider);
    return AppCard(child: ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(template.name, style: const TextStyle(fontWeight: FontWeight.w800)),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (template.description.isNotEmpty) Text(template.description),
        const SizedBox(height: 5),
        Text('Orden ${template.order}${template.category == null ? '' : ' · ${template.category}'}', style: const TextStyle(fontSize: 11, color: AppColors.muted)),
      ]),
      trailing: PopupMenuButton<_TemplateAction>(
        onSelected: action.isLoading ? null : (choice) async {
          if (choice == _TemplateAction.edit) {
            await _showTemplateEditor(context, ref: ref, template: template);
          } else {
            await ref.read(activityTemplateActionProvider.notifier).setActive(template, !template.isActive);
          }
        },
        itemBuilder: (_) => [
          const PopupMenuItem(value: _TemplateAction.edit, child: Text('Editar')),
          PopupMenuItem(value: _TemplateAction.toggle, child: Text(template.isActive ? 'Desactivar' : 'Activar')),
        ],
      ),
      leading: Icon(template.isActive ? Icons.check_circle : Icons.pause_circle_outline, color: template.isActive ? AppColors.green : AppColors.muted),
    ));
  }
}

enum _TemplateAction { edit, toggle }

Future<void> _showTemplateEditor(BuildContext context, {required WidgetRef ref, ActivityTemplate? template}) async {
  final result = await showDialog<ActivityTemplateDraft>(
      context: context, builder: (_) => _TemplateEditorDialog(template: template));
  if (result == null) return;
  final controller = ref.read(activityTemplateActionProvider.notifier);
  final success = template == null
      ? await controller.create(result)
      : await controller.update(template, result);
  if (context.mounted && !success) {
    final error = ref.read(activityTemplateActionProvider).error;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(error == null
            ? 'No se pudo guardar la actividad.'
            : AppErrorMapper.message(error))));
  }
}

class _TemplateEditorDialog extends StatefulWidget {
  const _TemplateEditorDialog({this.template});
  final ActivityTemplate? template;
  @override
  State<_TemplateEditorDialog> createState() => _TemplateEditorDialogState();
}

class _TemplateEditorDialogState extends State<_TemplateEditorDialog> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _description;
  late final TextEditingController _category;
  late final TextEditingController _order;
  late bool _isActive;
  @override
  void initState() {
    super.initState();
    final template = widget.template;
    _name = TextEditingController(text: template?.name ?? '');
    _description = TextEditingController(text: template?.description ?? '');
    _category = TextEditingController(text: template?.category ?? '');
    _order = TextEditingController(text: '${template?.order ?? 1}');
    _isActive = template?.isActive ?? true;
  }
  @override
  void dispose() {
    _name.dispose(); _description.dispose(); _category.dispose(); _order.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.template == null ? 'Nueva actividad estándar' : 'Editar actividad'),
    content: Form(key: _form, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      TextFormField(controller: _name, decoration: const InputDecoration(labelText: 'Nombre'), validator: (value) => value == null || value.trim().isEmpty ? 'El nombre es obligatorio' : null),
      TextFormField(controller: _description, minLines: 2, maxLines: 3, decoration: const InputDecoration(labelText: 'Descripción')),
      TextFormField(controller: _category, decoration: const InputDecoration(labelText: 'Categoría (opcional)')),
      TextFormField(controller: _order, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Orden'), validator: (value) => int.tryParse(value ?? '') == null || int.parse(value!) < 0 ? 'Ingresa un orden válido' : null),
      SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Plantilla activa'), value: _isActive, onChanged: (value) => setState(() => _isActive = value)),
    ]))),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
      FilledButton(onPressed: () {
        if (!_form.currentState!.validate()) return;
        Navigator.pop(context, ActivityTemplateDraft(name: _name.text, description: _description.text, category: _category.text, order: int.parse(_order.text), isActive: _isActive));
      }, child: const Text('Guardar')),
    ],
  );
}
