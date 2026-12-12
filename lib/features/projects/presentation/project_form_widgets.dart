// ignore_for_file: curly_braces_in_flow_control_structures

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/colombian_business_days.dart';
import '../../../shared/widgets/input_formatters.dart';
import '../../users/domain/user_profile.dart';

/// Ciudades frecuentes de JJP. La primera es la predeterminada.
const projectCities = <String>[
  'Bogotá D.C.',
  'Chía',
  'Cajicá',
  'Cota',
  'Funza',
  'Mosquera',
  'Madrid',
  'Soacha',
  'Zipaquirá',
  'La Calera',
  'Sopó',
  'Tocancipá',
  'Medellín',
  'Cali',
  'Barranquilla',
];
const _otherCity = 'Otra ciudad';

/// Ciudad de la obra: lista con Bogotá D.C. por defecto y "Otra ciudad" para
/// escribirla. El valor final queda siempre en [controller].
class CityField extends StatefulWidget {
  const CityField({required this.controller, super.key});
  final TextEditingController controller;
  @override
  State<CityField> createState() => _CityFieldState();
}

class _CityFieldState extends State<CityField> {
  late String _choice;

  @override
  void initState() {
    super.initState();
    final current = widget.controller.text.trim();
    if (current.isEmpty) {
      _choice = projectCities.first;
      widget.controller.text = _choice;
    } else {
      _choice = projectCities.firstWhere(
          (city) => _same(city, current),
          orElse: () => _otherCity);
    }
  }

  static bool _same(String a, String b) =>
      _plain(a) == _plain(b) ||
      // "Bogotá", "Bogota D.C." y similares se toman como Bogotá D.C.
      (_plain(a).startsWith('bogota') && _plain(b).startsWith('bogota'));

  static String _plain(String value) {
    const accents = {'á': 'a', 'é': 'e', 'í': 'i', 'ó': 'o', 'ú': 'u'};
    var text = value.toLowerCase().trim();
    accents.forEach((from, to) => text = text.replaceAll(from, to));
    return text;
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DropdownButtonFormField<String>(
              initialValue: _choice,
              decoration: const InputDecoration(labelText: 'CIUDAD *'),
              items: [...projectCities, _otherCity]
                  .map((city) =>
                      DropdownMenuItem(value: city, child: Text(city)))
                  .toList(),
              onChanged: (value) => setState(() {
                    _choice = value ?? projectCities.first;
                    widget.controller.text =
                        _choice == _otherCity ? '' : _choice;
                  })),
          if (_choice == _otherCity)
            Padding(
                padding: const EdgeInsets.only(top: 12),
                child: TextFormField(
                    controller: widget.controller,
                    inputFormatters: [
                      AppInputFormatters.personName,
                      LengthLimitingTextInputFormatter(60),
                    ],
                    textCapitalization: TextCapitalization.words,
                    decoration:
                        const InputDecoration(labelText: 'NOMBRE DE LA CIUDAD *'),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Escribe la ciudad'
                        : null)),
        ]),
      );
}

/// Duración de la obra en días hábiles (lunes a viernes, sin festivos de
/// Colombia). La fecha de finalización se calcula desde el inicio.
class BusinessDaysField extends StatelessWidget {
  const BusinessDaysField(
      {required this.controller,
      required this.start,
      required this.onChanged,
      super.key});
  final TextEditingController controller;
  final DateTime start;
  final VoidCallback onChanged;

  /// Fecha en que termina la obra, o null si los días no son válidos.
  static DateTime? endDate(DateTime start, String days) {
    final value = int.tryParse(days.trim());
    if (value == null || value <= 0) return null;
    return ColombianBusinessDays.addBusinessDays(start, value);
  }

  @override
  Widget build(BuildContext context) {
    final end = endDate(start, controller.text);
    final startsOnHoliday = !ColombianBusinessDays.isBusinessDay(start);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextFormField(
            controller: controller,
            keyboardType: TextInputType.number,
            inputFormatters: [
              AppInputFormatters.digits,
              LengthLimitingTextInputFormatter(4),
            ],
            onChanged: (_) => onChanged(),
            decoration: const InputDecoration(
                labelText: 'DÍAS HÁBILES DE EJECUCIÓN *',
                helperText: 'Lunes a viernes, sin contar festivos.'),
            validator: (value) {
              final days = int.tryParse(value?.trim() ?? '');
              if (days == null || days <= 0)
                return 'Ingresa la cantidad de días hábiles';
              return null;
            }),
        const SizedBox(height: 10),
        Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: AppColors.soft, borderRadius: BorderRadius.circular(10)),
            child: Row(children: [
              const Icon(Icons.event_available,
                  size: 18, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(
                      end == null
                          ? 'Escribe los días hábiles para calcular la fecha de finalización.'
                          : 'Finaliza el ${formatDate(end)}'
                              '${startsOnHoliday ? ' (el inicio no es día hábil: se cuenta desde el siguiente)' : ''}.',
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w700))),
            ])),
      ]),
    );
  }
}

String formatDate(DateTime value) =>
    '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year}';

/// Selección de varias personas de un rol con chips.
class PeopleChips extends StatelessWidget {
  const PeopleChips(
      {required this.title,
      required this.users,
      required this.selected,
      required this.onChanged,
      this.emptyText = 'No hay usuarios activos con este rol.',
      this.errorText,
      super.key});
  final String title, emptyText;
  final String? errorText;
  final List<UserProfile> users;
  final Set<String> selected;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          if (users.isEmpty)
            Text(emptyText,
                style: const TextStyle(color: AppColors.muted, fontSize: 12))
          else
            Wrap(
                spacing: 7,
                runSpacing: 6,
                children: users
                    .map((user) => FilterChip(
                          label: Text(user.fullName),
                          selected: selected.contains(user.uid),
                          onSelected: (yes) {
                            yes
                                ? selected.add(user.uid)
                                : selected.remove(user.uid);
                            onChanged();
                          },
                        ))
                    .toList()),
          if (errorText != null)
            Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(errorText!,
                    style:
                        const TextStyle(color: AppColors.danger, fontSize: 12))),
        ]),
      );
}
