import 'package:flutter_test/flutter_test.dart';
import 'package:jjp_ingenieria/features/auth/domain/access_state.dart';
import 'package:jjp_ingenieria/features/users/domain/user_profile.dart';

void main() {
  test('redirige admin al panel administrador',
      () => expect(dashboardPathFor(UserRole.admin), '/dashboard/admin'));
  test(
      'redirige supervisor al panel supervisor',
      () => expect(
          dashboardPathFor(UserRole.supervisor), '/dashboard/supervisor'));
  test('redirige worker al panel trabajador',
      () => expect(dashboardPathFor(UserRole.worker), '/dashboard/worker'));
  test('redirige client al panel cliente',
      () => expect(dashboardPathFor(UserRole.client), '/dashboard/client'));

  test('un usuario inactivo tiene acceso restringido', () {
    const profile = UserProfile(
        uid: '1',
        fullName: 'Ana',
        email: 'ana@test.com',
        role: UserRole.client,
        isActive: false);
    expect(accessForProfile(profile).status, AccessStatus.restricted);
  });

  test('un rol inválido tiene acceso restringido', () {
    const profile = UserProfile(
        uid: '1',
        fullName: 'Ana',
        email: 'ana@test.com',
        role: null,
        isActive: true);
    expect(accessForProfile(profile).status, AccessStatus.restricted);
  });

  test('un error temporal de perfil no se interpreta como acceso denegado', () {
    expect(const AccessState.unavailable().status, AccessStatus.unavailable);
  });
}
