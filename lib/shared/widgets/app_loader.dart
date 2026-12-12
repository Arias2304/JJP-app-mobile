import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';

/// Indicador de carga. Como página completa es un Scaffold; dentro de una
/// lista (alto sin límite) un Scaffold falla con "infinite size during
/// layout" y rompe el resto de la lista, así que ahí se muestra compacto.
class AppLoader extends StatelessWidget {
  const AppLoader({super.key});

  static const _indicator =
      Center(child: CircularProgressIndicator(color: AppColors.primary));

  @override
  Widget build(BuildContext context) => LayoutBuilder(
      builder: (context, constraints) => constraints.hasBoundedHeight
          ? const Scaffold(body: _indicator)
          : const Padding(
              padding: EdgeInsets.symmetric(vertical: 24), child: _indicator));
}
