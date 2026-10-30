import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jjp_ingenieria/shared/widgets/app_empty_state.dart';
import 'package:jjp_ingenieria/shared/widgets/app_error_state.dart';
import 'package:jjp_ingenieria/shared/widgets/primary_button.dart';

void main() {
  Widget host(Widget child) => MaterialApp(home: Scaffold(body: child));

  testWidgets('PrimaryButton muestra carga y bloquea el segundo toque',
      (tester) async {
    var calls = 0;
    await tester.pumpWidget(host(PrimaryButton(
      label: 'Guardar',
      loading: true,
      onPressed: () => calls++,
    )));

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.byType(ElevatedButton));
    expect(calls, 0);
  });

  testWidgets('PrimaryButton deshabilitado no ejecuta la acción', (tester) async {
    var calls = 0;
    await tester.pumpWidget(host(PrimaryButton(
      label: 'Guardar',
      onPressed: null,
    )));

    await tester.tap(find.byType(ElevatedButton));
    expect(calls, 0);
  });

  testWidgets('AppErrorState muestra mensaje seguro y permite reintentar',
      (tester) async {
    var retries = 0;
    await tester.pumpWidget(host(AppErrorState(
      error: FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
      onRetry: () => retries++,
    )));

    expect(find.text('No tienes permisos para realizar esta acción.'), findsOneWidget);
    await tester.tap(find.text('Reintentar'));
    expect(retries, 1);
  });

  testWidgets('AppEmptyState muestra su mensaje y CTA', (tester) async {
    await tester.pumpWidget(host(const AppEmptyState(
      message: 'Aún no hay obras registradas.',
      actionLabel: 'Crear obra',
      onAction: _noop,
    )));

    expect(find.text('Aún no hay obras registradas.'), findsOneWidget);
    expect(find.text('Crear obra'), findsOneWidget);
  });
}

void _noop() {}
