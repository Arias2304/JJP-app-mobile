import 'package:flutter_test/flutter_test.dart';
import 'package:jjp_ingenieria/core/utils/validators.dart';

void main() {
  group('Validators.email', () {
    test('requiere un correo',
        () => expect(Validators.email(''), 'El correo es obligatorio'));
    test('rechaza formato inválido',
        () => expect(Validators.email('usuario'), 'Ingresa un correo válido'));
    test('acepta un correo válido',
        () => expect(Validators.email('admin@test.com'), isNull));
  });

  test('Validators.password requiere contraseña',
      () => expect(Validators.password(''), 'La contraseña es obligatoria'));
}
