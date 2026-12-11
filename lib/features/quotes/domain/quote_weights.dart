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
}
