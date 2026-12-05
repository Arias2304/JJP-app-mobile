import 'package:flutter_test/flutter_test.dart';
import 'package:jjp_ingenieria/features/users/data/user_management_repository.dart';
import 'package:jjp_ingenieria/features/users/domain/user_profile.dart';

void main() {
  test('the managed-user form only exposes the five established roles', () {
    expect(UserRole.values.map((role) => role.value),
        ['admin', 'manager', 'supervisor', 'worker', 'client']);
  });

  test('managed-user draft trims values and never contains a password', () {
    const draft = ManagedUserDraft(
      fullName: '  Ana Pérez  ', email: ' ANA@JJP.CO ', role: UserRole.worker,
      phoneNumber: ' 300 123 4567 ',
    );

    expect(draft.toJson(), {
      'fullName': 'Ana Pérez', 'email': 'ANA@JJP.CO', 'role': 'worker',
      'phoneNumber': '300 123 4567',
    });
    expect(draft.toJson().containsKey('password'), isFalse);
  });
}
