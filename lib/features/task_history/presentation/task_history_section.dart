import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_error_state.dart';
import '../domain/task_activity.dart';
import 'task_history_providers.dart';

class TaskHistorySection extends ConsumerWidget {
  const TaskHistorySection({required this.taskId, super.key});
  final String taskId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activity = ref.watch(taskActivityProvider(taskId));
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Historial', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 9),
        activity.when(
          loading: () => const Center(
              child: Padding(
                  padding: EdgeInsets.all(16),
                  child: CircularProgressIndicator())),
          error: (error, _) => AppErrorState(
            error: error,
            title: 'No fue posible cargar el historial.',
            onRetry: () => ref.invalidate(taskActivityProvider(taskId)),
          ),
          data: (items) => items.isEmpty
              ? const AppCard(child: Text('Aún no hay actividad registrada.'))
              : Container(
                  decoration: const BoxDecoration(
                      border: Border(
                          left: BorderSide(color: AppColors.border, width: 2))),
                  margin: const EdgeInsets.only(left: 8),
                  padding: const EdgeInsets.only(left: 14),
                  child:
                      Column(children: items.map(_ActivityCard.new).toList())),
        ),
      ]),
    );
  }
}

class _ActivityCard extends StatelessWidget {
  const _ActivityCard(this.item);
  final TaskActivity item;

  String get _title => switch (item.kind) {
        'report_submitted' => 'Avance enviado',
        'report_approved' => 'Avance aprobado',
        'report_rejected' => 'Avance rechazado',
        'question' => 'Nueva duda',
        'reply' => 'Respuesta',
        'escalated' => 'Hilo escalado al administrador',
        _ => 'Comentario interno',
      };

  @override
  Widget build(BuildContext context) {
    final date = item.createdAt?.toDate();
    final beforeAfter = item.objectiveBefore != null
        ? 'Objetivo ${item.objectiveBefore}% → ${item.objectiveAfter}%\n'
            'Tarea ${item.taskBefore}% → ${item.taskAfter}%'
        : null;
    return Stack(clipBehavior: Clip.none, children: [
      Positioned(
          left: -21,
          top: 17,
          child: Container(
              width: 12,
              height: 12,
              decoration: const BoxDecoration(
                  color: AppColors.accent, shape: BoxShape.circle))),
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: AppCard(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_title, style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 3),
            Text('${item.actorName} · ${item.actorRole}',
                style: const TextStyle(fontSize: 11, color: AppColors.muted)),
            if (date != null)
              Text(_dateTime(date),
                  style: const TextStyle(fontSize: 11, color: AppColors.muted)),
            if (item.objectiveTitle != null) ...[
              const SizedBox(height: 7),
              Text('Objetivo: ${item.objectiveTitle}',
                  style: const TextStyle(fontSize: 12)),
            ],
            if (item.message.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(item.message, style: const TextStyle(fontSize: 12)),
            ],
            if (beforeAfter != null) ...[
              const SizedBox(height: 7),
              Text(beforeAfter,
                  style:
                      const TextStyle(fontSize: 12, color: AppColors.primary)),
            ],
            if (item.photos.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('${item.photos.length} fotografía(s) adjunta(s)',
                  style: const TextStyle(fontSize: 11, color: AppColors.muted)),
            ],
          ]),
        ),
      ),
    ]);
  }
}

String _dateTime(DateTime value) =>
    '${value.day}/${value.month}/${value.year} ${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
