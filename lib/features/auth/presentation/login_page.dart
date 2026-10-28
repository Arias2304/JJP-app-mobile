import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/validators.dart';
import '../../../shared/widgets/primary_button.dart';
import 'auth_providers.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});
  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final action = ref.watch(authControllerProvider);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 34, 24, 28),
            child: Form(
              key: _formKey,
              child: Column(children: [
                Container(
                    width: 68,
                    height: 68,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                        color: AppColors.primary,
                        borderRadius: BorderRadius.circular(22),
                        boxShadow: const [
                          BoxShadow(
                              color: Color(0x2E17313B),
                              blurRadius: 18,
                              offset: Offset(0, 8))
                        ]),
                    child: const Text('JJP',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 25,
                            fontWeight: FontWeight.w800))),
                const SizedBox(height: 18),
                Text('JJP Ingeniería',
                    style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 8),
                const Text('El trabajo de tu obra, bajo control.',
                    style: TextStyle(color: AppColors.muted)),
                const SizedBox(height: 46),
                TextFormField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    validator: Validators.email,
                    decoration: const InputDecoration(
                        labelText: 'Correo electrónico',
                        hintText: 'nombre@jjpingenieria.co')),
                const SizedBox(height: 12),
                TextFormField(
                    controller: _password,
                    obscureText: _obscure,
                    validator: Validators.password,
                    decoration: InputDecoration(
                        labelText: 'Contraseña',
                        hintText: 'Ingresa tu contraseña',
                        suffixIcon: IconButton(
                            icon: Icon(_obscure
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined),
                            onPressed: () =>
                                setState(() => _obscure = !_obscure)))),
                if (action.error != null)
                  Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(action.error!,
                          style: const TextStyle(color: AppColors.danger),
                          textAlign: TextAlign.center)),
                const SizedBox(height: 14),
                PrimaryButton(
                  label: 'Iniciar sesión',
                  loading: action.isLoading,
                  onPressed: () async {
                    if (!_formKey.currentState!.validate()) return;
                    await ref
                        .read(authControllerProvider.notifier)
                        .signIn(_email.text, _password.text);
                  },
                ),
                TextButton(
                    onPressed: () => context.push('/recover'),
                    child: const Text('¿Olvidaste tu contraseña?',
                        style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary))),
                const SizedBox(height: 32),
                const Text('¿Necesitas ayuda? Contacta a soporte',
                    style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
