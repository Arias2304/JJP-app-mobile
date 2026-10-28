import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/app_colors.dart';

abstract final class AppTheme {
  static final theme = ThemeData(
    useMaterial3: true,
    scaffoldBackgroundColor: AppColors.background,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      primary: AppColors.primary,
      secondary: AppColors.accent,
      surface: Colors.white,
    ),
    textTheme: GoogleFonts.interTextTheme(const TextTheme(
      headlineMedium: TextStyle(
          fontSize: 25, fontWeight: FontWeight.w800, color: AppColors.ink),
      titleLarge: TextStyle(
          fontSize: 19, fontWeight: FontWeight.w800, color: AppColors.ink),
      titleMedium: TextStyle(
          fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink),
      bodyMedium: TextStyle(fontSize: 13, color: AppColors.ink),
      bodySmall: TextStyle(fontSize: 12, color: AppColors.muted),
    )),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      labelStyle: const TextStyle(
          fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.muted),
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.border)),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.border)),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.primary, width: 1.5)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
    ),
  );
}
