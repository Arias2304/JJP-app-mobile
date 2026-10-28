import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';

class AppLoader extends StatelessWidget {
  const AppLoader({super.key});

  @override
  Widget build(BuildContext context) => const Scaffold(
        body:
            Center(child: CircularProgressIndicator(color: AppColors.primary)),
      );
}
