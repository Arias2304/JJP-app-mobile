import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/services/firebase_bootstrap.dart';
import 'app_card.dart';

/// Se muestra cuando Firebase no pudo iniciar al abrir la app.
class ConfigurationRequiredPage extends StatefulWidget {
  const ConfigurationRequiredPage({this.onRetry, super.key});
  final Future<void> Function()? onRetry;

  @override
  State<ConfigurationRequiredPage> createState() =>
      _ConfigurationRequiredPageState();
}

class _ConfigurationRequiredPageState extends State<ConfigurationRequiredPage> {
  bool _retrying = false;

  Future<void> _retry() async {
    setState(() => _retrying = true);
    await widget.onRetry!();
    // Si el reintento funcionó, la app ya se montó de nuevo y esta pantalla
    // desapareció; si no, se vuelve a mostrar con el código actualizado.
    if (mounted) setState(() => _retrying = false);
  }

  @override
  Widget build(BuildContext context) {
    final code = FirebaseBootstrap.lastErrorCode;
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: AppCard(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.cloud_off_outlined,
                  color: AppColors.primary, size: 48),
              const SizedBox(height: 16),
              Text('No fue posible iniciar la app',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              const Text(
                  'Cierra la app por completo y vuelve a abrirla. Si sigue igual, envía una captura de esta pantalla a soporte.',
                  textAlign: TextAlign.center),
              if (code != null) ...[
                const SizedBox(height: 12),
                SelectableText('Código: $code',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: AppColors.muted, fontSize: 12)),
              ],
              if (widget.onRetry != null) ...[
                const SizedBox(height: 16),
                FilledButton(
                    onPressed: _retrying ? null : _retry,
                    child: Text(_retrying ? 'Reintentando...' : 'Reintentar')),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}
