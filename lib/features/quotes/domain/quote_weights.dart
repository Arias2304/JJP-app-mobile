// ignore_for_file: curly_braces_in_flow_control_structures

/// Pesos internos sugeridos a partir de los valores de la cotización.
///
/// Reparte 100 % entre hermanos de forma proporcional a su valor, con dos
/// decimales y suma exacta de 100. Un valor 0 (por ejemplo un obsequio que
/// igual hay que instalar) recibe 1 %, porque las reglas exigen pesos
/// mayores que 0. El Gestor puede ajustarlos después.
abstract final class QuoteWeights {
  static const _scale = 100; // centésimas de punto porcentual
  static const _total = 100 * _scale;

  static List<num> distribute(List<num> values) {
    if (values.isEmpty) return const [];
    final positive = values.map((v) => v > 0 ? v : 0).toList();
    final sum = positive.fold<num>(0, (a, b) => a + b);
    final zeroCount = positive.where((v) => v == 0).length;

    final units = List<int>.filled(values.length, 0);
    if (sum == 0) {
      // Sin valores: reparto igual.
      for (var i = 0; i < units.length; i++) {
        units[i] = _total ~/ units.length;
      }
    } else {
      final zeroUnits = (zeroCount * _scale).clamp(0, _total ~/ 2);
      final perZero = zeroCount == 0 ? 0 : zeroUnits ~/ zeroCount;
      final available = _total - perZero * zeroCount;
      final remainders = <int, double>{};
      for (var i = 0; i < values.length; i++) {
        if (positive[i] == 0) {
          units[i] = perZero;
          continue;
        }
        final exact = available * positive[i] / sum;
        units[i] = exact.floor();
        remainders[i] = exact - units[i];
      }
      var leftover = _total - units.fold<int>(0, (a, b) => a + b);
      final order = remainders.keys.toList()
        ..sort((a, b) => remainders[b]!.compareTo(remainders[a]!));
      for (var k = 0; leftover > 0 && order.isNotEmpty; k++, leftover--) {
        units[order[k % order.length]]++;
      }
    }
    // Ninguno puede quedar en 0: se toma una centésima del mayor.
    for (var i = 0; i < units.length; i++) {
      if (units[i] > 0) continue;
      var largest = 0;
      for (var j = 1; j < units.length; j++) {
        if (units[j] > units[largest]) largest = j;
      }
      units[largest]--;
      units[i]++;
    }
    var leftover = _total - units.fold<int>(0, (a, b) => a + b);
    for (var i = 0; leftover > 0; i = (i + 1) % units.length, leftover--) {
      units[i]++;
    }
    return units.map((u) => u / _scale).toList();
  }

  /// Igual que [distribute], pero respeta los pesos manuales de [overrides]
  /// (null = automático). Lo que falta para 100 % se reparte entre los
  /// automáticos según su valor. Supone [validate] sin error.
  static List<num> resolve(List<num> values, List<num?> overrides) {
    if (overrides.every((weight) => weight == null)) return distribute(values);
    final fixedUnits = overrides.fold<int>(
        0, (total, weight) => total + ((weight ?? 0) * _scale).round());
    final autoIndexes = [
      for (var i = 0; i < values.length; i++)
        if (overrides[i] == null) i
    ];
    final result = [
      for (final weight in overrides)
        weight == null ? 0 : (weight * _scale).round() / _scale
    ];
    if (autoIndexes.isEmpty) return result;
    final available = _total - fixedUnits;
    final shares = distribute([for (final i in autoIndexes) values[i]]);
    final units = [
      for (final share in shares) (available * share / 100).floor()
    ];
    // Cada automático conserva al menos una centésima.
    for (var k = 0; k < units.length; k++) {
      if (units[k] < 1) units[k] = 1;
    }
    var leftover = available - units.fold<int>(0, (a, b) => a + b);
    for (var k = 0; leftover > 0; k = (k + 1) % units.length, leftover--) {
      units[k]++;
    }
    // Si los mínimos se pasaron, se descuenta del mayor.
    while (leftover < 0) {
      var largest = 0;
      for (var k = 1; k < units.length; k++) {
        if (units[k] > units[largest]) largest = k;
      }
      if (units[largest] <= 1) break;
      units[largest]--;
      leftover++;
    }
    for (var k = 0; k < autoIndexes.length; k++) {
      result[autoIndexes[k]] = units[k] / _scale;
    }
    return result;
  }

  /// Valida los pesos manuales de un grupo de hermanos.
  static String? validate(List<num?> overrides) {
    final manual = overrides.whereType<num>().toList();
    if (manual.isEmpty) return null;
    if (manual.any((weight) => weight <= 0 || weight > 100))
      return 'cada peso debe ser mayor que 0 y máximo 100 %.';
    final fixed = manual.fold<num>(0, (a, b) => a + b);
    final autoCount = overrides.length - manual.length;
    if (autoCount == 0) {
      return (fixed - 100).abs() > 0.01
          ? 'los pesos suman ${fixed.toStringAsFixed(2)} % y deben sumar 100 %.'
          : null;
    }
    return fixed > 100 - autoCount * 0.01
        ? 'los pesos manuales suman ${fixed.toStringAsFixed(2)} % y no dejan espacio para los demás.'
        : null;
  }
}
