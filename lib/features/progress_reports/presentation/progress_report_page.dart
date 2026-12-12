import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/constants/app_colors.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loader.dart';
import '../../../shared/widgets/primary_button.dart';
import '../../projects/domain/project_task.dart';
import '../../projects/domain/project.dart';
import '../../projects/domain/task_objective.dart';
import '../../projects/presentation/project_providers.dart';
import '../domain/task_progress_report.dart';
import 'progress_report_providers.dart';

class RegisterProgressReportPage extends ConsumerStatefulWidget {
  const RegisterProgressReportPage({
    required this.projectId,
    required this.taskId,
    super.key,
  });

  final String projectId;
  final String taskId;

  @override
  ConsumerState<RegisterProgressReportPage> createState() =>
      _RegisterProgressReportPageState();
}

class _RegisterProgressReportPageState
    extends ConsumerState<RegisterProgressReportPage> {
  final _formKey = GlobalKey<FormState>();
  final _description = TextEditingController();
  final _picker = ImagePicker();
  final _photos = <XFile>[];
  DateTime _workDate = DateTime.now();
  String? _objectiveId;

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final isWorker = user?.role?.name == 'worker';
    final project = isWorker
        ? const AsyncData<Project?>(null)
        : ref.watch(projectProvider(widget.projectId));
    final task = ref.watch(taskProvider(widget.taskId));
    final objectives = ref.watch(taskObjectivesProvider(widget.taskId));
    final action = ref.watch(progressReportActionProvider);
    if (project.isLoading || task.isLoading) {
      return const Scaffold(body: AppLoader());
    }
    final projectValue = project.valueOrNull;
    final taskValue = task.valueOrNull;
    final activeObjectives = (objectives.valueOrNull ?? const <TaskObjective>[])
        .where((objective) => objective.status != TaskObjectiveStatus.completed)
        .toList();
    final isHierarchicalTask = taskValue?.activityId != null;
    final effectiveObjectiveId =
        isHierarchicalTask ? taskValue?.objectiveId : _objectiveId;
    final selectedObjective = activeObjectives
        .where((objective) => objective.id == _objectiveId)
        .firstOrNull;
    final allowed = user?.role?.name == 'worker' &&
        taskValue != null &&
        taskValue.assignedUserIds.contains(user?.uid) &&
        taskValue.status != TaskStatus.cancelled &&
        taskValue.status != TaskStatus.completed;
    if (taskValue == null || !allowed) {
      return Scaffold(
        appBar: AppBar(title: const Text('Registrar avance')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child:
                Text('No tienes permiso para registrar avances en esta tarea.'),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Registrar avance')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            _ContextField(
                label: 'OBRA',
                value: taskValue.projectName ??
                    projectValue?.name ??
                    'Obra asignada'),
            const SizedBox(height: 12),
            _ContextField(label: 'TAREA', value: taskValue.title),
            const SizedBox(height: 18),
            if (objectives.isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 14),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else if (objectives.hasError)
              const AppCard(
                child: Text('No fue posible cargar los objetivos de la tarea.',
                    style: TextStyle(color: AppColors.danger)),
              )
            else if (isHierarchicalTask)
              const AppCard(
                  child: Text(
                      'El avance se registrará para la tarea y será aplicado solo tras la aprobación final.',
                      style: TextStyle(color: AppColors.muted)))
            else if (activeObjectives.isEmpty)
              const AppCard(
                child: Text(
                    'No hay objetivos activos disponibles para registrar avance.',
                    style: TextStyle(color: AppColors.muted)),
              )
            else
              DropdownButtonFormField<String>(
                key: ValueKey(selectedObjective?.id),
                initialValue: selectedObjective?.id,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'OBJETIVO ACTIVO'),
                hint: const Text('Selecciona el objetivo trabajado'),
                items: activeObjectives
                    .map((objective) => DropdownMenuItem(
                          value: objective.id,
                          child: Text('${objective.order}. ${objective.title}'),
                        ))
                    .toList(),
                onChanged: action.isSubmitting
                    ? null
                    : (value) => setState(() => _objectiveId = value),
                validator: (value) => value == null
                    ? 'Debes seleccionar un objetivo activo.'
                    : null,
              ),
            const SizedBox(height: 18),
            TextFormField(
              controller: _description,
              minLines: 4,
              maxLines: 6,
              maxLength: 2000,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'DESCRIPCIÓN'),
              validator: (value) => TaskProgressReportValidation.validate(
                        description: value ?? '',
                        workDate: _workDate,
                        photoCount: _photos.length,
                        objectiveId: effectiveObjectiveId ?? '',
                      )?.startsWith('Debes ingresar') ==
                      true
                  ? 'Debes ingresar una descripción.'
                  : null,
            ),
            const SizedBox(height: 14),
            _WorkDateField(
              value: _workDate,
              onChanged: (value) => setState(() => _workDate = value),
            ),
            const SizedBox(height: 20),
            Text('EVIDENCIAS (${_photos.length}/5)',
                style:
                    const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            if (_photos.isNotEmpty)
              SizedBox(
                height: 96,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _photos.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (_, index) => _PhotoPreview(
                    file: _photos[index],
                    onRemove: action.isSubmitting
                        ? null
                        : () => setState(() => _photos.removeAt(index)),
                  ),
                ),
              ),
            if (_photos.isNotEmpty) const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: action.isSubmitting ? null : _takePhoto,
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: const Text('Cámara'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: action.isSubmitting ? null : _pickFromGallery,
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('Galería'),
                ),
              ),
            ]),
            if (action.error != null) ...[
              const SizedBox(height: 12),
              Text(action.error!,
                  style: const TextStyle(color: AppColors.danger)),
            ],
            if (action.isSubmitting) ...[
              const SizedBox(height: 12),
              LinearProgressIndicator(
                value: action.totalUploads == 0
                    ? null
                    : action.completedUploads / action.totalUploads,
              ),
              const SizedBox(height: 6),
              Text(
                action.completedUploads == 0
                    ? 'Preparando envío...'
                    : 'Subiendo fotografías... ${action.completedUploads} de ${action.totalUploads}',
                style: const TextStyle(color: AppColors.muted, fontSize: 12),
              ),
            ],
            const SizedBox(height: 22),
            PrimaryButton(
              label:
                  action.isSubmitting ? 'Enviando avance...' : 'Enviar avance',
              loading: action.isSubmitting,
              onPressed: () => _submit(taskValue, effectiveObjectiveId),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _takePhoto() async {
    try {
      final photo =
          await _picker.pickImage(source: ImageSource.camera, imageQuality: 85);
      if (photo != null) _addPhotos([photo]);
    } on PlatformException {
      _showPhotoError('No se pudo acceder a la cámara. Revisa los permisos.');
    } catch (_) {
      _showPhotoError('No se pudo tomar la fotografía. Inténtalo nuevamente.');
    }
  }

  Future<void> _pickFromGallery() async {
    try {
      final photos = await _picker.pickMultiImage(imageQuality: 85);
      _addPhotos(photos);
    } on PlatformException {
      _showPhotoError('No se pudo acceder a la galería. Revisa los permisos.');
    } catch (_) {
      _showPhotoError('No se pudieron seleccionar las fotografías.');
    }
  }

  void _showPhotoError(String message) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));

  void _addPhotos(List<XFile> selected) {
    if (selected.isEmpty) return;
    final available = 5 - _photos.length;
    if (selected.length > available) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Solo puedes adjuntar hasta 5 fotografías.')),
      );
    }
    setState(() => _photos.addAll(selected.take(available)));
  }

  Future<void> _submit(ProjectTask task, String? effectiveObjectiveId) async {
    if (!_formKey.currentState!.validate()) return;
    final validation = TaskProgressReportValidation.validate(
      description: _description.text,
      workDate: _workDate,
      photoCount: _photos.length,
      objectiveId: effectiveObjectiveId ?? '',
    );
    if (validation != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(validation)));
      return;
    }
    final saved = await ref.read(progressReportActionProvider.notifier).submit(
          task: task,
          description: _description.text,
          workDate: _workDate,
          objectiveId: effectiveObjectiveId ?? '',
          photos: _photos,
        );
    if (!mounted || !saved) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Avance enviado correctamente.')),
    );
    context.pop();
  }
}

class TaskProgressHistory extends ConsumerWidget {
  const TaskProgressHistory({required this.task, super.key});
  final ProjectTask task;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reports = ref.watch(taskProgressReportsProvider(task.id));
    final objectives = ref.watch(taskObjectivesProvider(task.id)).valueOrNull ??
        const <TaskObjective>[];
    final objectiveTitles = {
      for (final objective in objectives) objective.id: objective.title,
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 20),
      Text('Avances enviados', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      reports.when(
        loading: () => const Center(
            child: Padding(
                padding: EdgeInsets.all(12),
                child: CircularProgressIndicator())),
        error: (_, __) => const AppCard(
            child: Text('No fue posible cargar los avances.',
                style: TextStyle(color: AppColors.danger))),
        data: (items) => items.isEmpty
            ? const AppCard(
                child: Text('Aún no has enviado avances para esta tarea.'))
            : Column(
                children: items
                    .map((report) => _ReportCard(
                        report, objectiveTitles[report.objectiveId]))
                    .toList()),
      ),
    ]);
  }
}

class _ReportCard extends StatelessWidget {
  const _ReportCard(this.report, this.objectiveTitle);
  final TaskProgressReport report;
  final String? objectiveTitle;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: InkWell(
          onTap: () => context.push(
              '/projects/${report.projectId}/tasks/${report.taskId}/progress-reports/${report.id}'),
          borderRadius: BorderRadius.circular(14),
          child: AppCard(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                    child: Text(_date(report.workDate),
                        style: const TextStyle(fontWeight: FontWeight.w800))),
                _ReportStatusBadge(report.status),
              ]),
              const SizedBox(height: 6),
              Text(report.description,
                  maxLines: 2, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 4),
              Text('Trabajador: ${report.createdBy}',
                  style: const TextStyle(fontSize: 11, color: AppColors.muted)),
              if (objectiveTitle != null) ...[
                const SizedBox(height: 5),
                Text('Objetivo: $objectiveTitle',
                    style:
                        const TextStyle(fontSize: 11, color: AppColors.muted)),
              ],
              const SizedBox(height: 8),
              Text(
                  '${report.photoCount} ${report.photoCount == 1 ? 'fotografía' : 'fotografías'} · Enviado ${_dateTime(report.createdAt?.toDate())}',
                  style: const TextStyle(fontSize: 11, color: AppColors.muted)),
            ]),
          ),
        ),
      );
}

class _ReportStatusBadge extends StatelessWidget {
  const _ReportStatusBadge(this.status);
  final TaskProgressReportStatus status;
  @override
  Widget build(BuildContext context) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
          color: status == TaskProgressReportStatus.approved
              ? const Color(0xFFE7F5EC)
              : status == TaskProgressReportStatus.rejected
                  ? const Color(0xFFFFE8E8)
                  : const Color(0xFFFFF0E8),
          borderRadius: BorderRadius.circular(99)),
      child: Text(status.label,
          style: TextStyle(
              color: status == TaskProgressReportStatus.approved
                  ? AppColors.green
                  : status == TaskProgressReportStatus.rejected
                      ? AppColors.danger
                      : const Color(0xFFA84D1F),
              fontSize: 10,
              fontWeight: FontWeight.w800)));
}

class _ContextField extends StatelessWidget {
  const _ContextField({required this.label, required this.value});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => AppCard(
          child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: AppColors.muted)),
          const SizedBox(height: 5),
          Text(value)
        ],
      ));
}

class _WorkDateField extends StatelessWidget {
  const _WorkDateField({required this.value, required this.onChanged});
  final DateTime value;
  final ValueChanged<DateTime> onChanged;
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: () async {
          final date = await showDatePicker(
            context: context,
            initialDate: value,
            firstDate: DateTime(2020),
            lastDate: DateTime.now(),
          );
          if (date != null) onChanged(date);
        },
        borderRadius: BorderRadius.circular(14),
        child: InputDecorator(
          decoration: const InputDecoration(
              labelText: 'FECHA DEL TRABAJO',
              suffixIcon: Icon(Icons.calendar_today_outlined)),
          child: Text(_date(value)),
        ),
      );
}

class _PhotoPreview extends StatelessWidget {
  const _PhotoPreview({required this.file, this.onRemove});
  final XFile file;
  final VoidCallback? onRemove;
  @override
  Widget build(BuildContext context) => SizedBox(
        width: 96,
        child: Stack(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: FutureBuilder<Uint8List>(
              future: file.readAsBytes(),
              builder: (_, snapshot) => snapshot.hasData
                  ? Image.memory(snapshot.data!,
                      width: 96, height: 96, fit: BoxFit.cover)
                  : const ColoredBox(
                      color: AppColors.soft,
                      child: Center(child: CircularProgressIndicator())),
            ),
          ),
          if (onRemove != null)
            Positioned(
              right: 2,
              top: 2,
              child: IconButton(
                  onPressed: onRemove,
                  icon: const Icon(Icons.close, color: Colors.white),
                  style: IconButton.styleFrom(backgroundColor: Colors.black54)),
            ),
        ]),
      );
}

String _date(DateTime value) =>
    '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year}';
String _dateTime(DateTime? value) => value == null
    ? 'ahora'
    : '${_date(value)} ${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
