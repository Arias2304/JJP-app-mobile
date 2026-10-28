import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import 'app_card.dart';

class ConfigurationRequiredPage extends StatelessWidget {
  const ConfigurationRequiredPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: AppCard(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.settings_suggest_outlined,
                    color: AppColors.primary, size: 48),
                const SizedBox(height: 16),
                Text('Firebase pendiente de configurar',
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                const Text(
                    'Ejecuta flutterfire configure y agrega los archivos generados. Consulta el README para los pasos completos.',
                    textAlign: TextAlign.center),
              ]),
            ),
          ),
        ),
      );
}
