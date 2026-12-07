# CLAUDE.md — JJP Ingeniería (mobile_app)

Flutter Android app for construction-project management, backed by Firebase
(Auth, Firestore, Storage, Cloud Functions v2, FCM). UI text, docs and commit
messages are in **Spanish**; keep that convention.

## Commands

```bash
flutter pub get
flutter analyze            # must be clean; CI runs it
flutter test               # all tests in test/ are pure unit/widget tests, no emulator
flutter test test/projects_domain_test.dart   # single file
flutter run

# Cloud Functions (TypeScript, Node 22)
npm --prefix functions ci
npm --prefix functions run build   # "test" and "lint" are just tsc

# Firestore Security Rules tests (emulator on port 8085, needs Java + firebase-tools)
npm --prefix rules-tests install
npm --prefix rules-tests test      # tests in rules-tests/tests/firestore_rules.test.js

# Deploy — never run without the user asking explicitly (touches project jjp-julian-260913)
firebase deploy --only firestore:rules,firestore:indexes,storage,functions
```

## Architecture

- `lib/main.dart` → `FirebaseBootstrap.initialize()`; if it fails, `JjpApp`
  shows `ConfigurationRequiredPage` instead of the router.
- `lib/core/`: `router/app_router.dart` (all `go_router` routes + role
  redirects), `errors/` (`AppErrorMapper`), `services/` (FCM, notification
  deep-link routing), `theme/`, `constants/app_colors.dart`, `utils/validators.dart`.
- `lib/features/<feature>/{data,domain,presentation}`:
  - `data/` — repositories that wrap Firestore/Storage/Functions. Firebase is
    only touched here.
  - `domain/` — immutable models with `fromFirestore`/`toMap`, enums, and pure
    policy/calculation logic (e.g. `project_policy.dart`, `deadline_service.dart`,
    `internal_progress.dart`). This is what tests target.
  - `presentation/` — pages + Riverpod providers (`*_providers.dart`), mostly
    `StreamProvider.autoDispose(.family)` over repository streams.
- `lib/shared/widgets/`: reusable UI (`AccessGuard`, `AppNavigationDrawer`,
  `AppErrorState`, `AppEmptyState`, `PrimaryButton`, `AppCard`, `AppLoader`).
- `functions/src/index.ts`: single file with all Functions (region
  `southamerica-east1`): push on notification create, `checkTaskDeadlines`
  (hourly, `America/Bogota`), projections `worker_task_views` /
  `project_assignable_users`, user admin callables (`createManagedUser`, etc.)
  and `publishClientMedia`.
- `firestore.rules`, `storage.rules`, `firestore.indexes.json`: the real
  authorization layer.

## Domain essentials

- Roles (`UserRole` in `features/users/domain/user_profile.dart`): `admin`,
  `manager` (Gestor), `supervisor`, `worker`, `client`. A user without a
  `users/{uid}` doc, inactive, or with an unknown role goes to `/restricted`.
- Hierarchy: Obra → `project_objectives` → `project_activities` → `tasks`.
  New tasks always carry `projectId`, `objectiveId`, `activityId` (immutable).
- Progress reports (`task_progress_reports`): `pending_supervisor` →
  `pending_manager` → `pending_admin` → `approved`. Only final approval applies
  weighted progress, in a transaction, guarded by `progressApplied`.
- Internal vs client data are **separate collections**: internal progress in
  `project_internal_metrics`, money in `project_financials` (Admin/Gestor only);
  client sees only `client_projects`, `client_project_status`,
  `client_project_milestones`, `client_project_media` — written explicitly by Admin.
- Workers read `worker_task_views` (Function-maintained), not `tasks`.
- `users` (full profiles) is readable only by its owner and Admin. Gestor and
  Supervisor resolve people through `user_directory` (Function-maintained:
  uid, fullName, role, isActive) — `activeUsersProvider` picks the source by
  actor role; repositories validating people must do the same.
- Only Admin creates/deletes `project_objectives`; Gestor/Supervisor edit them
  and create/edit activities and tasks in their projects.
- Current phase is **stabilization for the Play Store pilot**: fix bugs, no
  new features. Messages module stays hidden (code kept, no route).
- `operational_tasks` are independent of the project hierarchy; reviewed only
  by `assignedBy`.
- Calendar merges `tasks` + `operational_tasks` in memory (`CalendarItem`); there
  is no `calendar_items` collection. Overdue state is derived by
  `DeadlineService`, never persisted.
- Legacy, keep readable, never migrate/delete automatically: `task_objectives`,
  `projects.budgetAmount`, tasks without `activityId`.

## Rules when changing code

- **Security lives in Firestore/Storage rules**, not in the UI. Any new
  collection, field, or query needs matching changes in `firestore.rules`
  (and `storage.rules` / `firestore.indexes.json` when relevant). Route guards
  and the Drawer only improve navigation.
- Before touching a Firestore read/write path, check the rule for the acting
  role — most past bugs were app code doing a read the rules deny for
  Gestor/Supervisor. Add a case to `rules-tests/` for any permission change.
- Streams use `.valueOrNull ?? []` in many pages, which hides
  `permission-denied` as an empty list; don't trust an empty list as proof a
  query is allowed.
- Never expose internal data to `client`: no reads of `projects`, `tasks`,
  reports, metrics, financials or internal evidence from client screens.
- Errors shown to users go through `AppErrorMapper`; never interpolate an
  exception (`'$error'`) into UI text. Pass the stack when you have it
  (`AppErrorMapper.map(error, stack)`): unexpected errors are forwarded to
  `ErrorReporter` → Firebase Crashlytics (release builds only, tagged with UID
  and role, never e-mail). Expected errors (network, wrong password,
  validation `ArgumentError`, `AppException`) are filtered out in
  `ErrorReporter.isExpected`. Use `AppErrorState` (with retry that
  invalidates the provider) and `AppEmptyState`.
- Async actions disable their control while running (`PrimaryButton.loading`).
- Role-based menu entries are defined only in `AppNavigationItem`
  (`shared/widgets/app_navigation_drawer.dart`) and must point to routes that
  exist in `app_router.dart`.
- Privileged user operations (create user, change role/active, password reset)
  go through callable Functions, never the client Auth session.
- Use server timestamps (`FieldValue.serverTimestamp()`) for audit fields;
  audit collections (`task_activity_events`, `project_timeline_events`,
  `admin_audit_events`, operational task `history`) are append-only.
- Add/adjust tests in `test/` for domain logic changes (policies, progress
  math, status transitions, mappers).
- Each HU is documented as a section in `README.md` (Spanish, with manual
  validation steps and the deploy command). Update it when adding a feature.

## Android identity

`applicationId`/`namespace` is the definitive `co.jjpingenieria.app` (cannot
change after Play Store publication). Firebase config is generated by
FlutterFire (`firebase.json` → `flutter` block); regenerate with
`flutterfire configure`, never hand-edit `google-services.json` or
`lib/firebase_options.dart`. The legacy Firebase app `com.example.jjp_ingenieria`
is intentionally still registered.

## Do not commit

`android/qa-signing.properties`, `android/app/qa-release.keystore`, service
account JSONs, or any secret. `google-services.json` and
`lib/firebase_options.dart` are client config and are tracked on purpose.
QA APK signing/distribution: see `docs/android-qa.md`.
