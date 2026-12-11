import 'package:flutter/services.dart';

class PickedDocument {
  const PickedDocument({required this.name, required this.bytes});
  final String name;
  final Uint8List bytes;
}

/// Selector de documentos nativo (MainActivity, Storage Access Framework).
///
/// Se usa en lugar de `file_picker`: desde la versión 11 ese plugin no
/// compila su código Kotlin con AGP 9 cuando `android.builtInKotlin=false`,
/// y la 10 choca con el jvmTarget de Kotlin 2.4.
abstract final class DocumentPicker {
  static const _channel = MethodChannel('co.jjpingenieria.app/documents');

  /// Abre el selector del sistema para un Excel. Devuelve `null` si el
  /// usuario cancela.
  static Future<PickedDocument?> pickSpreadsheet() async {
    final Map<String, Object?>? result;
    try {
      result = await _channel.invokeMapMethod<String, Object?>('pickSpreadsheet');
    } on PlatformException catch (error) {
      throw FormatException(error.message ?? 'No fue posible abrir el archivo.');
    } on MissingPluginException {
      throw const FormatException(
          'Cargar archivos solo está disponible en la app de Android.');
    }
    if (result == null) return null;
    final bytes = result['bytes'];
    if (bytes is! Uint8List) {
      throw const FormatException('No fue posible leer el archivo.');
    }
    return PickedDocument(
        name: result['name'] as String? ?? 'cotizacion.xlsx', bytes: bytes);
  }
}
