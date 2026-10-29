/// Derived deadline state shared by project and operational tasks.
///
/// Dates are intentionally compared as local [DateTime] values. Firestore
/// timestamps represent an instant; `toDate()` converts it to the device's
/// local zone before this service receives it.
enum DeadlineStatus {
  noDueDate,
  upcoming,
  dueSoon,
  dueTomorrow,
  dueToday,
  overdue,
  completed,
  pendingReview,
}

enum DeadlineTaskType { projectTask, operationalTask }

class DeadlineService {
  const DeadlineService._();

  static DeadlineStatus getDeadlineStatus({
    required DateTime? dueDate,
    required String status,
    required DeadlineTaskType taskType,
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();
    final normalized = status.toLowerCase();
    if (_isFinal(normalized, taskType)) return DeadlineStatus.completed;
    // Submission is work completed by the assignee, awaiting the assigner's
    // review. It must never be represented as an overdue execution.
    if (taskType == DeadlineTaskType.operationalTask &&
        normalized == 'pending_review') {
      return DeadlineStatus.pendingReview;
    }
    if (dueDate == null) return DeadlineStatus.noDueDate;
    if (dueDate.isBefore(current)) return DeadlineStatus.overdue;

    final today = _day(current);
    final tomorrow = today.add(const Duration(days: 1));
    final dueDay = _day(dueDate);
    if (dueDay == today) return DeadlineStatus.dueToday;
    if (!dueDate.isAfter(current.add(const Duration(hours: 24)))) {
      return DeadlineStatus.dueSoon;
    }
    if (dueDay == tomorrow) return DeadlineStatus.dueTomorrow;
    return DeadlineStatus.upcoming;
  }

  static bool requiresAction({
    required String status,
    required DeadlineTaskType taskType,
  }) => !_isFinal(status.toLowerCase(), taskType) &&
      !(taskType == DeadlineTaskType.operationalTask &&
          status.toLowerCase() == 'pending_review');

  static bool _isFinal(String status, DeadlineTaskType type) => switch (type) {
        DeadlineTaskType.projectTask =>
          status == 'completed' || status == 'cancelled',
        DeadlineTaskType.operationalTask =>
          status == 'approved' || status == 'cancelled',
      };

  static DateTime _day(DateTime value) =>
      DateTime(value.year, value.month, value.day);
}

extension DeadlineStatusX on DeadlineStatus {
  String get label => switch (this) {
        DeadlineStatus.noDueDate => 'Sin fecha',
        DeadlineStatus.upcoming => 'Próxima',
        DeadlineStatus.dueSoon => 'Vence pronto',
        DeadlineStatus.dueTomorrow => 'Vence mañana',
        DeadlineStatus.dueToday => 'Vence hoy',
        DeadlineStatus.overdue => 'Vencida',
        DeadlineStatus.completed => 'Completada',
        DeadlineStatus.pendingReview => 'Pendiente de revisión',
      };

  String relativeLabel(DateTime? dueDate, {DateTime? now}) {
    if (this == DeadlineStatus.pendingReview || this == DeadlineStatus.completed) {
      return label;
    }
    if (dueDate == null) return label;
    final current = now ?? DateTime.now();
    if (this == DeadlineStatus.dueToday) {
      return 'Vence hoy · ${_time(dueDate)}';
    }
    final currentDay = DateTime(current.year, current.month, current.day);
    final dueDay = DateTime(dueDate.year, dueDate.month, dueDate.day);
    if (this == DeadlineStatus.dueTomorrow ||
        dueDay == currentDay.add(const Duration(days: 1))) {
      return 'Vence mañana';
    }
    if (this == DeadlineStatus.overdue) {
      final days = DateTime(current.year, current.month, current.day)
          .difference(DateTime(dueDate.year, dueDate.month, dueDate.day))
          .inDays;
      return days <= 1 ? 'Venció ayer' : 'Venció hace $days días';
    }
    final hours = dueDate.difference(current).inHours;
    return hours > 0 && hours < 24 ? 'Vence en $hours h' : label;
  }
}

String _time(DateTime value) =>
    '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
