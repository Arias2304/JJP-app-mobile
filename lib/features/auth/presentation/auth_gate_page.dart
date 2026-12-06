import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/widgets/app_loader.dart';
import '../../../shared/widgets/app_error_state.dart';
import '../domain/access_state.dart';
import 'auth_providers.dart';

class AuthGatePage extends ConsumerWidget {
  const AuthGatePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(accessStateProvider);
    if (access.valueOrNull?.status == AccessStatus.unavailable) {
      return Scaffold(
        body: AppErrorState(
          error: access.valueOrNull!.reason!,
          title: 'No fue posible verificar tu acceso.',
          onRetry: () => ref.invalidate(accessStateProvider),
        ),
      );
    }
    if (access.hasError) {
      return Scaffold(
        body: AppErrorState(
          error: access.error!,
          title: 'No fue posible verificar tu acceso.',
          onRetry: () => ref.invalidate(accessStateProvider),
        ),
      );
    }
    return const AppLoader();
  }
}
