import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

/// Hoja de un libro .xlsx con los valores ya calculados por Excel.
class XlsxSheet {
  const XlsxSheet(
      {required this.name, required this.hidden, required this.rows});

  final String name;
  final bool hidden;

  /// Filas densas: `rows[0]` es la fila 1 de Excel y cada celda vale
  /// `String`, `num`, `bool` o `null`.
  final List<List<Object?>> rows;
}

/// Lector mínimo de .xlsx (Office Open XML). Usa el valor en caché que Excel
/// guarda junto a cada fórmula (`<v>`), así que las cantidades calculadas
/// llegan como números sin evaluar fórmulas. No soporta el formato .xls.
abstract final class XlsxReader {
  static List<XlsxSheet> read(Uint8List bytes) {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (_) {
      throw const FormatException(
          'El archivo no es un Excel .xlsx válido. Guárdalo como "Libro de Excel (.xlsx)".');
    }
    String? text(String path) {
      final file = archive.findFile(path);
      if (file == null) return null;
      return utf8.decode(file.content, allowMalformed: true);
    }

    final workbookXml = text('xl/workbook.xml');
    if (workbookXml == null) {
      throw const FormatException(
          'El archivo no es un Excel .xlsx válido. Guárdalo como "Libro de Excel (.xlsx)".');
    }
    final sharedStrings = _sharedStrings(text('xl/sharedStrings.xml'));
    final targets = _relationshipTargets(text('xl/_rels/workbook.xml.rels'));

    final sheets = <XlsxSheet>[];
    final workbook = XmlDocument.parse(workbookXml);
    for (final sheet in workbook.findAllElements('sheet')) {
      final name = sheet.getAttribute('name') ?? '';
      final relationId = sheet.attributes
          .where((a) => a.name.local == 'id')
          .map((a) => a.value)
          .firstOrNull;
      final target = relationId == null ? null : targets[relationId];
      if (target == null) continue;
      final xml = text(target);
      if (xml == null) continue;
      final state = sheet.getAttribute('state');
      sheets.add(XlsxSheet(
          name: name,
          hidden: state == 'hidden' || state == 'veryHidden',
          rows: _rows(xml, sharedStrings)));
    }
    return sheets;
  }

  static List<String> _sharedStrings(String? xml) {
    if (xml == null) return const [];
    return XmlDocument.parse(xml)
        .findAllElements('si')
        .map((si) => si.descendantElements
            // Las guías fonéticas (rPh) no forman parte del texto visible.
            .where((e) =>
                e.name.local == 't' &&
                !e.ancestorElements.any((a) => a.name.local == 'rPh'))
            .map((e) => e.innerText)
            .join())
        .toList();
  }

  static Map<String, String> _relationshipTargets(String? xml) {
    if (xml == null) return const {};
    final result = <String, String>{};
    for (final rel in XmlDocument.parse(xml).findAllElements('Relationship')) {
      final id = rel.getAttribute('Id');
      var target = rel.getAttribute('Target');
      if (id == null || target == null) continue;
      target = target.startsWith('/') ? target.substring(1) : 'xl/$target';
      result[id] = target;
    }
    return result;
  }

  static List<List<Object?>> _rows(String xml, List<String> sharedStrings) {
    final cells = <int, Map<int, Object?>>{};
    var maxRow = 0;
    for (final cell in XmlDocument.parse(xml).findAllElements('c')) {
      final reference = cell.getAttribute('r');
      if (reference == null) continue;
      final position = _position(reference);
      if (position == null) continue;
      final value = _value(cell, sharedStrings);
      if (value == null) continue;
      cells.putIfAbsent(position.row, () => {})[position.column] = value;
      if (position.row > maxRow) maxRow = position.row;
    }
    return List.generate(maxRow, (index) {
      final row = cells[index + 1];
      if (row == null || row.isEmpty) return const <Object?>[];
      final width = row.keys.reduce((a, b) => a > b ? a : b) + 1;
      return List<Object?>.generate(width, (column) => row[column]);
    });
  }

  static Object? _value(XmlElement cell, List<String> sharedStrings) {
    final type = cell.getAttribute('t');
    final raw = cell.getElement('v')?.innerText;
    switch (type) {
      case 's':
        final index = int.tryParse(raw ?? '');
        return index == null || index >= sharedStrings.length
            ? null
            : sharedStrings[index];
      case 'inlineStr':
        return cell.findAllElements('t').map((e) => e.innerText).join();
      case 'str':
        return raw;
      case 'b':
        return raw == null ? null : raw == '1';
      case 'e':
        return null; // #N/A, #REF!, etc.
      default:
        return raw == null ? null : num.tryParse(raw);
    }
  }

  /// "AB12" → fila 12, columna 27 (base 0).
  static ({int row, int column})? _position(String reference) {
    final match = RegExp(r'^([A-Z]+)(\d+)$').firstMatch(reference);
    if (match == null) return null;
    var column = 0;
    for (final unit in match.group(1)!.codeUnits) {
      column = column * 26 + (unit - 64);
    }
    return (row: int.parse(match.group(2)!), column: column - 1);
  }
}
