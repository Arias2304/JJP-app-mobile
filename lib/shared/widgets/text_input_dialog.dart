import 'package:flutter/material.dart';

/// Diálogo con un campo de texto. Devuelve el texto (sin espacios a los
/// lados) al guardar, o null al cancelar.
///
/// El controlador vive dentro del diálogo y se libera cuando el diálogo se
/// desmonta. Liberarlo desde quien llama, apenas se cierra el diálogo, rompe
/// la app ("_dependents.isEmpty") porque el campo sigue en pantalla durante la
/// animación de cierre.
Future<String?> showTextInputDialog(
  BuildContext context, {
  required String title,
  String initialValue = '',
  String? label,
  String confirmLabel = 'Guardar',
  String cancelLabel = 'Cancelar',
  int minLines = 1,
  int maxLines = 5,
}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _TextInputDialog(
        title: title,
        initialValue: initialValue,
        label: label,
        confirmLabel: confirmLabel,
        cancelLabel: cancelLabel,
        minLines: minLines,
        maxLines: maxLines,
      ),
    );

class _TextInputDialog extends StatefulWidget {
  const _TextInputDialog({
    required this.title,
    required this.initialValue,
    required this.label,
    required this.confirmLabel,
    required this.cancelLabel,
    required this.minLines,
    required this.maxLines,
  });
  final String title, initialValue, confirmLabel, cancelLabel;
  final String? label;
  final int minLines, maxLines;

  @override
  State<_TextInputDialog> createState() => _TextInputDialogState();
}

class _TextInputDialogState extends State<_TextInputDialog> {
  late final _controller = TextEditingController(text: widget.initialValue);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: TextField(
          controller: _controller,
          autofocus: true,
          minLines: widget.minLines,
          maxLines: widget.maxLines,
          decoration: widget.label == null
              ? null
              : InputDecoration(labelText: widget.label),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(widget.cancelLabel)),
          FilledButton(
              onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
              child: Text(widget.confirmLabel)),
        ],
      );
}
