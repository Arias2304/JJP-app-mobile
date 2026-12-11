import 'package:flutter_test/flutter_test.dart';
import 'package:jjp_ingenieria/core/utils/colombian_business_days.dart';

void main() {
  group('ColombianBusinessDays.holidays', () {
    test('festivos oficiales de 2026', () {
      expect(ColombianBusinessDays.holidays(2026), {
        DateTime(2026, 1, 1),
        DateTime(2026, 1, 12),
        DateTime(2026, 3, 23),
        DateTime(2026, 4, 2),
        DateTime(2026, 4, 3),
        DateTime(2026, 5, 1),
        DateTime(2026, 5, 18),
        DateTime(2026, 6, 8),
        DateTime(2026, 6, 15),
        DateTime(2026, 6, 29),
        DateTime(2026, 7, 20),
        DateTime(2026, 8, 7),
        DateTime(2026, 8, 17),
        DateTime(2026, 10, 12),
        DateTime(2026, 11, 2),
        DateTime(2026, 11, 16),
        DateTime(2026, 12, 8),
        DateTime(2026, 12, 25),
      });
    });

    test('festivos de Pascua y Emiliani en 2025', () {
      final holidays = ColombianBusinessDays.holidays(2025);
      expect(holidays, contains(DateTime(2025, 4, 17))); // Jueves Santo
      expect(holidays, contains(DateTime(2025, 4, 18))); // Viernes Santo
      expect(holidays, contains(DateTime(2025, 6, 2))); // Ascensión
      expect(holidays, contains(DateTime(2025, 6, 23))); // Corpus Christi
      expect(holidays, contains(DateTime(2025, 6, 30))); // Sagrado Corazón
      expect(holidays, contains(DateTime(2025, 1, 6))); // Reyes ya es lunes
      // San Pedro (29 jun, domingo) se traslada al 30 de junio y coincide
      // con el Sagrado Corazón: 18 festivos en 17 fechas distintas.
      expect(holidays.length, 17);
    });
  });

  group('ColombianBusinessDays.count', () {
    test('cuenta lunes a viernes incluyendo ambos extremos', () {
      // Lunes 2 al viernes 6 de febrero de 2026, sin festivos.
      expect(ColombianBusinessDays.count(DateTime(2026, 2, 2), DateTime(2026, 2, 6)), 5);
      // Dos semanas completas.
      expect(ColombianBusinessDays.count(DateTime(2026, 2, 2), DateTime(2026, 2, 15)), 10);
    });

    test('descuenta festivos', () {
      // Semana Santa 2026: jueves 2 y viernes 3 de abril son festivos.
      expect(ColombianBusinessDays.count(DateTime(2026, 3, 30), DateTime(2026, 4, 3)), 3);
    });

    test('fin de semana y rango invertido', () {
      expect(ColombianBusinessDays.count(DateTime(2026, 2, 7), DateTime(2026, 2, 8)), 0);
      expect(ColombianBusinessDays.count(DateTime(2026, 2, 6), DateTime(2026, 2, 2)), 0);
    });

    test('ignora la hora del día', () {
      expect(
          ColombianBusinessDays.count(
              DateTime(2026, 2, 2, 18, 30), DateTime(2026, 2, 2, 7)),
          1);
    });
  });

  group('ColombianBusinessDays.addBusinessDays', () {
    test('es consistente con count', () {
      final start = DateTime(2026, 12, 10);
      final end = ColombianBusinessDays.addBusinessDays(start, 55);
      expect(ColombianBusinessDays.count(start, end), 55);
      expect(ColombianBusinessDays.isBusinessDay(end), isTrue);
    });

    test('salta fines de semana y festivos', () {
      // Desde el miércoles 1 de abril de 2026, 2 días hábiles: 1 y 6 de abril.
      expect(ColombianBusinessDays.addBusinessDays(DateTime(2026, 4, 1), 2),
          DateTime(2026, 4, 6));
    });
  });
}
