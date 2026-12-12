import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/errors/app_error_mapper.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loader.dart';
import '../../projects/domain/project.dart';
import '../../projects/domain/project_task.dart';
import '../../projects/domain/task_objective.dart';
import '../../projects/presentation/project_providers.dart';
import '../../users/domain/user_profile.dart';
import '../domain/task_progress_report.dart';
import 'progress_report_providers.dart';

class ProgressReportReviewPage extends ConsumerStatefulWidget {
  const ProgressReportReviewPage({
    required this.projectId,
    required this.taskId,
    required this.reportId,
    super.key,
  });
  final String projectId, taskId, reportId;

  @override
  ConsumerState<ProgressReportReviewPage> createState() => _ReviewPageState();
}

class _ReviewPageState extends ConsumerState<ProgressReportReviewPage> {
  bool _saving = false;

  @override
  Widget build(BuildContext context) {
    final reportValue = ref.watch(taskProgressReportProvider(widget.reportId));
    final reviewAction = ref.watch(reportReviewActionProvider);
    final projectValue = ref.watch(projectProvider(widget.projectId));
    final taskValue = ref.watch(taskProvider(widget.taskId));
    final objectiveValue = ref.watch(taskObjectivesProvider(widget.taskId));
    if (reportValue.isLoading ||
        projectValue.isLoading ||
        taskValue.isLoading ||
        objectiveValue.isLoading) {
      return const Scaffold(body: AppLoader());
    }
    final report = reportValue.valueOrNull;
    final project = projectValue.valueOrNull;
    final task = taskValue.valueOrNull;
    final isHierarchicalTask = task?.activityId != null;
    final objective = (objectiveValue.valueOrNull ?? const <TaskObjective>[])
        .where((item) => item.id == report?.objectiveId)
        .firstOrNull;
    if (report == null ||
        project == null ||
        task == null ||
        (!isHierarchicalTask && objective == null)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Detalle de avance')),
        body: const Center(
            child: Text('El reporte o su objetivo no esta disponible.')),
      );
    }
    final actor = ref.watch(currentUserProvider);
    final workers =
        ref.watch(activeUsersProvider(UserRole.worker)).valueOrNull ??
            const <UserProfile>[];
    final workerName = workers
            .where((worker) => worker.uid == report.createdBy)
            .firstOrNull
            ?.fullName ??
        report.createdBy;
    final canReview = actor != null &&
        ((actor.role == UserRole.supervisor &&
                project.isSupervisedBy(actor.uid) &&
                report.status == TaskProgressReportStatus.pendingSupervisor) ||
            (actor.role == UserRole.manager &&
                project.isManagedBy(actor.uid) &&
                report.status == TaskProgressReportStatus.pendingManager) ||
            (actor.role == UserRole.admin &&
                report.status == TaskProgressReportStatus.pendingAdmin));
    final contribution = objective == null
        ? null
        : TaskObjectiveCalculation.calculateObjectiveContribution(
            objective.weight, objective.progressPercentage);
    return Scaffold(
      appBar: AppBar(title: const Text('Detalle de avance')),
      body: ListView(padding: const EdgeInsets.all(18), children: [
        _InfoCard('OBRA', project.name),
        _InfoCard('TAREA', task.title),
        if (actor?.role == UserRole.admin && objective != null)
          AppCard(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                const _Label('OBJETIVO'),
                Text(objective.title),
                const SizedBox(height: 8),
                Text('Peso: ${objective.weight}%'),
                Text('Avance actual: ${_num(objective.progressPercentage)}%'),
                Text('Aporte actual a la tarea: ${_num(contribution!)}%'),
              ])),
        const SizedBox(height: 10),
        AppCard(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _StatusBadge(report.status),
          const SizedBox(height: 12),
          const _Label('TRABAJADOR'),
          Text(workerName),
          const SizedBox(height: 10),
          const _Label('FECHA DE TRABAJO'),
          Text(_date(report.workDate)),
          const SizedBox(height: 10),
          const _Label('DESCRIPCION'),
          Text(report.description),
        ])),
        const SizedBox(height: 14),
        const _Label('EVIDENCIAS'),
        const SizedBox(height: 8),
        SizedBox(
          height: 112,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: report.photos.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (_, index) => GestureDetector(
                onTap: () => _openPhoto(context, report.photos[index].url),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.network(report.photos[index].url,
                      width: 140,
                      height: 112,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const SizedBox(
                          width: 140,
                          child: ColoredBox(
                              color: AppColors.soft,
                              child: Icon(Icons.broken_image_outlined)))),
                )),
          ),
        ),
        const SizedBox(height: 18),
        if (canReview) ...[
          OutlinedButton.icon(
              onPressed: _saving || reviewAction.isLoading
                  ? null
                  : () => _reject(report),
              icon: const Icon(Icons.close),
              label: const Text('RECHAZAR')),
          const SizedBox(height: 10),
          FilledButton.icon(
              onPressed: _saving || reviewAction.isLoading
                  ? null
                  : () => actor.role != UserRole.admin
                      ? _approveWithComment(report, actor.role!)
                      : isHierarchicalTask
                          ? _approveTask(report, task, project)
                          : _approve(report, objective!, task),
              icon: const Icon(Icons.check),
              label: Text(_saving ? 'Guardando...' : 'APROBAR AVANCE')),
        ] else
          _ReviewResult(report: report),
      ]),
    );
  }

  Future<void> _approve(TaskProgressReport report, TaskObjective objective,
      ProjectTask task) async {
    final progress =
        TextEditingController(text: _num(objective.progressPercentage));
    final comment = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => StatefulBuilder(builder: (_, refresh) {
        final next = num.tryParse(progress.text.replaceAll(',', '.'));
        final nextContribution = next == null
            ? null
            : TaskObjectiveCalculation.calculateObjectiveContribution(
                objective.weight, next);
        final nextTask = nextContribution == null
            ? null
            : task.progressPercentage -
                TaskObjectiveCalculation.calculateObjectiveContribution(
                    objective.weight, objective.progressPercentage) +
                nextContribution;
        return AlertDialog(
          title: const Text('Aprobar avance'),
          content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: progress,
                autofocus: true,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => refresh(() {}),
                decoration: const InputDecoration(
                    labelText: 'Nuevo avance del objetivo', suffixText: '%')),
            const SizedBox(height: 10),
            Text('Peso del objetivo: ${objective.weight}%'),
            Text(
                'Aporte actual: ${_num(TaskObjectiveCalculation.calculateObjectiveContribution(objective.weight, objective.progressPercentage))}%'),
            if (nextContribution != null)
              Text('Nuevo aporte: ${_num(nextContribution)}%'),
            if (nextTask != null)
              Text(
                  'Impacto en tarea: ${_num(task.progressPercentage)}% → ${_num(nextTask)}%'),
            TextField(
                controller: comment,
                maxLines: 2,
                decoration:
                    const InputDecoration(labelText: 'Comentario (opcional)')),
          ])),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('Cancelar')),
            FilledButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text('Confirmar')),
          ],
        );
      }),
    );
    if (confirmed != true) return;
    final value = num.tryParse(progress.text.replaceAll(',', '.'));
    final error = TaskProgressReviewValidation.approve(
        newProgress: value, currentProgress: objective.progressPercentage);
    if (error != null) {
      _toast(error);
      return;
    }
    await _run(() => ref
        .read(reportReviewActionProvider.notifier)
        .approve(reportId: report.id, progress: value!, comment: comment.text));
  }

  /// Supervisor y Gestor aprueban con un comentario opcional; el Gestor
  /// además puede proponer el avance de la tarea. El porcentaje final lo
  /// decide el Admin (QA 2026-12-12).
  Future<void> _approveWithComment(
      TaskProgressReport report, UserRole role) async {
    final comment = TextEditingController();
    final progress = TextEditingController();
    final isManager = role == UserRole.manager;
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
              title: const Text('Aprobar avance'),
              content: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (isManager) ...[
                  TextField(
                      controller: progress,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                          labelText: 'Avance propuesto de la tarea (opcional)',
                          suffixText: '%')),
                  const SizedBox(height: 4),
                  const Text('El administrador confirma el porcentaje final.',
                      style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  const SizedBox(height: 10),
                ],
                TextField(
                    controller: comment,
                    autofocus: !isManager,
                    maxLines: 3,
                    decoration: const InputDecoration(
                        labelText: 'Comentario (opcional)')),
              ])),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialog, false),
                    child: const Text('Cancelar')),
                FilledButton(
                    onPressed: () => Navigator.pop(dialog, true),
                    child: const Text('Aprobar')),
              ],
            ));
    if (confirmed != true) return;
    num? proposed;
    if (isManager && progress.text.trim().isNotEmpty) {
      proposed = num.tryParse(progress.text.trim().replaceAll(',', '.'));
      if (proposed == null || proposed < 0 || proposed > 100) {
        return _toast('El porcentaje debe estar entre 0 y 100.');
      }
    }
    await _run(() => ref.read(reportReviewActionProvider.notifier).approve(
        reportId: report.id, progress: proposed, comment: comment.text));
  }

  Future<void> _approveTask(
      TaskProgressReport report, ProjectTask task, Project project) async {
    final proposed = report.approvalHistory['manager']?.proposedProgress;
    final progress =
        TextEditingController(text: _num(proposed ?? task.progressPercentage));
    final comment = TextEditingController();
    var showClient = true;
    var showPhotos = false;
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => StatefulBuilder(
            builder: (_, refresh) => AlertDialog(
                  title: const Text('Aprobar avance'),
                  content: SingleChildScrollView(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                    TextField(
                        controller: progress,
                        autofocus: true,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                            labelText: 'Avance total de la tarea',
                            suffixText: '%')),
                    const SizedBox(height: 6),
                    Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                            'Actual: ${_num(task.progressPercentage)}%'
                            '${proposed == null ? '' : ' · Propuesto por el gestor: ${_num(proposed)}%'}',
                            style: const TextStyle(
                                fontSize: 12, color: AppColors.muted))),
                    TextField(
                        controller: comment,
                        maxLines: 2,
                        decoration: const InputDecoration(
                            labelText: 'Comentario (opcional)')),
                    const SizedBox(height: 8),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: showClient,
                      onChanged: (value) => refresh(() {
                        showClient = value ?? false;
                        if (!showClient) showPhotos = false;
                      }),
                      title: const Text('Mostrar este avance al cliente'),
                      subtitle: const Text(
                          'La barra de la actividad avanza en la vista del cliente.'),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: showPhotos,
                      onChanged: showClient
                          ? (value) =>
                              refresh(() => showPhotos = value ?? false)
                          : null,
                      title: const Text('Mostrar también las fotos'),
                      subtitle: const Text(
                          'Si no, el cliente solo ve el porcentaje.'),
                    ),
                  ])),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(dialog, false),
                        child: const Text('Cancelar')),
                    FilledButton(
                        onPressed: () => Navigator.pop(dialog, true),
                        child: const Text('Confirmar')),
                  ],
                )));
    if (confirmed != true) return;
    final value = num.tryParse(progress.text.replaceAll(',', '.'));
    final error = TaskProgressReviewValidation.approve(
        newProgress: value, currentProgress: task.progressPercentage);
    if (error != null) return _toast(error);
    await _run(() => ref.read(reportReviewActionProvider.notifier).approve(
        reportId: report.id,
        progress: value!,
        comment: comment.text,
        clientProject: showClient ? project : null,
        clientActivityId: showClient ? task.activityId : null,
        clientPhotos: showPhotos ? report : null));
  }

  void _openPhoto(BuildContext context, String url) => showDialog<void>(
      context: context,
      builder: (dialog) => Dialog(
            insetPadding: const EdgeInsets.all(8),
            backgroundColor: Colors.black,
            child: Stack(children: [
              InteractiveViewer(
                  maxScale: 5,
                  child: Center(
                      child: Image.network(url,
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => const Icon(
                              Icons.broken_image_outlined,
                              color: Colors.white)))),
              Positioned(
                  top: 4,
                  right: 4,
                  child: IconButton(
                      onPressed: () => Navigator.pop(dialog),
                      icon: const Icon(Icons.close, color: Colors.white))),
            ]),
          ));

  Future<void> _reject(TaskProgressReport report) async {
    final comment = TextEditingController();
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
              title: const Text('Rechazar avance'),
              content: TextField(
                  controller: comment,
                  autofocus: true,
                  maxLines: 3,
                  decoration:
                      const InputDecoration(labelText: 'Motivo del rechazo')),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialog, false),
                    child: const Text('Cancelar')),
                FilledButton(
                    onPressed: () => Navigator.pop(dialog, true),
                    child: const Text('Rechazar'))
              ],
            ));
    if (confirmed != true) return;
    final error = TaskProgressReviewValidation.reject(comment.text);
    if (error != null) {
      _toast(error);
      return;
    }
    await _run(() => ref
        .read(reportReviewActionProvider.notifier)
        .reject(reportId: report.id, comment: comment.text));
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _saving = true);
    try {
      await action();
      if (mounted) _toast('Revision guardada.');
    } catch (error) {
      if (mounted) {
        _toast(error is ArgumentError
            ? 'Revisa los datos ingresados.'
            : AppErrorMapper.message(error));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _toast(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}

class _InfoCard extends StatelessWidget {
  const _InfoCard(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [_Label(label), Text(value)])));
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Text(text,
      style: const TextStyle(
          fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.muted));
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge(this.status);
  final TaskProgressReportStatus status;
  @override
  Widget build(BuildContext context) => Text(status.label,
      style: TextStyle(
          fontWeight: FontWeight.w800,
          color: status == TaskProgressReportStatus.approved
              ? AppColors.green
              : status == TaskProgressReportStatus.rejected
                  ? AppColors.danger
                  : AppColors.accent));
}

class _ReviewResult extends StatelessWidget {
  const _ReviewResult({required this.report});
  final TaskProgressReport report;
  @override
  Widget build(BuildContext context) => AppCard(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (report.approvalHistory.isNotEmpty) ...[
          const Text('Trazabilidad',
              style: TextStyle(fontWeight: FontWeight.w800)),
          ...report.approvalHistory.values.map((item) => Text(
              '${item.role?.label ?? '-'}: ${item.action} · ${_dateTime(item.createdAt?.toDate())}${(item.comment ?? '').isEmpty ? '' : ' · ${item.comment}'}')),
        ],
        if (report.status == TaskProgressReportStatus.rejected) ...[
          Text('Devuelto a: ${report.returnToRole?.label ?? '-'}'),
          Text('Motivo: ${report.rejectionComment ?? '-'}'),
        ],
        if (report.appliedObjectiveProgress != null)
          Text('Avance aplicado: ${_num(report.appliedObjectiveProgress!)}%'),
      ]));
}

String _num(num value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toString();
String _date(DateTime value) =>
    '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year}';
String _dateTime(DateTime? value) => value == null
    ? '-'
    : '${_date(value)} ${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
