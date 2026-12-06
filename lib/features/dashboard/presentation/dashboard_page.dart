import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_error_state.dart';
import '../../../shared/widgets/app_navigation_drawer.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../calendar/domain/calendar_item.dart';
import '../../calendar/presentation/calendar_providers.dart';
import '../../projects/domain/project.dart';
import '../../users/domain/user_profile.dart';
import '../domain/dashboard_summary.dart';
import 'client_home_page.dart';
import 'dashboard_providers.dart';

class DashboardPage extends ConsumerWidget {
  const DashboardPage({required this.role, super.key});
  final UserRole? role;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(accessStateProvider).valueOrNull?.user;
    final activeRole = role ?? user?.role ?? UserRole.worker;
    return AppNavigationScaffold(
      body: activeRole == UserRole.client
          ? ClientHomePage(userName: user?.fullName ?? 'Cliente')
          : _RoleDashboard(user: user, role: activeRole),
    );
  }
}

class _RoleDashboard extends ConsumerWidget {
  const _RoleDashboard({required this.user, required this.role});
  final UserProfile? user;
  final UserRole role;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(dashboardSummaryProvider);
    return summary.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => _DashboardError(role: role, error: error),
      data: (data) => _DashboardContent(summary: data, user: user),
    );
  }
}

class _DashboardContent extends ConsumerWidget {
  const _DashboardContent({required this.summary, required this.user});
  final DashboardSummary summary;
  final UserProfile? user;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final adminOrManager = summary.role == UserRole.admin || summary.role == UserRole.manager;
    final worker = summary.role == UserRole.worker;
    final metrics = <DashboardMetricCard>[
      DashboardMetricCard(
        title: worker ? 'Mis tareas pendientes' : 'Obras activas',
        value: worker ? '${summary.openTasks.length}' : '${summary.activeProjects.length}',
        icon: worker ? Icons.assignment_outlined : Icons.apartment_outlined,
        subtitle: worker ? 'Trabajo por realizar' : 'Acceso a tus obras',
        onTap: () => context.push(worker ? '/tasks' : '/projects'),
      ),
      DashboardMetricCard(
        title: 'Tareas vencidas', value: '${summary.overdueTasks.length}',
        icon: Icons.warning_amber_rounded,
        severity: summary.overdueTasks.isEmpty ? DashboardMetricSeverity.normal : DashboardMetricSeverity.warning,
        subtitle: 'Requieren atención',
        onTap: () => _openCalendar(context, ref, CalendarDeadlineFilter.overdue),
      ),
      DashboardMetricCard(
        title: 'Vencen hoy', value: '${summary.dueTodayTasks.length}', icon: Icons.today_outlined,
        subtitle: 'Consulta el calendario',
        onTap: () => _openCalendar(context, ref, CalendarDeadlineFilter.dueToday),
      ),
      if (adminOrManager)
        DashboardMetricCard(
          title: 'Progreso promedio', value: '${summary.averageInternalProgress}%',
          icon: Icons.insights_outlined, subtitle: 'Obras activas configuradas',
          onTap: () => context.push('/projects'),
        ),
      if (summary.role == UserRole.admin)
        DashboardMetricCard(
          title: 'Usuarios', value: 'Gestionar', icon: Icons.people_alt_outlined,
          subtitle: 'Roles y accesos', onTap: () => context.push('/admin/users'),
        ),
      if (!worker)
        DashboardMetricCard(
          title: 'Avances por revisar', value: '${summary.pendingReports.length}',
          icon: Icons.fact_check_outlined, subtitle: _approvalSubtitle(summary.role),
          onTap: summary.pendingReports.isEmpty ? null : () => _openReport(context),
        ),
      if (worker)
        DashboardMetricCard(
          title: 'Reportes en revisión', value: '${summary.reportsInReview}',
          icon: Icons.rate_review_outlined, subtitle: 'Tus avances enviados',
          onTap: () => context.push('/tasks'),
        ),
      DashboardMetricCard(
        title: worker || summary.role == UserRole.supervisor
            ? 'Operativas asignadas'
            : 'Operativas por revisar',
        value:
            '${worker || summary.role == UserRole.supervisor ? summary.activeOperationalTasks.length : summary.pendingOperationalReviews.length}',
        icon: Icons.assignment_turned_in_outlined,
        subtitle: worker || summary.role == UserRole.supervisor
            ? 'Encargos recibidos'
            : 'Asignadas por ti',
        onTap: () => context.push('/operational-tasks'),
      ),
      if (summary.role == UserRole.supervisor)
        DashboardMetricCard(
          title: 'Operativas por revisar',
          value: '${summary.pendingOperationalReviews.length}',
          icon: Icons.rule_folder_outlined,
          subtitle: 'Creadas por ti',
          onTap: () => context.push('/operational-tasks'),
        ),
      if (worker)
        DashboardMetricCard(
          title: 'Notificaciones', value: '${summary.unreadNotifications}', icon: Icons.notifications_none,
          subtitle: 'Sin leer', onTap: () => context.push('/notifications'),
        ),
    ];
    return ListView(padding: const EdgeInsets.fromLTRB(18, 22, 18, 24), children: [
      Text('Hola, ${_firstName(user?.fullName ?? 'Usuario')} · ${summary.role.label}',
          style: const TextStyle(fontSize: 12, color: AppColors.muted)),
      const SizedBox(height: 5),
      Text(worker ? 'Tu jornada' : 'Resumen de operación', style: Theme.of(context).textTheme.headlineMedium),
      const SizedBox(height: 20),
      LayoutBuilder(builder: (context, constraints) => GridView.count(
        crossAxisCount: constraints.maxWidth >= 620 ? 3 : 2, shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(), mainAxisSpacing: 10, crossAxisSpacing: 10,
        childAspectRatio: 1.15, children: metrics)),
      if (adminOrManager) _AttentionSection(summary: summary),
      _SectionTitle(worker || summary.role == UserRole.supervisor ? 'Próximas tareas' : 'Actividad reciente'),
      if (adminOrManager) _Timeline(summary: summary) else _UpcomingTasks(summary: summary),
      if (!worker && summary.role == UserRole.supervisor) ...[
        _SectionTitle('Pendientes operativos'), _OperationalSummary(summary: summary),
      ],
      if (!worker) ...[_SectionTitle('Obras'), _Projects(summary: summary)],
    ]);
  }

  void _openReport(BuildContext context) {
    final report = summary.pendingReports.first;
    context.push('/projects/${report.projectId}/tasks/${report.taskId}/progress-reports/${report.id}');
  }

  void _openCalendar(
      BuildContext context, WidgetRef ref, CalendarDeadlineFilter deadline) {
    ref.read(calendarViewModeProvider.notifier).state = CalendarViewMode.list;
    ref.read(calendarFiltersProvider.notifier).state =
        CalendarFilters(deadline: deadline);
    context.push('/calendar');
  }
}

class DashboardMetricCard extends StatelessWidget {
  const DashboardMetricCard({required this.title, required this.value, required this.icon, required this.subtitle, this.onTap, this.severity = DashboardMetricSeverity.normal, super.key});
  final String title, value, subtitle;
  final IconData icon;
  final VoidCallback? onTap;
  final DashboardMetricSeverity severity;
  @override
  Widget build(BuildContext context) {
    final color = severity == DashboardMetricSeverity.warning ? AppColors.danger : AppColors.accent;
    return InkWell(onTap: onTap, borderRadius: BorderRadius.circular(14), child: AppCard(child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 20, color: color), const Spacer(),
        Text(value, style: TextStyle(fontSize: 25, fontWeight: FontWeight.w800, color: color)),
        const SizedBox(height: 2), Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 11)),
        Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, color: AppColors.muted)),
      ],
    )));
  }
}

enum DashboardMetricSeverity { normal, warning }

class _AttentionSection extends StatelessWidget {
  const _AttentionSection({required this.summary});
  final DashboardSummary summary;
  @override
  Widget build(BuildContext context) {
    final alerts = dashboardAttention(summary);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const _SectionTitle('Requieren atención'),
      if (alerts.isEmpty) const AppCard(child: Text('No hay obras con alertas pendientes.'))
      else AppCard(child: Column(children: alerts.map((alert) => ListTile(
        contentPadding: EdgeInsets.zero, onTap: () => context.push('/projects/${alert.project.id}'),
        leading: const Icon(Icons.warning_amber_rounded, color: AppColors.accent), title: Text(alert.project.name),
        subtitle: Text(alert.message), trailing: const Icon(Icons.chevron_right, color: AppColors.accent),
      )).toList())),
    ]);
  }
}

class _Timeline extends StatelessWidget {
  const _Timeline({required this.summary});
  final DashboardSummary summary;
  @override
  Widget build(BuildContext context) => summary.timeline.isEmpty
      ? const AppCard(child: Text('Aún no hay actividad reciente.'))
      : AppCard(child: Column(children: summary.timeline.map((event) => ListTile(
        contentPadding: EdgeInsets.zero, onTap: () => context.push('/projects/${event.projectId}'),
        title: Text(event.title), subtitle: Text(event.description, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: const Icon(Icons.chevron_right, color: AppColors.accent),
      )).toList()));
}

class _UpcomingTasks extends StatelessWidget {
  const _UpcomingTasks({required this.summary});
  final DashboardSummary summary;
  @override
  Widget build(BuildContext context) => summary.upcomingTasks.isEmpty
      ? const AppCard(child: Text('No tienes tareas pendientes.'))
      : AppCard(child: Column(children: summary.upcomingTasks.map((task) => ListTile(
        contentPadding: EdgeInsets.zero, onTap: () => context.push('/projects/${task.projectId}/tasks/${task.id}'),
        title: Text(task.title), subtitle: Text('Vence ${_date(task.dueDate)}'),
        trailing: const Icon(Icons.chevron_right, color: AppColors.accent),
      )).toList()));
}

class _OperationalSummary extends StatelessWidget {
  const _OperationalSummary({required this.summary});
  final DashboardSummary summary;
  @override
  Widget build(BuildContext context) => summary.pendingOperationalReviews.isEmpty
      ? const AppCard(child: Text('No tienes tareas operativas por revisar.'))
      : AppCard(child: Column(children: summary.pendingOperationalReviews.take(5).map((task) => ListTile(
        contentPadding: EdgeInsets.zero, onTap: () => context.push('/operational-tasks/${task.id}'),
        title: Text(task.title), subtitle: const Text('Pendiente de revisión'),
        trailing: const Icon(Icons.chevron_right, color: AppColors.accent),
      )).toList()));
}

class _Projects extends StatelessWidget {
  const _Projects({required this.summary});
  final DashboardSummary summary;
  @override
  Widget build(BuildContext context) => summary.projects.isEmpty
      ? AppCard(child: Text(summary.role == UserRole.worker ? 'No tienes obras asignadas.' : 'Aún no hay obras registradas.'))
      : AppCard(child: Column(children: summary.projects.take(5).map((project) => ListTile(
        contentPadding: EdgeInsets.zero, onTap: () => context.push('/projects/${project.id}'), title: Text(project.name),
        subtitle: Text('${project.status.label} · entrega ${_date(project.estimatedEndDate)}'),
        trailing: const Icon(Icons.chevron_right, color: AppColors.accent),
      )).toList()));
}

class _DashboardError extends StatelessWidget {
  const _DashboardError({required this.role, required this.error});
  final UserRole role;
  final Object error;
  @override
  Widget build(BuildContext context) => AppErrorState(
        error: error,
        title: 'Algunas métricas no están disponibles.',
        onRetry: () => context.go('/dashboard/${role.value}'),
      );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(top: 24, bottom: 10), child: Text(text, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)));
}

String _firstName(String value) => value.trim().split(RegExp(r'\s+')).firstOrNull ?? 'Usuario';
String _approvalSubtitle(UserRole role) => switch (role) { UserRole.admin => 'Pendientes de tu aprobación', UserRole.manager => 'Pendientes como gestor', UserRole.supervisor => 'Pendientes como supervisor', _ => 'Pendientes' };
String _date(DateTime value) => '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}';
