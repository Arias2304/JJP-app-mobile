import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/errors/app_error_mapper.dart';
import '../../../shared/widgets/app_card.dart';
import '../../projects/domain/project_task.dart';
import '../../projects/presentation/project_providers.dart';
import '../../users/domain/user_profile.dart';
import '../domain/task_comment.dart';
import 'task_comment_providers.dart';

class TaskCommentsSection extends ConsumerWidget {
  const TaskCommentsSection({required this.task, super.key});
  final ProjectTask task;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    if (user == null || user.role == UserRole.client) return const SizedBox();
    final threads = ref.watch(taskCommentThreadsProvider(task.id));
    final canCreate = user.role == UserRole.supervisor ||
        user.role == UserRole.manager ||
        (user.role == UserRole.worker &&
            task.assignedUserIds.contains(user.uid));
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
              child: Text('Comentarios y dudas',
                  style: Theme.of(context).textTheme.titleMedium)),
          if (canCreate)
            TextButton.icon(
              onPressed: () => _showNewThread(context, task),
              icon: const Icon(Icons.add_comment_outlined, size: 18),
              label: const Text('Nueva duda'),
            ),
        ]),
        const SizedBox(height: 4),
        threads.when(
          loading: () => const Padding(
              padding: EdgeInsets.all(18), child: CircularProgressIndicator()),
          error: (error, _) => AppCard(
              child: Text(
                  'No fue posible cargar los comentarios.\n${AppErrorMapper.message(error)}',
                  style: const TextStyle(color: AppColors.danger))),
          data: (items) => items.isEmpty
              ? const AppCard(
                  child: Text('Aún no hay comentarios ni dudas en esta tarea.',
                      style: TextStyle(color: AppColors.muted)))
              : Column(
                  children: items
                      .map((thread) => Padding(
                            padding: const EdgeInsets.only(bottom: 9),
                            child: _ThreadCard(thread: thread),
                          ))
                      .toList(),
                ),
        ),
      ]),
    );
  }
}

class _ThreadCard extends ConsumerWidget {
  const _ThreadCard({required this.thread});
  final TaskComment thread;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AppCard(
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            builder: (_) => _ThreadSheet(
                threadId: thread.threadId, projectId: thread.projectId),
          ),
          child: Padding(
            padding: const EdgeInsets.all(2),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                    child: Text(thread.authorRole.label,
                        style: const TextStyle(fontWeight: FontWeight.w800))),
                _StatusBadge(thread.status),
              ]),
              const SizedBox(height: 5),
              Text(thread.message,
                  maxLines: 3, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 8),
              Text(
                'Dirigido a: ${_roleLabel(thread.targetRole)} · ${_dateTime(thread.createdAt)}',
                style: const TextStyle(fontSize: 11, color: AppColors.muted),
              ),
              const SizedBox(height: 5),
              const Text('Ver hilo y responder',
                  style: TextStyle(
                      fontSize: 12,
                      color: AppColors.primary,
                      fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
      );
}

class _ThreadSheet extends ConsumerStatefulWidget {
  const _ThreadSheet({required this.threadId, required this.projectId});
  final String threadId, projectId;
  @override
  ConsumerState<_ThreadSheet> createState() => _ThreadSheetState();
}

class _ThreadSheetState extends ConsumerState<_ThreadSheet> {
  final _reply = TextEditingController();
  @override
  void dispose() {
    _reply.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final comments = ref.watch(taskCommentThreadProvider(
        (threadId: widget.threadId, projectId: widget.projectId)));
    final user = ref.watch(currentUserProvider);
    final action = ref.watch(taskCommentActionProvider);
    return SafeArea(
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: .82,
        minChildSize: .5,
        maxChildSize: .95,
        builder: (context, scrollController) => comments.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => Center(
              child: Text(
                  'No fue posible abrir el hilo.\n${AppErrorMapper.message(error)}')),
          data: (items) {
            if (items.isEmpty) {
              return const Center(
                  child: Text('El hilo ya no está disponible.'));
            }
            final root = items.firstWhere((item) => item.isRoot,
                orElse: () => items.first);
            final canReply = user != null &&
                root.status != TaskCommentStatus.closed &&
                ((user.role == UserRole.worker && root.authorId == user.uid) ||
                    user.role == UserRole.supervisor ||
                    user.role == UserRole.manager ||
                    user.role == UserRole.admin);
            final canEscalate = user?.role == UserRole.supervisor &&
                root.targetRole == 'supervisor' &&
                root.status != TaskCommentStatus.closed;
            final canClose = (user?.role == UserRole.supervisor ||
                    user?.role == UserRole.admin) &&
                root.status != TaskCommentStatus.closed;
            return Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 10, 8),
                child: Row(children: [
                  Expanded(
                      child: Text('Conversación',
                          style: Theme.of(context).textTheme.titleLarge)),
                  _StatusBadge(root.status),
                  IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close)),
                ]),
              ),
              if (canEscalate || canClose)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Wrap(spacing: 8, children: [
                    if (canEscalate)
                      OutlinedButton.icon(
                        onPressed: action.isLoading
                            ? null
                            : () async {
                                final ok = await ref
                                    .read(taskCommentActionProvider.notifier)
                                    .escalate(root);
                                if (context.mounted) {
                                  _showResult(context, ok,
                                      'Hilo escalado al administrador.');
                                }
                              },
                        icon: const Icon(Icons.north_east, size: 17),
                        label: const Text('Escalar al administrador'),
                      ),
                    if (canClose)
                      OutlinedButton.icon(
                        onPressed: action.isLoading
                            ? null
                            : () async {
                                final ok = await ref
                                    .read(taskCommentActionProvider.notifier)
                                    .close(root);
                                if (context.mounted) {
                                  _showResult(context, ok, 'Hilo cerrado.');
                                }
                              },
                        icon: const Icon(Icons.task_alt_outlined, size: 17),
                        label: const Text('Cerrar hilo'),
                      ),
                  ]),
                ),
              const Divider(),
              Expanded(
                child: ListView.builder(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
                  itemCount: items.length,
                  itemBuilder: (_, index) =>
                      _MessageCard(comment: items[index]),
                ),
              ),
              if (canReply)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                      18, 8, 18, 12 + MediaQuery.viewInsetsOf(context).bottom),
                  child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _reply,
                            minLines: 1,
                            maxLines: 4,
                            maxLength: 2000,
                            decoration: const InputDecoration(
                                hintText: 'Escribir respuesta...'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filled(
                          onPressed: action.isLoading
                              ? null
                              : () async {
                                  final ok = await ref
                                      .read(taskCommentActionProvider.notifier)
                                      .reply(root: root, message: _reply.text);
                                  if (ok) {
                                    _reply.clear();
                                  }
                                  if (context.mounted) {
                                    _showResult(
                                        context, ok, 'Respuesta enviada.');
                                  }
                                },
                          icon: action.isLoading
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.send),
                          tooltip: 'Enviar respuesta',
                        )
                      ]),
                )
              else if (root.status == TaskCommentStatus.closed)
                const Padding(
                    padding: EdgeInsets.all(18),
                    child: Text(
                        'Este hilo está cerrado. Solo permanece disponible para consulta.',
                        style: TextStyle(color: AppColors.muted))),
            ]);
          },
        ),
      ),
    );
  }
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({required this.comment});
  final TaskComment comment;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: comment.isRoot ? AppColors.soft : Colors.white,
          border: Border.all(color: const Color(0xFFD9E1E2)),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(comment.authorRole.label,
                style: const TextStyle(fontWeight: FontWeight.w800)),
            const Spacer(),
            Text(_dateTime(comment.createdAt),
                style: const TextStyle(fontSize: 10, color: AppColors.muted)),
          ]),
          const SizedBox(height: 6),
          Text(comment.message),
          const SizedBox(height: 7),
          Text('Dirigido a: ${_roleLabel(comment.targetRole)}',
              style: const TextStyle(fontSize: 11, color: AppColors.muted)),
        ]),
      );
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge(this.status);
  final TaskCommentStatus status;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
            color: status == TaskCommentStatus.closed
                ? AppColors.soft
                : const Color(0xFFFFF0E8),
            borderRadius: BorderRadius.circular(99)),
        child: Text(status.label,
            style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: AppColors.accent)),
      );
}

Future<void> _showNewThread(BuildContext context, ProjectTask task) =>
    showDialog<void>(
      context: context,
      builder: (_) => _NewThreadDialog(task: task),
    );

class _NewThreadDialog extends ConsumerStatefulWidget {
  const _NewThreadDialog({required this.task});
  final ProjectTask task;
  @override
  ConsumerState<_NewThreadDialog> createState() => _NewThreadDialogState();
}

class _NewThreadDialogState extends ConsumerState<_NewThreadDialog> {
  final _message = TextEditingController();
  TaskCommentType _type = TaskCommentType.question;
  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final action = ref.watch(taskCommentActionProvider);
    final destination =
        user?.role == UserRole.worker ? 'Supervisor' : 'Administrador';
    return AlertDialog(
      title: const Text('Nueva duda o comentario'),
      content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<TaskCommentType>(
          initialValue: _type,
          decoration: const InputDecoration(labelText: 'Tipo'),
          items: const [
            DropdownMenuItem(
                value: TaskCommentType.question, child: Text('Duda')),
            DropdownMenuItem(
                value: TaskCommentType.comment, child: Text('Comentario')),
          ],
          onChanged: action.isLoading
              ? null
              : (value) => setState(() => _type = value!),
        ),
        const SizedBox(height: 12),
        TextField(
            controller: _message,
            maxLength: 2000,
            minLines: 3,
            maxLines: 6,
            decoration: const InputDecoration(labelText: 'Mensaje')),
        Align(
            alignment: Alignment.centerLeft,
            child: Text('Dirigido a: $destination',
                style: const TextStyle(color: AppColors.muted, fontSize: 12))),
      ])),
      actions: [
        TextButton(
            onPressed: action.isLoading ? null : () => Navigator.pop(context),
            child: const Text('Cancelar')),
        FilledButton(
          onPressed: action.isLoading
              ? null
              : () async {
                  final ok = await ref
                      .read(taskCommentActionProvider.notifier)
                      .createThread(
                          task: widget.task,
                          type: _type,
                          message: _message.text);
                  if (!context.mounted) return;
                  if (ok) Navigator.pop(context);
                  _showResult(context, ok, 'Comentario enviado.');
                },
          child: action.isLoading
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Enviar'),
        ),
      ],
    );
  }
}

void _showResult(BuildContext context, bool ok, String success) {
  final state = ProviderScope.containerOf(context, listen: false)
      .read(taskCommentActionProvider);
  final message = ok
      ? success
      : state.whenOrNull(error: (error, _) => AppErrorMapper.message(error)) ??
          'No fue posible completar la acción.';
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

String _roleLabel(String role) => switch (role) {
      'admin' => 'Administrador',
      'manager' => 'Gestor',
      'worker' => 'Trabajador',
      _ => 'Supervisor',
    };

String _dateTime(Timestamp? value) {
  if (value == null) return 'Ahora';
  final date = value.toDate();
  return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
}
