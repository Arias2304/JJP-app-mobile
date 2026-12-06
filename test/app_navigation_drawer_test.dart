import 'package:flutter_test/flutter_test.dart';
import 'package:jjp_ingenieria/features/users/domain/user_profile.dart';
import 'package:jjp_ingenieria/shared/widgets/app_navigation_drawer.dart';

void main() {
  List<String> labelsFor(UserRole role) =>
      navigationItemsFor(role).map((item) => item.displayLabel(role)).toList();

  test('admin sees only implemented administrative destinations', () {
    expect(labelsFor(UserRole.admin), [
      'Inicio',
      'Obras',
      'Usuarios',
      'Tareas operativas',
      'Calendario',
      'Notificaciones',
    ]);
  });

  test('manager and supervisor cannot see user administration', () {
    expect(labelsFor(UserRole.manager), containsAll([
      'Inicio',
      'Mis obras',
      'Tareas',
      'Tareas operativas',
      'Calendario',
      'Notificaciones',
    ]));
    expect(labelsFor(UserRole.manager), isNot(contains('Usuarios')));
    expect(labelsFor(UserRole.supervisor), isNot(contains('Usuarios')));
  });

  test('worker and client expose only their allowed destinations', () {
    expect(labelsFor(UserRole.worker), [
      'Inicio',
      'Mis tareas',
      'Tareas operativas',
      'Calendario',
      'Notificaciones',
    ]);
    expect(labelsFor(UserRole.client), [
      'Inicio',
      'Mis obras',
      'Notificaciones',
    ]);
  });

  test('project descendants keep Obras selected', () {
    final projects =
        appNavigationItems.singleWhere((item) => item.id == 'projects');
    expect(projects.matchesLocation('/projects'), isTrue);
    expect(projects.matchesLocation('/projects/project-123/tasks/task-9'),
        isTrue);
    expect(projects.matchesLocation('/client/projects/project-123'), isFalse);
  });
}
