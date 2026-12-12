import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jjp_ingenieria/features/projects/domain/task_payment.dart';
import 'package:jjp_ingenieria/features/quotes/data/xlsx_reader.dart';
import 'package:jjp_ingenieria/features/quotes/domain/project_quote.dart';
import 'package:jjp_ingenieria/features/quotes/domain/quote_parser.dart';
import 'package:jjp_ingenieria/features/quotes/domain/quote_weights.dart';

/// Hoja con la misma forma que "PREMIUM" del COTIZADOR JJP 2026: encabezado,
/// tabla con capítulos, ítems no contratados, un obsequio y el pie con AIU.
List<List<Object?>> sampleSheet() {
  final rows = List<List<Object?>>.generate(80, (_) => <Object?>[]);
  void put(int row, Map<int, Object?> cells) {
    final width = cells.keys.reduce((a, b) => a > b ? a : b) + 1;
    rows[row - 1] = List<Object?>.generate(width, (c) => cells[c]);
  }

  put(7, {0: 'NOMBRE DE CLIENTE:', 3: 'CLIENTE PRUEBA'});
  put(9, {0: ' ACABADOS LINEA PREMIUM'});
  put(13, {
    0: '1. FORMA DE PAGO: anticipo.\n2. TIEMPO DE EJECUCION: el plazo estimado para entrega es de 55 dias habiles en cuanto se cumpla'
  });
  put(16, {0: 'NOMBRE DE PROYECTO ', 2: 'CONJUNTO X'});
  put(17, {0: 'CANTIDAD M2 ', 2: 33});
  put(18, {0: 'HABITACIONES', 2: 1});
  put(19, {0: 'BAÑOS', 2: 1});
  put(20, {0: 'ZONA DE ROPAS INDIVIDUAL', 2: 'SI'});
  put(21, {0: 'PLAN COTIZADO', 2: ' ACABADOS LINEA PREMIUM'});
  put(23, {0: 'ITEM', 1: 'DESCRIPCION', 4: 'CANT', 5: 'UNIDAD', 6: 'V/Unitario', 8: 'VALOR', 9: 'OBSERVACIONES'});
  put(24, {0: 'OBRA CIVIL', 8: 1380000});
  put(25, {0: 1, 1: 'Desmontes y demoliciones generales', 4: 1, 5: 'glb', 6: 130000, 7: 130000});
  put(26, {0: 2, 1: '  Trasiego o retiro   de escombros ', 4: 1, 5: 'glb', 6: 250000, 7: 250000});
  put(27, {0: 7, 1: 'Nicho contra muro (no contratado)', 5: 'm2', 6: 110000, 7: 0});
  put(28, {0: 7, 1: 'Panel led', 4: 0, 5: 'und', 6: 48000, 7: 0});
  put(29, {0: 9, 1: 'Pintura', 4: 62.5, 5: 'm2', 6: 16000, 7: 1000000});
  put(30, {0: 'CARPINTERIA', 8: 2100000});
  put(31, {0: 1, 1: 'Mueble superior de cocina', 4: 3, 5: 'ml', 6: 700000, 7: 2100000});
  put(32, {0: 'ELECTRODOMESTICOS', 8: 0});
  put(33, {0: 2, 1: 'Campana extractora', 5: 'und', 6: 350000, 7: 0, 9: 'OBSEQUIO'});
  put(35, {0: 1, 5: 'SUB TOTAL', 8: 3480000});
  put(36, {5: 'A (10%)', 8: 348000, 12: 999});
  put(37, {5: 'IVA 19%', 8: 12000.4});
  put(38, {4: 1});
  put(40, {4: 'TOTAL ', 7: 3840000.000000007});
  put(42, {1: 'NOTA: EL IVA SE CALCULA SOBRE LA UTILIDAD.'});
  put(45, {3: 'OTRO', 4: 'TOTAL', 5: 3840000});
  put(47, {4: 'Descuento incluido.'});
  return rows;
}

Uint8List buildXlsx() {
  String xml(String body) => '<?xml version="1.0" encoding="UTF-8"?>$body';
  final files = {
    'xl/workbook.xml': xml(
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>'
        '<sheet name="MACRO" sheetId="1" r:id="rId1"/>'
        '<sheet name="BASE" sheetId="2" state="hidden" r:id="rId2"/>'
        '</sheets></workbook>'),
    'xl/_rels/workbook.xml.rels': xml(
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Target="worksheets/sheet1.xml"/>'
        '<Relationship Id="rId2" Target="/xl/worksheets/sheet2.xml"/>'
        '</Relationships>'),
    'xl/sharedStrings.xml': xml(
        '<sst><si><t>BAÑOS</t></si><si><r><t>Hola </t></r><r><t>mundo</t></r>'
        '<rPh><t>x</t></rPh></si></sst>'),
    'xl/worksheets/sheet1.xml': xml(
        '<worksheet><sheetData>'
        '<row r="2"><c r="A2" t="s"><v>0</v></c><c r="C2"><f>1+1</f><v>2</v></c></row>'
        '<row r="3"><c r="AB3" t="s"><v>1</v></c><c r="B3" t="str"><f>"a"</f><v>texto</v></c>'
        '<c r="C3" t="inlineStr"><is><t>en línea</t></is></c><c r="D3" t="e"><v>#REF!</v></c>'
        '<c r="E3" t="b"><v>1</v></c></row>'
        '</sheetData></worksheet>'),
    'xl/worksheets/sheet2.xml': xml('<worksheet><sheetData/></worksheet>'),
  };
  final archive = Archive();
  files.forEach((name, content) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  });
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  group('XlsxReader', () {
    test('lee hojas, visibilidad y valores en caché', () {
      final sheets = XlsxReader.read(buildXlsx());
      expect(sheets.map((s) => s.name), ['MACRO', 'BASE']);
      expect(sheets.map((s) => s.hidden), [false, true]);
      final rows = sheets.first.rows;
      expect(rows.length, 3);
      expect(rows[0], isEmpty);
      expect(rows[1], ['BAÑOS', null, 2]);
      expect(rows[2][1], 'texto');
      expect(rows[2][2], 'en línea');
      expect(rows[2][3], isNull); // error de fórmula
      expect(rows[2][4], true);
      expect(rows[2][27], 'Hola mundo'); // columna AB, sin guía fonética
    });

    test('rechaza archivos que no son .xlsx', () {
      expect(() => XlsxReader.read(Uint8List.fromList([1, 2, 3])),
          throwsFormatException);
    });
  });

  group('QuoteParser', () {
    final quote = QuoteParser.parse('PREMIUM ', sampleSheet())!;

    test('capítulos e ítems en el orden de las filas', () {
      expect(quote.sheetName, 'PREMIUM');
      expect(quote.chapters.map((c) => c.title),
          ['Obra civil', 'Carpinteria', 'Electrodomesticos']);
      expect(quote.chapters.first.items.map((i) => i.description), [
        'Desmontes y demoliciones generales',
        'Trasiego o retiro de escombros',
        'Nicho contra muro (no contratado)',
        'Panel led',
        'Pintura',
      ]);
    });

    test('omite ítems sin cantidad salvo con observación', () {
      final civil = quote.chapters.first.items;
      expect(civil.map((i) => i.included), [true, true, false, false, true]);
      final gift = quote.chapters[2].items.single;
      expect((gift.included, gift.observation, gift.value), (true, 'OBSEQUIO', 0));
      expect(quote.includedItemCount, 5);
      expect(quote.excludedItemCount, 2);
    });

    test('valor = cantidad × valor unitario', () {
      expect(quote.chapters.first.items.last.value, 1000000);
      expect(quote.chapters.first.subtotal, 1380000);
      expect(quote.includedSubtotal, 3480000);
    });

    test('pie con subtotal, recargos y total del Excel', () {
      expect(quote.quotedSubtotal, 3480000);
      expect(quote.charges.map((c) => (c.label, c.amount)),
          [('A (10%)', 348000), ('IVA 19%', 12000)]);
      expect(quote.quotedTotal, 3840000);
      expect(quote.notes, 'Descuento incluido.');
    });

    test('datos de referencia del encabezado', () {
      expect(quote.clientName, 'CLIENTE PRUEBA');
      expect(quote.projectName, 'CONJUNTO X');
      expect(quote.planLabel, 'ACABADOS LINEA PREMIUM');
      expect((quote.areaM2, quote.bedrooms, quote.bathrooms), (33, 1, 1));
      expect(quote.laundryArea, 'SI');
      expect(quote.executionBusinessDays, 55);
    });

    test('hoja sin tabla de cotización', () {
      expect(QuoteParser.parse('MACRO', [
        ['COTIZACION INICIAL'],
        ['NOMBRE DEL CLIENTE', null, 'X'],
      ]), isNull);
    });

    test('lo guardado solo incluye ítems marcados', () {
      final data = quote.toFirestore('p1');
      final chapters = data['chapters'] as List;
      expect(chapters.length, 3);
      expect(((chapters.first as Map)['items'] as List).length, 3);
    });
  });

  group('QuoteWeights', () {
    num sum(List<num> values) =>
        (values.fold<num>(0, (a, b) => a + b) * 100).round() / 100;

    test('proporcional al valor y suma 100', () {
      final weights = QuoteWeights.distribute([130000, 250000, 1000000]);
      expect(weights, [9.42, 18.12, 72.46]);
      expect(sum(weights), 100);
    });

    test('un valor 0 recibe 1 % y nunca queda en 0', () {
      final weights = QuoteWeights.distribute([0, 3000000]);
      expect(weights, [1, 99]);
      final tiny = QuoteWeights.distribute([1, 100000000, 100000000]);
      expect(tiny.every((w) => w > 0), isTrue);
      expect(sum(tiny), 100);
    });

    test('sin valores reparte igual', () {
      final weights = QuoteWeights.distribute([0, 0, 0]);
      expect(sum(weights), 100);
      expect(weights.every((w) => w > 33 && w < 34), isTrue);
      expect(QuoteWeights.distribute([5]), [100]);
    });
  });

  group('Presupuesto del cliente desde la cotización', () {
    const chapter = QuoteChapter(title: 'OBRA CIVIL', items: [
      QuoteItem(description: 'Muro', quantity: 2, unit: 'm2', unitPrice: 1000),
      QuoteItem(
          description: 'No contratado',
          quantity: 0,
          unit: 'un',
          unitPrice: 5000,
          included: false),
    ]);

    test('usa el total del Excel (con AIU/IVA) cuando existe', () {
      const quote = ProjectQuote(
          sheetName: 'PREMIUM', chapters: [chapter], quotedTotal: 2500.4);
      expect(quote.clientBudgetAmount, 2500);
    });

    test('sin total en el Excel usa la suma de los ítems seleccionados', () {
      const quote = ProjectQuote(sheetName: 'PREMIUM', chapters: [chapter]);
      expect(quote.clientBudgetAmount, 2000);
    });
  });

  group('Capítulo → actividad, ítem → tarea', () {
    const payments = [
      TaskPayment(taskId: 't1', projectId: 'p', activityId: 'a1', amount: 300),
      // Tarea creada a mano dentro de la actividad del capítulo.
      TaskPayment(taskId: 'tx', projectId: 'p', activityId: 'a1', amount: 50),
      TaskPayment(taskId: 'old', projectId: 'p', activityId: 'legacy', amount: 70),
    ];
    const chapter = QuoteChapter(title: 'OBRA CIVIL', activityId: 'a1', items: [
      QuoteItem(
          description: 'Desmontes',
          quantity: 1,
          unit: 'glb',
          unitPrice: 130000,
          taskId: 't1'),
      QuoteItem(
          description: 'Trasiego',
          quantity: 1,
          unit: 'glb',
          unitPrice: 250000,
          taskId: 't2'),
    ]);

    test('el pago del ítem es el de su tarea', () {
      expect(chapter.items.map((i) => i.workerPay(payments)), [300, 0]);
    });

    test('el capítulo suma todas las tareas de su actividad', () {
      expect(chapter.workerPay(payments), 350);
    });

    test('cotizaciones antiguas (ítem = actividad) siguen sumando', () {
      const legacy = QuoteChapter(title: 'X', objectiveId: 'o1', items: [
        QuoteItem(
            description: 'Muro',
            quantity: 1,
            unit: 'm2',
            unitPrice: 10,
            activityId: 'legacy'),
      ]);
      expect(legacy.workerPay(payments), 70);
      const quote = ProjectQuote(sheetName: 'S', chapters: [chapter, legacy]);
      expect(quote.activityIds, {'a1', 'legacy'});
    });

    test('guarda y relee los ids de actividad y tarea', () {
      final read = QuoteChapter.fromMap(chapter.toMap());
      expect(read.activityId, 'a1');
      expect(read.items.map((i) => i.taskId), ['t1', 't2']);
    });
  });
}
