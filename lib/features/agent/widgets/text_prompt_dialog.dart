import 'package:flutter/material.dart';

/// Single text-field dialog. Returns the entered text, or null on cancel.
Future<String?> showTextPromptDialog(
  BuildContext context, {
  required String title,
  String initial = '',
  String? hint,
  bool obscure = false,
  String confirmLabel = 'Save',
}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        obscureText: obscure,
        decoration: InputDecoration(hintText: hint),
        onSubmitted: (v) => Navigator.pop(ctx, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: Text(confirmLabel)),
      ],
    ),
  );
}
