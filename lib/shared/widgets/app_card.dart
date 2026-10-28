import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';

class AppCard extends StatelessWidget {
  const AppCard(
      {required this.child,
      this.padding = const EdgeInsets.all(15),
      this.color,
      super.key});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;

  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        decoration: BoxDecoration(
          color: color ?? Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border),
          boxShadow: const [
            BoxShadow(
                color: Color(0x1417313B), blurRadius: 8, offset: Offset(0, 2))
          ],
        ),
        child: child,
      );
}
