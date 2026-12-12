import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_error_state.dart';
import '../../../shared/widgets/app_loader.dart';
import '../../../shared/widgets/app_navigation_drawer.dart';
import '../../deadlines/domain/deadline_service.dart';
import '../../projects/domain/project.dart';
import '../../projects/presentation/project_providers.dart';
import '../../users/domain/user_profile.dart';
import '../domain/calendar_item.dart';
import 'calendar_providers.dart';

class CalendarPage extends ConsumerStatefulWidget {
  const CalendarPage({this.initialDeadline, super.key});

  /// Filtro de vencimiento con el que se abre (por ejemplo, "Vencidas" desde
  /// el inicio). Muestra la lista de pendientes, que incluye fechas pasadas.
  final CalendarDeadlineFilter? initialDeadline;

  @override
  ConsumerState<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends ConsumerState<CalendarPage> {
  @override
  void initState() {
    super.initState();
    final deadline = widget.initialDeadline;
    if (deadline != null && deadline != CalendarDeadlineFilter.all) {
      ref.read(calendarViewModeProvider.notifier).state = CalendarViewMode.list;
      ref.read(calendarListRangeProvider.notifier).state =
          CalendarListRange.deadlines;
      ref.read(calendarFiltersProvider.notifier).state =
          CalendarFilters(deadline: deadline);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mode = ref.watch(calendarViewModeProvider);
    final items = ref.watch(calendarItemsProvider);
    final filters = ref.watch(calendarFiltersProvider);
    final user = ref.watch(currentUserProvider);
    final projects = user?.role == UserRole.worker
        ? const <Project>[]
        : ref.watch(projectsProvider).valueOrNull ?? const <Project>[];
    return AppNavigationScaffold(
      title: 'Mi calendario',
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 6),
          child: SegmentedButton<CalendarViewMode>(
            segments: const [
              ButtonSegment(
                  value: CalendarViewMode.list,
                  label: Text('Lista'),
                  icon: Icon(Icons.view_agenda_outlined)),
              ButtonSegment(
                  value: CalendarViewMode.calendar,
                  label: Text('Calendario'),
                  icon: Icon(Icons.calendar_month_outlined)),
            ],
            selected: {mode},
            onSelectionChanged: (selection) => ref
                .read(calendarViewModeProvider.notifier)
                .state = selection.first,
          ),
        ),
        _FilterBar(filters: filters, projects: projects),
        Expanded(
          child: items.when(
            loading: () => const AppLoader(),
            error: (error, _) => AppErrorState(
              error: error,
              title: 'No fue posible cargar el calendario.',
              onRetry: () => ref.invalidate(calendarItemsProvider),
            ),
            data: (allItems) {
              final filtered = allItems.where(filters.allows).toList();
              return mode == CalendarViewMode.calendar
                  ? _CalendarBody(items: filtered, projects: projects)
                  : ref.watch(calendarListRangeProvider) ==
                          CalendarListRange.deadlines
                      ? _DeadlineListBody(items: filtered, projects: projects)
                      : _ListBody(items: filtered, projects: projects);
            },
          ),
        ),
      ]),
    );
  }
}

class _FilterBar extends ConsumerWidget {
  const _FilterBar({required this.filters, required this.projects});
  final CalendarFilters filters;
  final List<Project> projects;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final listRange = ref.watch(calendarListRangeProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 8),
      child: Column(children: [
        Row(children: [
          Expanded(
            child: _Picker<CalendarItemTypeFilter>(
              value: filters.type,
              items: CalendarItemTypeFilter.values,
              label: (value) => value.label,
              onChanged: (value) => ref
                  .read(calendarFiltersProvider.notifier)
                  .state = filters.copyWith(type: value),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _Picker<CalendarStatusFilter>(
              value: filters.status,
              items: CalendarStatusFilter.values,
              label: (value) => value.label,
              onChanged: (value) => ref
                  .read(calendarFiltersProvider.notifier)
                  .state = filters.copyWith(status: value),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        _Picker<CalendarDeadlineFilter>(
          value: filters.deadline,
          items: CalendarDeadlineFilter.values,
          label: (value) => value.label,
          onChanged: (value) => ref
              .read(calendarFiltersProvider.notifier)
              .state = filters.copyWith(deadline: value),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: DropdownButtonFormField<String?>(
              initialValue: filters.projectId,
              isExpanded: true,
              decoration:
                  const InputDecoration(labelText: 'OBRA', isDense: true),
              items: [
                const DropdownMenuItem<String?>(
                    value: null, child: Text('Todas las obras')),
                ...projects.map((project) => DropdownMenuItem<String?>(
                    value: project.id,
                    child:
                        Text(project.name, overflow: TextOverflow.ellipsis))),
              ],
              onChanged: (value) =>
                  ref.read(calendarFiltersProvider.notifier).state =
                      value == null
                          ? filters.copyWith(clearProject: true)
                          : filters.copyWith(projectId: value),
            ),
          ),
          if (ref.watch(calendarViewModeProvider) == CalendarViewMode.list) ...[
            const SizedBox(width: 8),
            Expanded(
              child: _Picker<CalendarListRange>(
                value: listRange,
                items: CalendarListRange.values,
                label: (value) => value.label,
                onChanged: (value) =>
                    ref.read(calendarListRangeProvider.notifier).state = value,
              ),
            ),
          ],
        ]),
      ]),
    );
  }
}

class _Picker<T> extends StatelessWidget {
  const _Picker(
      {required this.value,
      required this.items,
      required this.label,
      required this.onChanged});
  final T value;
  final List<T> items;
  final String Function(T) label;
  final ValueChanged<T> onChanged;
  @override
  Widget build(BuildContext context) => DropdownButtonFormField<T>(
      initialValue: value,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'FILTRO', isDense: true),
      items: items
          .map((item) => DropdownMenuItem(
              value: item,
              child: Text(label(item), overflow: TextOverflow.ellipsis)))
          .toList(),
      onChanged: (item) {
        if (item != null) onChanged(item);
      });
}

class _CalendarBody extends ConsumerWidget {
  const _CalendarBody({required this.items, required this.projects});
  final List<CalendarItem> items;
  final List<Project> projects;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visibleMonth = ref.watch(calendarVisibleMonthProvider);
    final selectedDay = ref.watch(calendarSelectedDayProvider);
    final selectedItems = items
        .where((item) => _isSameDay(item.effectiveDate!, selectedDay))
        .toList();
    return ListView(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
        children: [
          _MonthGrid(
              month: visibleMonth, selectedDay: selectedDay, items: items),
          const SizedBox(height: 16),
          Text(_longDate(selectedDay),
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          _Agenda(
              items: selectedItems,
              projects: projects,
              empty: 'No tienes tareas programadas para este día.'),
        ]);
  }
}

class _MonthGrid extends ConsumerWidget {
  const _MonthGrid(
      {required this.month, required this.selectedDay, required this.items});
  final DateTime month, selectedDay;
  final List<CalendarItem> items;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final first = DateTime(month.year, month.month);
    final days = DateTime(month.year, month.month + 1, 0).day;
    final leading = first.weekday - 1;
    return AppCard(
        child: Column(children: [
      Row(children: [
        IconButton(
          tooltip: 'Mes anterior',
          onPressed: () {
            final previous = DateTime(month.year, month.month - 1);
            ref.read(calendarVisibleMonthProvider.notifier).state = previous;
            ref.read(calendarSelectedDayProvider.notifier).state = previous;
          },
          icon: const Icon(Icons.chevron_left),
        ),
        Expanded(
            child: Text(_monthYear(month),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium)),
        IconButton(
          tooltip: 'Mes siguiente',
          onPressed: () {
            final next = DateTime(month.year, month.month + 1);
            ref.read(calendarVisibleMonthProvider.notifier).state = next;
            ref.read(calendarSelectedDayProvider.notifier).state = next;
          },
          icon: const Icon(Icons.chevron_right),
        ),
      ]),
      TextButton.icon(
        onPressed: () {
          final today = calendarDay(DateTime.now());
          ref.read(calendarVisibleMonthProvider.notifier).state =
              DateTime(today.year, today.month);
          ref.read(calendarSelectedDayProvider.notifier).state = today;
        },
        icon: const Icon(Icons.today_outlined, size: 16),
        label: const Text('Hoy'),
      ),
      Row(children: [
        for (final label in ['L', 'M', 'X', 'J', 'V', 'S', 'D'])
          Expanded(
              child: Center(
                  child: Text(label,
                      style: TextStyle(
                          fontSize: 11,
                          color: AppColors.muted,
                          fontWeight: FontWeight.w700)))),
      ]),
      const SizedBox(height: 4),
      GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: leading + days,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7, childAspectRatio: .9),
        itemBuilder: (context, index) {
          if (index < leading) return const SizedBox.shrink();
          final date = DateTime(month.year, month.month, index - leading + 1);
          final count = items
              .where((item) => _isSameDay(item.effectiveDate!, date))
              .length;
          final selected = _isSameDay(date, selectedDay);
          final today = _isSameDay(date, DateTime.now());
          return InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () =>
                ref.read(calendarSelectedDayProvider.notifier).state = date,
            child:
                Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Container(
                width: 31,
                height: 31,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected
                        ? AppColors.primary
                        : (today ? AppColors.soft : null)),
                child: Text('${date.day}',
                    style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: selected ? Colors.white : AppColors.ink)),
              ),
              SizedBox(
                  height: 7,
                  child: count == 0
                      ? null
                      : Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: List.generate(
                              count > 3 ? 3 : count,
                              (_) => const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 1),
                                  child: Icon(Icons.circle,
                                      size: 4, color: AppColors.accent))))),
            ]),
          );
        },
      ),
    ]));
  }
}

class _ListBody extends StatelessWidget {
  const _ListBody({required this.items, required this.projects});
  final List<CalendarItem> items;
  final List<Project> projects;
  @override
  Widget build(BuildContext context) {
    final groups = <DateTime, List<CalendarItem>>{};
    for (final item in items) {
      final day = calendarDay(item.effectiveDate!);
      (groups[day] ??= []).add(item);
    }
    final dates = groups.keys.toList()..sort();
    return ListView(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
        children: [
          if (dates.isEmpty)
            const _EmptyState('No tienes tareas programadas en este rango.'),
          for (final date in dates) ...[
            Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 8),
                child: Text(_dayHeading(date),
                    style: Theme.of(context).textTheme.titleMedium)),
            _Agenda(items: groups[date]!, projects: projects, empty: ''),
          ],
        ]);
  }
}

class _DeadlineListBody extends StatelessWidget {
  const _DeadlineListBody({required this.items, required this.projects});
  final List<CalendarItem> items;
  final List<Project> projects;

  @override
  Widget build(BuildContext context) {
    final active = items.where((item) =>
        item.deadlineStatus != DeadlineStatus.completed &&
        item.deadlineStatus != DeadlineStatus.noDueDate);
    final groups = <(String, List<CalendarItem>)>[
      (
        'VENCIDAS',
        active
            .where((item) => item.deadlineStatus == DeadlineStatus.overdue)
            .toList()
      ),
      (
        'VENCEN HOY',
        active
            .where((item) => item.deadlineStatus == DeadlineStatus.dueToday)
            .toList()
      ),
      (
        'PRÓXIMAS',
        active
            .where((item) =>
                item.deadlineStatus == DeadlineStatus.dueSoon ||
                item.deadlineStatus == DeadlineStatus.dueTomorrow ||
                item.deadlineStatus == DeadlineStatus.upcoming)
            .toList()
      ),
      (
        'PENDIENTES DE REVISIÓN',
        active
            .where(
                (item) => item.deadlineStatus == DeadlineStatus.pendingReview)
            .toList()
      ),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
      children: [
        if (groups.every((group) => group.$2.isEmpty))
          const _EmptyState('No tienes vencimientos pendientes.'),
        for (final group in groups.where((group) => group.$2.isNotEmpty)) ...[
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 8),
            child:
                Text(group.$1, style: Theme.of(context).textTheme.titleMedium),
          ),
          _Agenda(items: group.$2, projects: projects, empty: ''),
        ],
      ],
    );
  }
}

class _Agenda extends StatelessWidget {
  const _Agenda(
      {required this.items, required this.projects, required this.empty});
  final List<CalendarItem> items;
  final List<Project> projects;
  final String empty;
  @override
  Widget build(BuildContext context) {
    final sorted = [...items]..sort((a, b) {
        if (a.scheduledStart == null && b.scheduledStart != null) return -1;
        if (a.scheduledStart != null && b.scheduledStart == null) return 1;
        return a.effectiveDate!.compareTo(b.effectiveDate!);
      });
    if (sorted.isEmpty) return _EmptyState(empty);
    final projectNames = {
      for (final project in projects) project.id: project.name
    };
    return Column(
        children: sorted
            .map((item) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _CalendarItemCard(
                      item: item,
                      projectName: item.projectId == null
                          ? null
                          : projectNames[item.projectId] ?? item.projectName),
                ))
            .toList());
  }
}

class _CalendarItemCard extends StatelessWidget {
  const _CalendarItemCard({required this.item, this.projectName});
  final CalendarItem item;
  final String? projectName;
  @override
  Widget build(BuildContext context) {
    final projectTask = item.sourceType == CalendarSourceType.projectTask;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => projectTask
          ? context.push('/projects/${item.projectId}/tasks/${item.sourceId}')
          : context.push('/operational-tasks/${item.sourceId}'),
      child: AppCard(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
            width: 55,
            child: Text(_timeRange(item),
                style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                    color: AppColors.primary))),
        const SizedBox(width: 6),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Chip(
            visualDensity: VisualDensity.compact,
            label: Text(item.sourceLabel,
                style:
                    const TextStyle(fontSize: 10, fontWeight: FontWeight.w800)),
            avatar: Icon(
                projectTask
                    ? Icons.apartment_outlined
                    : Icons.assignment_outlined,
                size: 14),
          ),
          Text(item.title, style: const TextStyle(fontWeight: FontWeight.w800)),
          if (projectName != null)
            Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(projectName!,
                    style:
                        const TextStyle(fontSize: 12, color: AppColors.muted))),
          const SizedBox(height: 5),
          Text('${item.priority} · ${_statusLabel(item.status)}',
              style: const TextStyle(fontSize: 11, color: AppColors.muted)),
          const SizedBox(height: 3),
          Text(item.deadlineStatus.relativeLabel(item.dueDate),
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: item.deadlineStatus.name == 'overdue'
                      ? AppColors.danger
                      : AppColors.accent)),
        ])),
      ])),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState(this.message);
  final String message;
  @override
  Widget build(BuildContext context) => AppCard(
      child: Padding(
          padding: const EdgeInsets.all(10),
          child: Text(message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.muted))));
}

const _months = [
  'enero',
  'febrero',
  'marzo',
  'abril',
  'mayo',
  'junio',
  'julio',
  'agosto',
  'septiembre',
  'octubre',
  'noviembre',
  'diciembre'
];
const _weekdays = [
  'lunes',
  'martes',
  'miércoles',
  'jueves',
  'viernes',
  'sábado',
  'domingo'
];
bool _isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;
String _monthYear(DateTime value) =>
    '${_months[value.month - 1][0].toUpperCase()}${_months[value.month - 1].substring(1)} ${value.year}';
String _longDate(DateTime value) =>
    '${_weekdays[value.weekday - 1][0].toUpperCase()}${_weekdays[value.weekday - 1].substring(1)} ${value.day} de ${_months[value.month - 1]}';
String _dayHeading(DateTime value) {
  final today = calendarDay(DateTime.now());
  if (_isSameDay(value, today)) {
    return 'HOY – ${value.day} ${_months[value.month - 1].substring(0, 3).toUpperCase()}';
  }
  if (_isSameDay(value, today.add(const Duration(days: 1)))) {
    return 'MAÑANA – ${value.day} ${_months[value.month - 1].substring(0, 3).toUpperCase()}';
  }
  return '${_weekdays[value.weekday - 1].toUpperCase()} – ${value.day} ${_months[value.month - 1].substring(0, 3).toUpperCase()}';
}

String _two(int value) => value.toString().padLeft(2, '0');
String _timeRange(CalendarItem item) => item.scheduledStart == null
    ? 'Sin horario'
    : '${_two(item.scheduledStart!.hour)}:${_two(item.scheduledStart!.minute)}${item.scheduledEnd == null ? '' : ' – ${_two(item.scheduledEnd!.hour)}:${_two(item.scheduledEnd!.minute)}'}';
String _statusLabel(String status) => switch (status) {
      'in_progress' => 'En curso',
      'pending_review' => 'Pendiente de revisión',
      'completed' || 'approved' => 'Completada',
      'rejected' => 'Rechazada',
      'cancelled' => 'Cancelada',
      _ => 'Pendiente',
    };
