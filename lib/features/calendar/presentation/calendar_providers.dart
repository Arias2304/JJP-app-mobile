import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../projects/presentation/project_providers.dart';
import '../../users/domain/user_profile.dart';
import '../data/calendar_repository.dart';
import '../domain/calendar_item.dart';

enum CalendarViewMode { list, calendar }

enum CalendarListRange { today, next7Days, deadlines, all }

extension CalendarListRangeX on CalendarListRange {
  String get label => switch (this) {
        CalendarListRange.today => 'Hoy',
        CalendarListRange.next7Days => 'Próximos 7 días',
        CalendarListRange.deadlines => 'Pendientes',
        CalendarListRange.all => 'Todas',
      };
}

class CalendarRange {
  const CalendarRange(this.start, this.end);
  final DateTime start, end;
}

DateTime calendarDay(DateTime value) =>
    DateTime(value.year, value.month, value.day);

CalendarRange calendarMonthRange(DateTime visibleMonth) {
  final start = DateTime(visibleMonth.year, visibleMonth.month);
  return CalendarRange(start, DateTime(start.year, start.month + 1));
}

final calendarViewModeProvider = StateProvider.autoDispose<CalendarViewMode>(
    (_) => CalendarViewMode.calendar);
final calendarVisibleMonthProvider = StateProvider.autoDispose<DateTime>(
    (_) => DateTime(DateTime.now().year, DateTime.now().month));
final calendarSelectedDayProvider =
    StateProvider.autoDispose<DateTime>((_) => calendarDay(DateTime.now()));
final calendarFiltersProvider =
    StateProvider.autoDispose<CalendarFilters>((_) => const CalendarFilters());
final calendarListRangeProvider = StateProvider.autoDispose<CalendarListRange>(
    (_) => CalendarListRange.next7Days);

CalendarRange _itemsRange(
    CalendarViewMode mode, DateTime visibleMonth, CalendarListRange listRange) {
  if (mode == CalendarViewMode.calendar) {
    return calendarMonthRange(visibleMonth);
  }
  final today = calendarDay(DateTime.now());
  return switch (listRange) {
    CalendarListRange.today =>
      CalendarRange(today, today.add(const Duration(days: 1))),
    CalendarListRange.next7Days =>
      CalendarRange(today, today.add(const Duration(days: 7))),
    // Incluye vencidas antiguas: el inicio las cuenta sin límite de fecha.
    CalendarListRange.deadlines => CalendarRange(
        DateTime(today.year - 2, today.month),
        today.add(const Duration(days: 2))),
    // A bounded window avoids an unbounded Firestore download while still
    // making the list useful for planning and recent follow-up.
    CalendarListRange.all => CalendarRange(
        DateTime(today.year, today.month - 3),
        DateTime(today.year + 1, today.month + 1)),
  };
}

final calendarRangeProvider =
    Provider.autoDispose<CalendarRange>((ref) => _itemsRange(
          ref.watch(calendarViewModeProvider),
          ref.watch(calendarVisibleMonthProvider),
          ref.watch(calendarListRangeProvider),
        ));

final calendarItemsProvider =
    StreamProvider.autoDispose<List<CalendarItem>>((ref) {
  final actor = ref.watch(currentUserProvider);
  final range = ref.watch(calendarRangeProvider);
  if (actor == null) return Stream.value(const []);
  // Workers do not have read access to administrative project documents.
  // Their task views already include the safe project label needed here.
  final projectIds = actor.role == UserRole.worker
      ? const <String>[]
      : (ref.watch(projectsProvider).valueOrNull ?? const [])
          .map((project) => project.id)
          .toList();
  // Admin lee todas las tareas: se ocultan las de obras eliminadas.
  final active = actor.role == UserRole.admin
      ? ref
          .watch(projectsProvider)
          .valueOrNull
          ?.map((project) => project.id)
          .toSet()
      : null;
  return ref
      .watch(calendarRepositoryProvider)
      .watchItemsForRange(
        actor: actor,
        accessibleProjectIds: projectIds,
        start: range.start,
        end: range.end,
      )
      .map((items) => active == null
          ? items
          : items
              .where((item) =>
                  item.projectId == null || active.contains(item.projectId))
              .toList());
});
