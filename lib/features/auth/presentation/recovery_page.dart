import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/validators.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/primary_button.dart';
import 'auth_providers.dart';

class RecoveryPage extends ConsumerStatefulWidget {
  const RecoveryPage({super.key});
  @override
  ConsumerState<RecoveryPage> createState() => _RecoveryPageState();
}

class _RecoveryPageState extends ConsumerState<RecoveryPage> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(authControllerProvider);
    return Scaffold(
      appBar: AppBar(
          leading: IconButton(
              onPressed: () => context.pop(),
              icon: const Icon(Icons.arrow_back)),
          backgroundColor: Colors.transparent,
          elevation: 0),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 36, 18, 34),
          child: Form(
            key: _formKey,
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                  width: 62,
                  height: 62,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(18)),
                  child: const Text('JJP',
                      style: TextStyle(
                          color: Colors.white, fontWeight: FontWeight.w800))),
              const SizedBox(height: 20),
              Text('Recuperar contraseña',
                  style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height: 8),
              const Text(
                  'Ingresa el correo asociado a tu cuenta y te enviaremos un enlace para crear una nueva contraseña.',
                  style: TextStyle(
                      fontSize: 12, color: AppColors.muted, height: 1.5)),
              const SizedBox(height: 22),
              AppCard(
                child: state.completed
                    ? const _Confirmation()
                    : Column(children: [
                        TextFormField(
                            controller: _email,
                            validator: Validators.email,
                            keyboardType: TextInputType.emailAddress,
                            decoration: const InputDecoration(
                                labelText: 'CORREO ELECTRÓNICO',
                                hintText: 'nombre@jjpingenieria.co')),
                        if (state.error != null)
                          Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Text(state.error!,
                                  style: const TextStyle(
                                      color: AppColors.danger))),
                        const SizedBox(height: 18),
                        PrimaryButton(
                            label: 'Enviar enlace',
                            loading: state.isLoading,
                            onPressed: () {
                              if (_formKey.currentState!.validate()) {
                                ref
                                    .read(authControllerProvider.notifier)
                                    .resetPassword(_email.text);
                              }
                            }),
                        const SizedBox(height: 9),
                        SizedBox(
                            width: double.infinity,
                            height: 46,
                            child: OutlinedButton(
                                onPressed: () => context.go('/login'),
                                child:
                                    const Text('Volver al inicio de sesión'))),
                      ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Confirmation extends StatelessWidget {
  const _Confirmation();
  @override
  Widget build(BuildContext context) => const Column(children: [
        Icon(Icons.mark_email_read_outlined, color: AppColors.green, size: 44),
        SizedBox(height: 10),
        Text('Revisa tu correo',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        SizedBox(height: 6),
        Text(
            'Si existe una cuenta asociada, recibirás las instrucciones para recuperar la contraseña.',
            textAlign: TextAlign.center,
            style:
                TextStyle(fontSize: 12, color: AppColors.muted, height: 1.5)),
      ]);
}
