import 'project_quote.dart';

/// Interpreta una hoja del "COTIZADOR JJP" (ESSENTIAL, PREMIUM...).
///
/// Busca la fila de títulos por su texto (ITEM / DESCRIPCION / CANT), no por
/// número de fila, así que agregar o quitar filas no rompe la lectura. La
/// numeración de ITEM del Excel no se usa (tiene repetidos): manda el orden
/// de las filas. El valor de cada ítem se recalcula como cantidad × valor
/// unitario, igual que la fórmula del Excel.
abstract final class QuoteParser {
  /// Devuelve `null` si la hoja no tiene la tabla de la cotización.
  static ProjectQuote? parse(String sheetName, List<List<Object?>> rows) {
    final header = _findHeader(rows);
    if (header == null) return null;
    final columns = header.columns;

    final chapters = <QuoteChapter>[];
    String? chapterTitle;
    var items = <QuoteItem>[];
    void closeChapter() {
      if (chapterTitle != null && items.isNotEmpty) {
        chapters.add(QuoteChapter(title: chapterTitle, items: items));
      }
      items = <QuoteItem>[];
    }

    var footerStart = rows.length;
    for (var index = header.row + 1; index < rows.length; index++) {
      final row = rows[index];
      if (row.any((cell) => _key(cell) == 'SUB TOTAL' || _key(cell) == 'SUBTOTAL')) {
        footerStart = index;
        break;
      }
      final description = _text(_at(row, columns.description));
      final itemCell = _at(row, columns.item);
      if (description.isEmpty) {
        final title = _text(itemCell);
        if (title.isNotEmpty && _number(itemCell) == null) {
          closeChapter();
          chapterTitle = _chapterTitle(title);
        }
        continue;
      }
      chapterTitle ??= 'General';
      final quantity = _number(_at(row, columns.quantity)) ?? 0;
      final observation = _text(_at(row, columns.observations));
      items.add(QuoteItem(
        description: description,
        quantity: quantity,
        unit: _text(_at(row, columns.unit)),
        unitPrice: _number(_at(row, columns.unitPrice)) ?? 0,
        observation: observation,
        included: quantity > 0 || observation.isNotEmpty,
      ));
    }
    closeChapter();
    if (chapters.isEmpty) return null;

    num? subtotal, total;
    final charges = <QuoteCharge>[];
    final notes = <String>[];
    for (var index = footerStart; index < rows.length; index++) {
      final row = rows[index];
      for (var column = 0; column < row.length; column++) {
        final key = _key(row[column]);
        if (key.isEmpty || _number(row[column]) != null) continue;
        final amount = _firstNumberAfter(row, column);
        if (key == 'SUB TOTAL' || key == 'SUBTOTAL') {
          subtotal ??= amount;
        } else if (key == 'TOTAL') {
          if (total == null && amount != null) total = amount;
        } else if (amount != null && subtotal != null && total == null) {
          charges.add(QuoteCharge(label: _text(row[column]), amount: amount.round()));
        } else if (key.startsWith('DESCUENTO')) {
          notes.add(_text(row[column]));
        }
        break; // Una etiqueta por fila.
      }
    }

    final info = _Info(rows.take(header.row).toList());
    return ProjectQuote(
      sheetName: sheetName.trim(),
      chapters: chapters,
      planLabel: info.value(['PLAN COTIZADO']) ?? info.startingWith('ACABADOS LINEA') ?? '',
      clientName: info.value(['NOMBRE DE CLIENTE', 'NOMBRE DEL CLIENTE']) ?? '',
      projectName: info.value(['NOMBRE DE PROYECTO', 'NOMBRE DEL PROYECTO', 'NOMBRE DEL CONJUNTO']) ?? '',
      areaM2: info.number(['CANTIDAD M2', 'METROS CUADRADOS']),
      bedrooms: info.number(['HABITACIONES']),
      bathrooms: info.number(['BANOS']),
      laundryArea: info.value(['ZONA DE ROPAS INDIVIDUAL']) ?? '',
      executionBusinessDays: info.businessDays(),
      quotedSubtotal: subtotal?.round(),
      charges: charges,
      quotedTotal: total?.round(),
      notes: notes.join(' '),
    );
  }

  /// "OBRA CIVIL" → "Obra civil". Los títulos se pueden editar en la vista
  /// previa antes de importar.
  static String _chapterTitle(String value) {
    final lower = value.trim().toLowerCase();
    return lower.isEmpty ? lower : lower[0].toUpperCase() + lower.substring(1);
  }

  static ({int row, _Columns columns})? _findHeader(List<List<Object?>> rows) {
    for (var index = 0; index < rows.length; index++) {
      final keys = rows[index].map(_key).toList();
      final item = keys.indexOf('ITEM');
      final description = keys.indexOf('DESCRIPCION');
      final quantity = keys.indexWhere((k) => k == 'CANT' || k == 'CANTIDAD');
      if (item < 0 || description < 0 || quantity < 0) continue;
      return (
        row: index,
        columns: _Columns(
          item: item,
          description: description,
          quantity: quantity,
          unit: keys.indexOf('UNIDAD'),
          unitPrice: keys.indexWhere((k) => k.startsWith('V/UNIT') || k == 'VALOR UNITARIO'),
          observations: keys.indexOf('OBSERVACIONES'),
        ),
      );
    }
    return null;
  }

  static Object? _at(List<Object?> row, int column) =>
      column >= 0 && column < row.length ? row[column] : null;

  static num? _firstNumberAfter(List<Object?> row, int column) {
    for (var index = column + 1; index < row.length; index++) {
      final value = _number(row[index]);
      if (value != null) return value;
    }
    return null;
  }

  static String _text(Object? value) {
    if (value == null) return '';
    if (value is num) return value == value.roundToDouble() ? value.toInt().toString() : value.toString();
    return value.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static num? _number(Object? value) {
    if (value is num) return value;
    if (value is String) {
      final cleaned = value.trim().replaceAll(r'$', '').replaceAll(' ', '');
      return num.tryParse(cleaned);
    }
    return null;
  }

  /// Clave de comparación: mayúsculas, sin tildes, espacios simples y sin
  /// ":" final.
  static String _key(Object? value) {
    if (value is! String) return '';
    const accents = {'Á': 'A', 'É': 'E', 'Í': 'I', 'Ó': 'O', 'Ú': 'U', 'Ü': 'U', 'Ñ': 'N'};
    var key = value.toUpperCase().replaceAll(RegExp(r'\s+'), ' ').trim();
    accents.forEach((from, to) => key = key.replaceAll(from, to));
    while (key.endsWith(':')) {
      key = key.substring(0, key.length - 1).trim();
    }
    return key;
  }
}

class _Columns {
  const _Columns({
    required this.item,
    required this.description,
    required this.quantity,
    required this.unit,
    required this.unitPrice,
    required this.observations,
  });
  final int item, description, quantity, unit, unitPrice, observations;
}

/// Datos del encabezado: una etiqueta y su valor en una celda a la derecha.
class _Info {
  _Info(this.rows);
  final List<List<Object?>> rows;

  Object? _raw(List<String> labels) {
    for (final row in rows) {
      for (var column = 0; column < row.length; column++) {
        if (!labels.contains(QuoteParser._key(row[column]))) continue;
        for (var next = column + 1; next < row.length; next++) {
          if (QuoteParser._text(row[next]).isNotEmpty) return row[next];
        }
      }
    }
    return null;
  }

  String? value(List<String> labels) {
    final text = QuoteParser._text(_raw(labels));
    return text.isEmpty ? null : text;
  }

  num? number(List<String> labels) => QuoteParser._number(_raw(labels));

  String? startingWith(String prefix) {
    for (final row in rows) {
      for (final cell in row) {
        if (QuoteParser._key(cell).startsWith(prefix)) return QuoteParser._text(cell);
      }
    }
    return null;
  }

  /// "el plazo estimado para entrega es de 55 dias habiles" → 55.
  int? businessDays() {
    final pattern = RegExp(r'(\d+)\s*d[ií]as\s+h[aá]biles', caseSensitive: false);
    for (final row in rows) {
      for (final cell in row) {
        if (cell is! String) continue;
        final match = pattern.firstMatch(cell);
        if (match != null) return int.parse(match.group(1)!);
      }
    }
    return null;
  }
}
