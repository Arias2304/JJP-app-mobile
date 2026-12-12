import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../shared/widgets/input_formatters.dart';
import '../data/task_payment_repository.dart';
import '../domain/task_payment.dart';
import 'project_providers.dart';

/// Pago al trabajador de una tarea. Solo Admin hace la consulta.
final taskPaymentProvider =
    StreamProvider.autoDispose.family<TaskPayment?, String>((ref, taskId) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return Stream.value(null);
  return ref.watch(taskPaymentRepositoryProvider).watchForTask(taskId, user);
});

/// Pagos de todas las tareas de una obra (cotización interna, solo Admin).
final projectTaskPaymentsProvider =
    StreamProvider.autoDispose.family<List<TaskPayment>, String>(
        (ref, projectId) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return Stream.value(const []);
  return ref
      .watch(taskPaymentRepositoryProvider)
      .watchForProject(projectId, user);
});

/// Estado editable de las opciones que solo define el Admin en una tarea.
class TaskAdminOptionsValue {
  TaskAdminOptionsValue(
      {this.visibleToManagers = true,
      this.visibleToSupervisors = true,
      String payText = ''})
      : pay = TextEditingController(text: payText);
  bool visibleToManagers, visibleToSupervisors;
  final TextEditingController pay;

  num? get payAmount => parseCurrency(pay.text);
  void dispose() => pay.dispose();
}

/// Sección "Solo administrador" del formulario de tarea: quién la ve y cuánto
/// se le paga al trabajador. Los demás roles no la ven.
class TaskAdminOptions extends StatelessWidget {
  const TaskAdminOptions(
      {required this.value, required this.onChanged, super.key});
  final TaskAdminOptionsValue value;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 14, bottom: 6),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: AppColors.soft, borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Solo administrador',
              style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          const Text(
              'Por defecto la tarea la ven todos los gestores y supervisores de la obra. Si la ocultas a un rol, su aprobación del avance se salta.',
              style: TextStyle(color: AppColors.muted, fontSize: 12)),
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Visible para gestores'),
              value: value.visibleToManagers,
              onChanged: (yes) {
                value.visibleToManagers = yes;
                onChanged();
              }),
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Visible para supervisores'),
              value: value.visibleToSupervisors,
              onChanged: (yes) {
                value.visibleToSupervisors = yes;
                onChanged();
              }),
          const SizedBox(height: 6),
          TextFormField(
              controller: value.pay,
              keyboardType: TextInputType.number,
              inputFormatters: [
                LengthLimitingTextInputFormatter(15),
                AppInputFormatters.currency,
              ],
              decoration: const InputDecoration(
                  labelText: 'PAGO AL TRABAJADOR (OPCIONAL)',
                  prefixText: '\$ ',
                  helperText:
                      'Lo que se le paga por esta tarea. No lo ven gestores, supervisores ni trabajadores.')),
        ]),
      );
}
