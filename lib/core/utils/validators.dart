abstract final class Validators {
  static final _email = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

  static String? email(String? value) {
    final email = value?.trim() ?? '';
    if (email.isEmpty) return 'El correo es obligatorio';
    if (!_email.hasMatch(email)) return 'Ingresa un correo válido';
    return null;
  }

  static String? password(String? value) =>
      (value?.isEmpty ?? true) ? 'La contraseña es obligatoria' : null;
}
