import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jjp_ingenieria/features/auth/data/auth_repository.dart';
import 'package:jjp_ingenieria/features/auth/domain/access_state.dart';
import 'package:jjp_ingenieria/features/auth/presentation/auth_providers.dart';
import 'package:jjp_ingenieria/features/users/data/user_repository.dart';
import 'package:jjp_ingenieria/features/users/domain/user_profile.dart';
import 'package:jjp_ingenieria/core/services/firebase_bootstrap.dart';
import 'package:jjp_ingenieria/shared/widgets/configuration_required_page.dart';
import 'package:jjp_ingenieria/shared/widgets/text_input_dialog.dart';

class _FakeUser implements User {
  _FakeUser(this.uid);
  @override
  final String uid;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAuth implements AuthRepository {
  final controller = StreamController<User?>.broadcast();
  @override
  Stream<User?> authStateChanges() => controller.stream;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Como un snapshot de Firestore: el stream del perfil nunca termina.
class _FakeUsers implements UserRepository {
  @override
  Stream<UserProfile?> watchByUid(String uid) {
    final controller = StreamController<UserProfile?>();
    controller.add(UserProfile(
        uid: uid,
        fullName: uid,
        email: '$uid@test.com',
        role: UserRole.admin,
        isActive: true));
    return controller.stream;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('cerrar sesión e iniciar con otro usuario cambia el perfil sin reiniciar',
      () async {
    final auth = _FakeAuth();
    final container = ProviderContainer(overrides: [
      authRepositoryProvider.overrideWithValue(auth),
      userRepositoryProvider.overrideWithValue(_FakeUsers()),
    ]);
    addTearDown(container.dispose);
    final seen = <String?>[];
    container.listen<AsyncValue<AccessState>>(accessStateProvider, (_, next) {
      final value = next.valueOrNull;
      if (value != null && !next.isLoading) {
        seen.add(value.status == AccessStatus.valid
            ? value.user!.uid
            : value.status.name);
      }
    }, fireImmediately: true);

    Future<void> emit(User? user) async {
      auth.controller.add(user);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
    }

    await emit(_FakeUser('primero'));
    await emit(null);
    await emit(_FakeUser('segundo'));
    expect(seen, containsAllInOrder(['primero', 'signedOut', 'segundo']));
    expect(container.read(accessStateProvider).valueOrNull?.user?.uid,
        'segundo');
  });

  testWidgets('guardar en el diálogo de texto no rompe la app al cerrarse',
      (tester) async {
    String? result;
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => TextButton(
                onPressed: () async => result = await showTextInputDialog(
                    context,
                    title: 'Nombre del objetivo',
                    initialValue: 'OBRA CIVIL'),
                child: const Text('abrir')))));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '  Obra civil general  ');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(result, 'Obra civil general');
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('si Firebase no inicia se ve el código y se puede reintentar',
      (tester) async {
    FirebaseBootstrap.lastErrorCode = 'platform/channel-error';
    addTearDown(() => FirebaseBootstrap.lastErrorCode = null);
    var retries = 0;
    await tester.pumpWidget(MaterialApp(
        home: ConfigurationRequiredPage(onRetry: () async => retries++)));
    expect(find.text('Código: platform/channel-error'), findsOneWidget);
    await tester.tap(find.text('Reintentar'));
    await tester.pump();
    expect(retries, 1);
  });
}
