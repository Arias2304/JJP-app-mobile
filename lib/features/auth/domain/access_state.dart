import '../../users/domain/user_profile.dart';

enum AccessStatus { loading, signedOut, valid, restricted, unavailable }

class AccessState {
  const AccessState._(this.status, {this.user, this.reason});
  const AccessState.loading() : this._(AccessStatus.loading);
  const AccessState.signedOut() : this._(AccessStatus.signedOut);
  const AccessState.valid(UserProfile user)
      : this._(AccessStatus.valid, user: user);
  const AccessState.restricted(String reason)
      : this._(AccessStatus.restricted, reason: reason);
  const AccessState.unavailable([String reason =
      'No fue posible verificar tu acceso. Revisa tu conexión e inténtalo nuevamente.'])
      : this._(AccessStatus.unavailable, reason: reason);

  final AccessStatus status;
  final UserProfile? user;
  final String? reason;
}

String dashboardPathFor(UserRole role) => '/dashboard/${role.value}';

AccessState accessForProfile(UserProfile? profile) {
  if (profile == null) {
    return const AccessState.restricted(
        'No encontramos un perfil asociado a esta cuenta.');
  }
  if (!profile.isActive) {
    return const AccessState.restricted(
        'Tu usuario no está activo. Contacta al administrador.');
  }
  if (profile.role == null) {
    return const AccessState.restricted(
        'Tu cuenta no tiene un rol válido asignado.');
  }
  return AccessState.valid(profile);
}
