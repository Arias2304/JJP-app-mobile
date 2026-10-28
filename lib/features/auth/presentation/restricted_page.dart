import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/primary_button.dart';
import 'auth_providers.dart';

class RestrictedPage extends ConsumerWidget {
  const RestrictedPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reason = ref.watch(accessStateProvider).valueOrNull?.reason ??
        'No tienes acceso a esta aplicación.';
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: AppCard(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.lock_outline_rounded,
                  size: 50, color: AppColors.danger),
              const SizedBox(height: 16),
              Text('Acceso restringido',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(reason,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.muted, height: 1.5)),
              const SizedBox(height: 24),
              PrimaryButton(
                  label: 'Cerrar sesión',
                  onPressed: () =>
                      ref.read(authControllerProvider.notifier).signOut()),
            ]),
          ),
        ),
      ),
    );
  }
}
