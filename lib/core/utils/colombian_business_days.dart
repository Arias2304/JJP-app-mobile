/// Días hábiles en Colombia: lunes a viernes, sin festivos nacionales.
///
/// Los festivos se calculan sin conexión: fechas fijas, festivos trasladados
/// al lunes siguiente (Ley 51 de 1983, "Ley Emiliani") y los que dependen de
/// la Pascua. Las horas se ignoran: solo cuenta el día calendario.
abstract final class ColombianBusinessDays {
  static final Map<int, Set<DateTime>> _cache = {};

  /// Festivos nacionales de [year], normalizados a medianoche.
  static Set<DateTime> holidays(int year) =>
      _cache.putIfAbsent(year, () => _computeHolidays(year));

  static bool isHoliday(DateTime date) =>
      holidays(date.year).contains(_day(date));

  static bool isBusinessDay(DateTime date) =>
      date.weekday != DateTime.saturday &&
      date.weekday != DateTime.sunday &&
      !isHoliday(date);

  /// Días hábiles entre [start] y [end], ambos incluidos. Devuelve 0 si
  /// [end] es anterior a [start].
  static int count(DateTime start, DateTime end) {
    var current = _day(start);
    final last = _day(end);
    var total = 0;
    while (!current.isAfter(last)) {
      if (isBusinessDay(current)) total++;
      current = DateTime(current.year, current.month, current.day + 1);
    }
    return total;
  }

  /// Fecha en la que se completan [days] días hábiles contando desde [start]
  /// (incluido si es hábil). Con [days] <= 0 devuelve [start] sin hora.
  static DateTime addBusinessDays(DateTime start, int days) {
    var current = _day(start);
    if (days <= 0) return current;
    var remaining = days;
    while (true) {
      if (isBusinessDay(current)) {
        remaining--;
        if (remaining == 0) return current;
      }
      current = DateTime(current.year, current.month, current.day + 1);
    }
  }

  static DateTime _day(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  static Set<DateTime> _computeHolidays(int year) {
    DateTime nextMonday(DateTime date) {
      final shift = (DateTime.monday - date.weekday) % 7;
      return DateTime(date.year, date.month, date.day + shift);
    }

    final easter = _easterSunday(year);
    DateTime fromEaster(int days) =>
        DateTime(easter.year, easter.month, easter.day + days);

    return {
      // Fijos.
      DateTime(year, 1, 1), // Año Nuevo
      DateTime(year, 5, 1), // Día del Trabajo
      DateTime(year, 7, 20), // Independencia
      DateTime(year, 8, 7), // Batalla de Boyacá
      DateTime(year, 12, 8), // Inmaculada Concepción
      DateTime(year, 12, 25), // Navidad
      // Trasladables al lunes (Ley Emiliani).
      nextMonday(DateTime(year, 1, 6)), // Reyes Magos
      nextMonday(DateTime(year, 3, 19)), // San José
      nextMonday(DateTime(year, 6, 29)), // San Pedro y San Pablo
      nextMonday(DateTime(year, 8, 15)), // Asunción de la Virgen
      nextMonday(DateTime(year, 10, 12)), // Día de la Raza
      nextMonday(DateTime(year, 11, 1)), // Todos los Santos
      nextMonday(DateTime(year, 11, 11)), // Independencia de Cartagena
      // Dependientes de la Pascua.
      fromEaster(-3), // Jueves Santo
      fromEaster(-2), // Viernes Santo
      fromEaster(43), // Ascensión del Señor (lunes)
      fromEaster(64), // Corpus Christi (lunes)
      fromEaster(71), // Sagrado Corazón (lunes)
    };
  }

  /// Domingo de Pascua (algoritmo gregoriano anónimo de Meeus/Jones/Butcher).
  static DateTime _easterSunday(int year) {
    final a = year % 19;
    final b = year ~/ 100;
    final c = year % 100;
    final d = b ~/ 4;
    final e = b % 4;
    final f = (b + 8) ~/ 25;
    final g = (b - f + 1) ~/ 3;
    final h = (19 * a + b - d - g + 15) % 30;
    final i = c ~/ 4;
    final k = c % 4;
    final l = (32 + 2 * e + 2 * i - h - k) % 7;
    final m = (a + 11 * h + 22 * l) ~/ 451;
    final month = (h + l - 7 * m + 114) ~/ 31;
    final day = (h + l - 7 * m + 114) % 31 + 1;
    return DateTime(year, month, day);
  }
}
