import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/domain/access_state.dart';
import '../../features/auth/presentation/auth_gate_page.dart';
import '../../features/auth/presentation/auth_providers.dart';
import '../../features/auth/presentation/login_page.dart';
import '../../features/auth/presentation/recovery_page.dart';
import '../../features/auth/presentation/restricted_page.dart';
import '../../features/calendar/domain/calendar_item.dart';
import '../../features/calendar/presentation/calendar_page.dart';
import '../../features/client/presentation/client_project_pages.dart';
import '../../features/dashboard/presentation/dashboard_page.dart';
import '../../features/notifications/presentation/notifications_page.dart';
import '../../features/operational_tasks/presentation/operational_task_pages.dart';
import '../../features/profile/presentation/profile_page.dart';
import '../../features/progress_reports/presentation/progress_report_page.dart';
import '../../features/progress_reports/presentation/progress_report_review_page.dart';
import '../../features/projects/presentation/project_pages.dart';
import '../../features/projects/presentation/project_financials_page.dart';
import '../../features/quotes/presentation/project_quote_pages.dart';
import '../../features/projects/presentation/activity_templates_page.dart';
import '../../features/projects/presentation/project_team_page.dart';
import '../../features/projects/presentation/task_edit_page.dart';
import '../../features/users/domain/user_profile.dart';
import '../../features/users/presentation/user_management_pages.dart';
import '../../shared/widgets/access_guard.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = _RouterRefreshNotifier();
  ref.onDispose(refreshNotifier.dispose);
  ref.listen<AsyncValue<AccessState>>(
    accessStateProvider,
    (_, __) => refreshNotifier.refresh(),
  );
  ref.listen(authStateProvider, (_, __) => refreshNotifier.refresh());

  return GoRouter(
    initialLocation: '/',
    refreshListenable: refreshNotifier,
    redirect: (_, state) => _redirectForAccess(ref, state),
    routes: [
      GoRoute(path: '/', builder: (_, __) => const AuthGatePage()),
      GoRoute(path: '/login', builder: (_, __) => const LoginPage()),
      GoRoute(path: '/recover', builder: (_, __) => const RecoveryPage()),
      GoRoute(path: '/restricted', builder: (_, __) => const RestrictedPage()),
      GoRoute(
        path: '/dashboard/:role',
        builder: (_, state) => AccessGuard(
          requiredRole: UserRoleX.fromValue(state.pathParameters['role']),
          child: DashboardPage(
              role: UserRoleX.fromValue(state.pathParameters['role'])),
        ),
      ),
      GoRoute(
          path: '/profile',
          builder: (_, __) => const AccessGuard(child: ProfilePage())),
      GoRoute(
          path: '/notifications',
          builder: (_, __) => const AccessGuard(child: NotificationsPage())),
      GoRoute(
        path: '/projects',
        builder: (_, __) => const AccessGuard(child: ProjectsPage()),
      ),
      GoRoute(
        path: '/client',
        builder: (_, __) => const AccessGuard(
          requiredRole: UserRole.client,
          child: DashboardPage(role: UserRole.client),
        ),
      ),
      GoRoute(
        path: '/client/projects',
        builder: (_, __) => const AccessGuard(
          requiredRole: UserRole.client,
          child: DashboardPage(role: UserRole.client),
        ),
      ),
      GoRoute(
        path: '/client/projects/:projectId',
        builder: (_, state) => AccessGuard(
          requiredRole: UserRole.client,
          child: ClientProjectDetailPage(
              projectId: state.pathParameters['projectId']!),
        ),
      ),
      GoRoute(
        path: '/admin/activity-templates',
        builder: (_, __) => const AccessGuard(
            requiredRole: UserRole.admin, child: ActivityTemplatesPage()),
      ),
      GoRoute(
        path: '/admin/users',
        builder: (_, __) => const AccessGuard(
            requiredRole: UserRole.admin, child: UsersPage()),
      ),
      GoRoute(
        path: '/admin/users/new',
        builder: (_, __) => const AccessGuard(
            requiredRole: UserRole.admin, child: UserFormPage()),
      ),
      GoRoute(
        path: '/admin/users/:uid',
        builder: (_, state) => AccessGuard(
            requiredRole: UserRole.admin,
            child: UserDetailPage(uid: state.pathParameters['uid']!)),
      ),
      GoRoute(
        path: '/admin/users/:uid/edit',
        builder: (_, state) => AccessGuard(
            requiredRole: UserRole.admin,
            child: UserFormPage(uid: state.pathParameters['uid']!)),
      ),
      GoRoute(
        path: '/projects/new',
        builder: (_, __) => const AccessGuard(
            requiredRole: UserRole.admin, child: ProjectFormPage()),
      ),
      GoRoute(
        path: '/projects/:projectId',
        builder: (_, state) => AccessGuard(
            child: ProjectDetailPage(
                projectId: state.pathParameters['projectId']!)),
      ),
      GoRoute(
        path: '/projects/:projectId/edit',
        builder: (_, state) => AccessGuard(
            requiredRole: UserRole.admin,
            child:
                ProjectEditPage(projectId: state.pathParameters['projectId']!)),
      ),
      GoRoute(
        path: '/projects/:projectId/financials',
        builder: (_, state) => AccessGuard(
            allowedRoles: const [UserRole.admin, UserRole.manager],
            child: ProjectFinancialsPage(
                projectId: state.pathParameters['projectId']!)),
      ),
      GoRoute(
        path: '/projects/:projectId/quote-import',
        builder: (_, state) => AccessGuard(
            requiredRole: UserRole.admin,
            child: ProjectQuoteImportPage(
                projectId: state.pathParameters['projectId']!)),
      ),
      GoRoute(
        path: '/projects/:projectId/team',
        builder: (_, state) => AccessGuard(
            allowedRoles: const [UserRole.admin, UserRole.supervisor],
            child:
                ProjectTeamPage(projectId: state.pathParameters['projectId']!)),
      ),
      GoRoute(
        path: '/projects/:projectId/objectives/new',
        builder: (_, state) => AccessGuard(
            requiredRole: UserRole.admin,
            child: ObjectiveFormPage(
                projectId: state.pathParameters['projectId']!)),
      ),
      GoRoute(
        path: '/projects/:projectId/objectives/:objectiveId',
        builder: (_, state) => AccessGuard(
            child: ProjectObjectivePage(
                projectId: state.pathParameters['projectId']!,
                objectiveId: state.pathParameters['objectiveId']!)),
      ),
      GoRoute(
        path: '/projects/:projectId/objectives/:objectiveId/activities/new',
        builder: (_, state) => AccessGuard(
            allowedRoles: const [
              UserRole.admin,
              UserRole.manager,
              UserRole.supervisor,
            ],
            child: ActivityFormPage(
                projectId: state.pathParameters['projectId']!,
                objectiveId: state.pathParameters['objectiveId']!)),
      ),
      GoRoute(
        path:
            '/projects/:projectId/objectives/:objectiveId/activities/:activityId',
        builder: (_, state) => AccessGuard(
            child: ProjectActivityPage(
                projectId: state.pathParameters['projectId']!,
                objectiveId: state.pathParameters['objectiveId']!,
                activityId: state.pathParameters['activityId']!)),
      ),
      GoRoute(
        path:
            '/projects/:projectId/objectives/:objectiveId/activities/:activityId/tasks/new',
        builder: (_, state) => AccessGuard(
            allowedRoles: const [
              UserRole.admin,
              UserRole.manager,
              UserRole.supervisor,
            ],
            child: TaskFormPage(
                projectId: state.pathParameters['projectId']!,
                objectiveId: state.pathParameters['objectiveId']!,
                activityId: state.pathParameters['activityId']!)),
      ),
      GoRoute(
        path: '/projects/:projectId/tasks/:taskId',
        builder: (_, state) => AccessGuard(
            child: TaskDetailPage(
                projectId: state.pathParameters['projectId']!,
                taskId: state.pathParameters['taskId']!)),
      ),
      GoRoute(
        path: '/projects/:projectId/tasks/:taskId/edit',
        builder: (_, state) => AccessGuard(
            allowedRoles: const [
              UserRole.admin,
              UserRole.manager,
              UserRole.supervisor,
            ],
            child: TaskEditPage(
                projectId: state.pathParameters['projectId']!,
                taskId: state.pathParameters['taskId']!)),
      ),
      GoRoute(
        path: '/projects/:projectId/tasks/:taskId/progress-reports/new',
        builder: (_, state) => AccessGuard(
          requiredRole: UserRole.worker,
          child: RegisterProgressReportPage(
            projectId: state.pathParameters['projectId']!,
            taskId: state.pathParameters['taskId']!,
          ),
        ),
      ),
      GoRoute(
        path: '/projects/:projectId/tasks/:taskId/progress-reports/:reportId',
        builder: (_, state) => AccessGuard(
          child: ProgressReportReviewPage(
            projectId: state.pathParameters['projectId']!,
            taskId: state.pathParameters['taskId']!,
            reportId: state.pathParameters['reportId']!,
          ),
        ),
      ),
      GoRoute(
          path: '/tasks',
          builder: (_, __) => const AccessGuard(child: TasksPage())),
      GoRoute(
        path: '/calendar',
        builder: (_, state) => AccessGuard(
          allowedRoles: const [
            UserRole.admin,
            UserRole.manager,
            UserRole.supervisor,
            UserRole.worker,
          ],
          // ?deadline=overdue|dueToday abre la lista ya filtrada (desde las
          // tarjetas del inicio).
          child: CalendarPage(
              initialDeadline: CalendarDeadlineFilter.values
                  .where((value) =>
                      value.name == state.uri.queryParameters['deadline'])
                  .firstOrNull),
        ),
      ),
      GoRoute(
        path: '/operational-tasks',
        builder: (_, __) => const AccessGuard(
          allowedRoles: [
            UserRole.admin,
            UserRole.manager,
            UserRole.supervisor,
            UserRole.worker
          ],
          child: OperationalTasksPage(),
        ),
      ),
      GoRoute(
        path: '/operational-tasks/create',
        builder: (_, __) => const AccessGuard(
          allowedRoles: [UserRole.admin, UserRole.manager, UserRole.supervisor],
          child: OperationalTaskFormPage(),
        ),
      ),
      GoRoute(
        path: '/operational-tasks/:taskId',
        builder: (_, state) => AccessGuard(
          allowedRoles: const [
            UserRole.admin,
            UserRole.manager,
            UserRole.supervisor,
            UserRole.worker
          ],
          child: OperationalTaskDetailPage(
              taskId: state.pathParameters['taskId']!),
        ),
      ),
    ],
  );
});

String? _redirectForAccess(Ref ref, GoRouterState state) {
  final location = state.uri.path;
  final auth = ref.read(authStateProvider);
  final access = ref.read(accessStateProvider);

  // Firebase Auth is authoritative after sign-out. A Firestore listener for
  // the previous profile can fail while it is being cancelled, but that error
  // must not send an already signed-out user to the restricted screen.
  if (auth.hasValue && auth.valueOrNull == null) {
    return _isPublicLocation(location) ? null : '/login';
  }

  return access.when(
    loading: () => null,
    // A listener/network failure is not proof that the account is forbidden.
    // Preserve the current location while the listener reconnects instead of
    // sending a valid session to the lock screen.
    error: (_, __) => null,
    data: (value) {
      switch (value.status) {
        case AccessStatus.loading:
          return null;
        case AccessStatus.signedOut:
          return _isPublicLocation(location) ? null : '/login';
        case AccessStatus.restricted:
          return location == '/restricted' ? null : '/restricted';
        case AccessStatus.unavailable:
          return null;
        case AccessStatus.valid:
          final role = value.user!.role!;
          final dashboard = dashboardPathFor(role);
          if (location == '/' ||
              location == '/login' ||
              location == '/restricted' ||
              location.startsWith('/dashboard/')) {
            return location == dashboard ? null : dashboard;
          }
          if (role != UserRole.admin && location.startsWith('/admin')) {
            return dashboard;
          }
          if (role == UserRole.worker && location.startsWith('/projects/')) {
            // Workers may only reach a task detail/progress flow, which reads
            // their own worker_task_view.  Project, objective and activity
            // screens read administrative documents and are never valid
            // Worker destinations.
            final workerTaskRoute = RegExp(
                    r'^/projects/[^/]+/tasks/[^/]+(?:/progress-reports(?:/[^/]+)?)?$')
                .hasMatch(location);
            if (!workerTaskRoute) return '/tasks';
          }
          if (role == UserRole.worker && location == '/projects') {
            return '/tasks';
          }
          if (role == UserRole.client &&
              (location == '/projects' ||
                  location.startsWith('/projects/') ||
                  location == '/messages' ||
                  location == '/calendar' ||
                  location.startsWith('/admin') ||
                  location.startsWith('/manager') ||
                  location.startsWith('/operational-tasks') ||
                  location.contains('/tasks') ||
                  location.contains('/objectives') ||
                  location.contains('/activities') ||
                  location.contains('/activity-templates') ||
                  location.contains('/progress-reports') ||
                  location == '/tasks')) {
            return dashboard;
          }
          return null;
      }
    },
  );
}

bool _isPublicLocation(String location) =>
    location == '/login' || location == '/recover';

class _RouterRefreshNotifier extends ChangeNotifier {
  void refresh() => notifyListeners();
}
