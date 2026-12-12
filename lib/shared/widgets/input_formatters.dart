import 'package:flutter/services.dart';

/// Formateadores que impiden escribir caracteres inválidos (en lugar de
/// rechazar el valor al guardar).
abstract final class AppInputFormatters {
  /// Enteros: solo dígitos.
  static final digits = FilteringTextInputFormatter.digitsOnly;

  /// Decimales: dígitos y un solo separador (coma o punto), con hasta
  /// [decimals] cifras decimales.
  static TextInputFormatter decimal({int decimals = 2}) =>
      TextInputFormatter.withFunction((oldValue, newValue) {
        final pattern = RegExp('^\\d*([.,]\\d{0,$decimals})?\$');
        return pattern.hasMatch(newValue.text) ? newValue : oldValue;
      });

  /// Pesos colombianos sin decimales, con puntos de miles: 1.250.000.
  static final currency = CurrencyInputFormatter();

  /// Nombres de personas o lugares: letras (con tildes), espacios, punto,
  /// guion y apóstrofo. No admite números.
  static final personName =
      FilteringTextInputFormatter.allow(RegExp(r"[A-Za-zÁÉÍÓÚÜÑáéíóúüñ .'\-]"));

  /// Textos descriptivos (nombres de capítulos, ítems, unidades): letras,
  /// números, espacios y puntuación común; sin emojis ni símbolos raros.
  static final text = FilteringTextInputFormatter.allow(
      RegExp(r"[A-Za-z0-9ÁÉÍÓÚÜÑáéíóúüñ°ºª²³ .,;:()/%+\-_'\x22#&\n]"));
}

/// Lee un número escrito con coma o punto decimal ("12,5" → 12.5).
num? parseDecimal(String value) => value.trim().isEmpty
    ? null
    : num.tryParse(value.trim().replaceAll(',', '.'));

/// Lee un valor en pesos escrito con puntos de miles ("1.250.000").
num? parseCurrency(String value) {
  final digits = value.replaceAll(RegExp(r'[^0-9]'), '');
  return digits.isEmpty ? null : num.tryParse(digits);
}

/// Muestra un valor en pesos con puntos de miles, sin símbolo.
String formatThousands(num value) {
  final digits = value.round().abs().toString();
  final buffer = StringBuffer(value < 0 ? '-' : '');
  for (var index = 0; index < digits.length; index++) {
    if (index > 0 && (digits.length - index) % 3 == 0) buffer.write('.');
    buffer.write(digits[index]);
  }
  return buffer.toString();
}

class CurrencyInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return const TextEditingValue();
    final text = formatThousands(num.parse(digits));
    return TextEditingValue(
        text: text, selection: TextSelection.collapsed(offset: text.length));
  }
}
