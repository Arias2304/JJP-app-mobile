import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jjp_ingenieria/core/errors/app_error_mapper.dart';
import 'package:jjp_ingenieria/core/errors/app_exception.dart';
import 'package:jjp_ingenieria/core/errors/error_reporter.dart';

void main() {
  final reported = <({Object error, String code})>[];

  setUp(() {
    reported.clear();
    ErrorReporter.install((error, stack, {required code, reason}) =>
        reported.add((error: error, code: code)));
  });
  tearDown(() => ErrorReporter.install(null));

  test('reporta permission-denied con su código', () {
    final error =
        FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied');
    AppErrorMapper.map(error);
    expect(reported.single.code, 'permission-denied');
  });

  test('reporta un índice faltante (failed-precondition)', () {
    AppErrorMapper.map(
        FirebaseException(plugin: 'cloud_firestore', code: 'failed-precondition'));
    expect(reported, hasLength(1));
  });

  test('no reporta errores propios del uso normal', () {
    for (final error in [
      FirebaseException(plugin: 'firebase_auth', code: 'network-request-failed'),
      FirebaseException(plugin: 'firebase_auth', code: 'invalid-credential'),
      FirebaseException(plugin: 'cloud_firestore', code: 'not-found'),
      ArgumentError('Completa los datos obligatorios.'),
      const AppException('Mensaje ya preparado'),
    ]) {
      AppErrorMapper.map(error);
    }
    expect(reported, isEmpty);
  });

  test('el mismo error solo se reporta una vez aunque se redibuje la pantalla', () {
    final error = StateError('fallo inesperado');
    AppErrorMapper.map(error);
    AppErrorMapper.message(error);
    AppErrorMapper.map(error);
    expect(reported, hasLength(1));
  });

  test('los rechazos de negocio muestran su mensaje y no se reportan', () {
    expect(
        AppErrorMapper.message(StateError('Ya existe una obra con este número.')),
        'Ya existe una obra con este número.');
    expect(
        AppErrorMapper.message(
            ArgumentError('La fecha estimada no puede ser anterior al inicio.')),
        'La fecha estimada no puede ser anterior al inicio.');
    expect(reported, isEmpty);
    // Un error interno de Dart sigue siendo genérico y se reporta.
    expect(AppErrorMapper.message(StateError('No element')),
        'No fue posible completar la operación. Intenta nuevamente.');
    expect(reported, hasLength(1));
  });

  test('sin sink instalado no hace nada', () {
    ErrorReporter.install(null);
    AppErrorMapper.map(StateError('x'));
    expect(reported, isEmpty);
  });

  test('un fallo del sink no rompe el manejo del error', () {
    ErrorReporter.install((error, stack, {required code, reason}) =>
        throw Exception('crashlytics caído'));
    expect(AppErrorMapper.message(StateError('x')),
        'No fue posible completar la operación. Intenta nuevamente.');
  });
}
