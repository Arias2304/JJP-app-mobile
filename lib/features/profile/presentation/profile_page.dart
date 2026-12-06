import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../core/constants/app_colors.dart';
import '../../../features/auth/presentation/auth_providers.dart';
import '../../../features/users/domain/user_profile.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loader.dart';

class ProfilePage extends ConsumerWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(accessStateProvider).valueOrNull;
    final user = access?.user;
    if (user == null) return const AppLoader();
    final initials = user.fullName
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .take(2)
        .map((part) => part[0].toUpperCase())
        .join();
    return Scaffold(
      appBar: AppBar(
          title: const Text('Perfil'),
          backgroundColor: Colors.transparent,
          elevation: 0),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 30),
        child: Column(children: [
          AppCard(
            padding: const EdgeInsets.all(24),
            child: Column(children: [
              CircleAvatar(
                  radius: 42,
                  backgroundColor: AppColors.primary,
                  child: Text(initials,
                      style: const TextStyle(
                          fontSize: 25,
                          fontWeight: FontWeight.w800,
                          color: Colors.white))),
              const SizedBox(height: 14),
              Text(user.fullName.isEmpty ? 'Usuario JJP' : user.fullName,
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 4),
              Text(user.role!.label,
                  style: const TextStyle(color: AppColors.muted, fontSize: 12)),
              const SizedBox(height: 10),
              Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                  decoration: BoxDecoration(
                      color: const Color(0xFFE4F3E9),
                      borderRadius: BorderRadius.circular(20)),
                  child: const Text('✓ Cuenta verificada',
                      style: TextStyle(
                          color: AppColors.green,
                          fontSize: 10,
                          fontWeight: FontWeight.w800))),
            ]),
          ),
          const SizedBox(height: 14),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 15),
            child: Column(children: [
              _ProfileRow(label: 'Correo electrónico', value: user.email),
              _ProfileRow(label: 'Rol', value: user.role!.label),
            ]),
          ),
          const SizedBox(height: 14),
          const _InstalledVersion(),
          const Spacer(),
          SizedBox(
              width: double.infinity,
              height: 52,
              child: OutlinedButton(
                  onPressed: () =>
                      ref.read(authControllerProvider.notifier).signOut(),
                  style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      side: const BorderSide(color: Color(0xFFE5B7B5)),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14))),
                  child: const Text('Cerrar sesión',
                      style: TextStyle(fontWeight: FontWeight.w700)))),
        ]),
      ),
    );
  }
}

class _InstalledVersion extends StatelessWidget {
  const _InstalledVersion();

  @override
  Widget build(BuildContext context) => AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
        child: FutureBuilder<PackageInfo>(
          future: PackageInfo.fromPlatform(),
          builder: (context, snapshot) {
            final info = snapshot.data;
            final version = info == null
                ? 'Version instalada: cargando...'
                : 'Version instalada: ${info.version}+${info.buildNumber}';
            return Text(version,
                style: const TextStyle(
                    color: AppColors.muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w700));
          },
        ),
      );
}

class _ProfileRow extends StatelessWidget {
  const _ProfileRow({required this.label, required this.value});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Row(children: [
          Text(label,
              style: const TextStyle(color: AppColors.muted, fontSize: 13)),
          const Spacer(),
          Flexible(
              child: Text(value,
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w700)))
        ]),
      );
}
