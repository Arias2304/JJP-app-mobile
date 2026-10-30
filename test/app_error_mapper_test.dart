import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jjp_ingenieria/core/errors/app_error_mapper.dart';

void main() {
  test('convierte permission-denied en un mensaje seguro', () {
    final error = FirebaseException(
      plugin: 'cloud_firestore',
      code: 'permission-denied',
    );

    expect(AppErrorMapper.message(error),
        'No tienes permisos para realizar esta acción.');
  });

  test('convierte un error de red en un mensaje seguro', () {
    final error = FirebaseException(
      plugin: 'firebase_auth',
      code: 'network-request-failed',
    );

    expect(AppErrorMapper.message(error),
        'No pudimos conectarnos. Revisa tu conexión e intenta de nuevo.');
  });

  test('convierte not-found sin exponer el código técnico', () {
    final error = FirebaseException(plugin: 'cloud_firestore', code: 'not-found');

    expect(AppErrorMapper.message(error),
        'La información ya no está disponible.');
  });
}
