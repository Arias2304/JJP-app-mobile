/// Lo que se le paga al trabajador por una tarea. Es parte de la cotización
/// interna, que solo ve el Admin.
class TaskPayment {
  const TaskPayment({
    required this.taskId,
    required this.projectId,
    required this.amount,
    this.activityId,
  });

  final String taskId, projectId;
  final String? activityId;
  final num amount;

  factory TaskPayment.fromMap(String id, Map<String, dynamic> data) =>
      TaskPayment(
        taskId: data['taskId'] as String? ?? id,
        projectId: data['projectId'] as String? ?? '',
        activityId: data['activityId'] as String?,
        amount: data['workerPayAmount'] as num? ?? 0,
      );
}

/// Cotización interna de un ítem/actividad: lo que paga el cliente contra lo
/// que se paga a los trabajadores en sus tareas.
class InternalQuoteLine {
  const InternalQuoteLine({required this.clientValue, required this.workerPay});
  final num clientValue, workerPay;

  /// Ganancia bruta: cobrado al cliente menos pagado a trabajadores.
  num get margin => clientValue - workerPay;

  /// Porcentaje de ganancia sobre lo cobrado; null si no se cobra nada.
  num? get marginPercentage =>
      clientValue == 0 ? null : (margin * 100 / clientValue);

  /// Suma los pagos de las tareas de una actividad.
  static num payFor(String? activityId, Iterable<TaskPayment> payments) =>
      activityId == null
          ? 0
          : payments
              .where((payment) => payment.activityId == activityId)
              .fold<num>(0, (total, payment) => total + payment.amount);
}
