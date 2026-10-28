import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/bottom_navigation.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../progress_reports/domain/task_progress_report.dart';
import '../../operational_tasks/presentation/operational_task_providers.dart';
import '../../operational_tasks/domain/operational_task.dart';
import '../../projects/domain/project.dart';
import '../../projects/domain/project_task.dart';
import '../../projects/presentation/project_providers.dart';
import '../../users/domain/user_profile.dart';
import 'client_home_page.dart';
import 'dashboard_providers.dart';

class DashboardPage extends ConsumerWidget {
  const DashboardPage({required this.role, super.key});
  final UserRole? role;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(accessStateProvider).valueOrNull?.user;
    final activeRole = role ?? user?.role ?? UserRole.worker;
    return Scaffold(
      body: SafeArea(
        child: activeRole == UserRole.client
            ? ClientHomePage(userName: user?.fullName ?? 'Cliente')
            : _OperationalDashboard(user: user, role: activeRole),
      ),
      bottomNavigationBar: const JjpBottomNavigation(),
    );
  }
}

class _OperationalDashboard extends ConsumerWidget {
  const _OperationalDashboard({required this.user, required this.role});
  final UserProfile? user;
  final UserRole role;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final projects = ref.watch(projectsProvider);
    final tasks = ref.watch(dashboardTasksProvider);
    final reports = ref.watch(dashboardRecentReportsProvider);
    final pending = ref.watch(dashboardPendingReportsProvider);
    final operational = ref.watch(myOperationalTasksProvider);
    final operationalReview = ref.watch(pendingOperationalReviewsProvider);
    final name = _firstName(user?.fullName ?? 'Usuario');
    return ListView(
        padding: const EdgeInsets.fromLTRB(18, 22, 18, 20),
        children: [
          Text('Buenos días, $name · ${role.label}',
              style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          const SizedBox(height: 5),
          Text(role == UserRole.worker ? 'Tu jornada' : 'Resumen de tus obras',
              style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 20),
          if (projects.isLoading || tasks.isLoading || reports.isLoading)
            const Padding(
                padding: EdgeInsets.all(20),
                child: Center(child: CircularProgressIndicator()))
          else if (projects.hasError || tasks.hasError || reports.hasError)
            AppCard(
                child: Text(
                    'No fue posible cargar el dashboard.\n${projects.error ?? tasks.error ?? reports.error}'))
          else ...[
            _OperationalSummary(
              tasks: operational.valueOrNull ?? const [],
              reviewCount: operationalReview.valueOrNull?.length ?? 0,
              canReview: role != UserRole.worker,
            ),
            _Metrics(
                role: role,
                projects: projects.valueOrNull ?? const [],
                tasks: tasks.valueOrNull ?? const [],
                pendingReports: pending.valueOrNull ?? const []),
            _SectionTitle(role == UserRole.worker
                ? 'Próximas tareas'
                : 'Actividad operativa'),
            _TaskList(
                tasks: tasks.valueOrNull ?? const [],
                projects: projects.valueOrNull ?? const [],
                empty: role == UserRole.worker
                    ? 'No tienes tareas pendientes.'
                    : 'No hay tareas para mostrar.'),
            _SectionTitle(role == UserRole.worker
                ? 'Tus últimos avances'
                : 'Últimos avances'),
            _ReportList(
                reports: reports.valueOrNull ?? const [],
                projects: projects.valueOrNull ?? const [],
                empty: role == UserRole.worker
                    ? 'Aún no has enviado avances.'
                    : 'Aún no hay avances registrados.'),
            if (role == UserRole.admin || role == UserRole.manager || role == UserRole.supervisor) ...[
              _SectionTitle('Avances por revisar'),
              _ReportList(
                  reports: pending.valueOrNull ?? const [],
                  projects: projects.valueOrNull ?? const [],
                  empty: 'No hay avances por revisar.'),
            ],
            _SectionTitle('Obras'),
            _ProjectList(projects: projects.valueOrNull ?? const []),
          ],
        ]);
  }
}

class _OperationalSummary extends StatelessWidget {
  const _OperationalSummary({required this.tasks, required this.reviewCount, required this.canReview});
  final List<OperationalTask> tasks;
  final int reviewCount;
  final bool canReview;
  @override
  Widget build(BuildContext context) {
    final active = tasks.where((item) => item.status != OperationalTaskStatus.approved && item.status != OperationalTaskStatus.cancelled).length;
    return InkWell(
      onTap: () => context.push('/operational-tasks'),
      borderRadius: BorderRadius.circular(14),
      child: AppCard(child: Row(children: [
        const Icon(Icons.assignment_outlined, color: AppColors.accent), const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Tareas operativas', style: TextStyle(fontWeight: FontWeight.w800)),
          Text(canReview && reviewCount > 0 ? '$active asignada(s) · $reviewCount por revisar' : '$active tarea(s) activas', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        ])), const Icon(Icons.chevron_right, color: AppColors.accent),
      ])),
    );
  }
}

class _Metrics extends StatelessWidget {
  const _Metrics(
      {required this.role,
      required this.projects,
      required this.tasks,
      required this.pendingReports});
  final UserRole role;
  final List<Project> projects;
  final List<ProjectTask> tasks;
  final List<TaskProgressReport> pendingReports;
  @override
  Widget build(BuildContext context) {
    final active =
        projects.where((p) => p.status != ProjectStatus.completed).length;
    final inProgress =
        tasks.where((t) => t.status == TaskStatus.inProgress).length;
    final pendingTasks =
        tasks.where((t) => t.status == TaskStatus.pending).length;
    final cards = <(String, String, String, Color, VoidCallback?)>[
      (
        'Obras activas',
        '$active',
        '${projects.length} asignada(s)',
        AppColors.green,
        () => context.push('/projects')
      ),
      (
        'Tareas pendientes',
        '$pendingTasks',
        '$inProgress en proceso',
        AppColors.primary,
        () => context.push('/tasks')
      ),
      if (role != UserRole.worker)
        (
          'Avances por revisar',
          '${pendingReports.length}',
          'Enviados por trabajadores',
          AppColors.accent,
          null
        ),
      if (role == UserRole.worker)
        (
          'Tareas en proceso',
          '$inProgress',
          'Actualizadas en tiempo real',
          AppColors.accent,
          () => context.push('/tasks')
        ),
    ];
    return GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 1.35,
        children: cards
            .map((item) => InkWell(
                onTap: item.$5,
                borderRadius: BorderRadius.circular(14),
                child: _MetricCard(
                    label: item.$1,
                    value: item.$2,
                    detail: item.$3,
                    color: item.$4)))
            .toList());
  }
}

class _ProjectList extends ConsumerWidget {
  const _ProjectList({required this.projects});
  final List<Project> projects;
  @override
  Widget build(BuildContext context, WidgetRef ref) => projects.isEmpty
      ? const AppCard(child: Text('No tienes obras asignadas.'))
      : AppCard(
          child: Column(
              children: projects
                  .take(5)
                  .map((project) {
                    final internal = ref.watch(
                        projectInternalProgressProvider(project.id)).valueOrNull;
                    final role = ref.watch(currentUserProvider)?.role;
                    final canSeeInternal = role == UserRole.admin || role == UserRole.manager;
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      onTap: () => context.push('/projects/${project.id}'),
                      title: Text(canSeeInternal && internal != null
                          ? '${project.name} · ${internal.toStringAsFixed(1)}% interno'
                          : project.name),
                      subtitle: Text(
                          '${project.status.label} · entrega ${_shortDate(project.estimatedEndDate)}'),
                      trailing: const Icon(Icons.chevron_right,
                          color: AppColors.accent));
                  })
                  .toList()));
}

class _TaskList extends StatelessWidget {
  const _TaskList(
      {required this.tasks, required this.projects, required this.empty});
  final List<ProjectTask> tasks;
  final List<Project> projects;
  final String empty;
  @override
  Widget build(BuildContext context) {
    final projectNames = {for (final p in projects) p.id: p.name};
    final items = tasks
        .where((task) =>
            task.status != TaskStatus.completed &&
            task.status != TaskStatus.cancelled)
        .take(5)
        .toList();
    if (items.isEmpty) return AppCard(child: Text(empty));
    return AppCard(
        child: Column(
            children: items
                .map((task) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    onTap: () => context
                        .push('/projects/${task.projectId}/tasks/${task.id}'),
                    title: Text(task.title),
                    subtitle: Text(
                        '${projectNames[task.projectId] ?? 'Obra'} · vence ${_shortDate(task.dueDate)}'),
                    trailing: Text(task.status.label,
                        style: const TextStyle(
                            fontSize: 10, color: AppColors.accent))))
                .toList()));
  }
}

class _ReportList extends StatelessWidget {
  const _ReportList(
      {required this.reports, required this.projects, required this.empty});
  final List<TaskProgressReport> reports;
  final List<Project> projects;
  final String empty;
  @override
  Widget build(BuildContext context) {
    if (reports.isEmpty) return AppCard(child: Text(empty));
    final names = {for (final p in projects) p.id: p.name};
    return AppCard(
        child: Column(
            children: reports
                .map((report) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    onTap: () => context.push(
                        '/projects/${report.projectId}/tasks/${report.taskId}/progress-reports/${report.id}'),
                    title: Text(_reportLabel(report.status)),
                    subtitle: Text(
                        '${names[report.projectId] ?? 'Obra'} · ${report.description}'),
                    trailing: _StatusDot(status: report.status)))
                .toList()));
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard(
      {required this.label,
      required this.value,
      required this.detail,
      required this.color});
  final String label, value, detail;
  final Color color;
  @override
  Widget build(BuildContext context) => AppCard(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label,
            style: const TextStyle(fontSize: 11, color: AppColors.muted)),
        const Spacer(),
        Text(value,
            style: TextStyle(
                fontSize: 26, fontWeight: FontWeight.w800, color: color)),
        Text(detail,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10, color: AppColors.muted))
      ]));
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 10),
      child: Text(text,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)));
}

class _StatusDot extends StatelessWidget {
  const _StatusDot({required this.status});
  final TaskProgressReportStatus status;
  @override
  Widget build(BuildContext context) => Icon(
      status == TaskProgressReportStatus.approved
          ? Icons.check_circle
          : status == TaskProgressReportStatus.rejected
              ? Icons.cancel
              : Icons.pending,
      color: status == TaskProgressReportStatus.approved
          ? AppColors.green
          : status == TaskProgressReportStatus.rejected
              ? AppColors.danger
              : AppColors.accent);
}

String _firstName(String name) =>
    name.trim().split(RegExp(r'\s+')).firstOrNull ?? 'Usuario';
String _shortDate(DateTime value) =>
    '${value.day}/${value.month}/${value.year}';
String _reportLabel(TaskProgressReportStatus status) => switch (status) {
      TaskProgressReportStatus.pendingSupervisor => 'Pendiente de Supervisor',
      TaskProgressReportStatus.pendingManager => 'Pendiente de Gestor',
      TaskProgressReportStatus.pendingAdmin => 'Pendiente de Administrador',
      TaskProgressReportStatus.approved => 'Avance aprobado',
      TaskProgressReportStatus.rejected => 'Avance rechazado'
    };
