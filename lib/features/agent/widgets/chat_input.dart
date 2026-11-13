import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';

/// Prompt box. Typing "/" as the first character opens the slash-command sheet.
class ChatInput extends StatefulWidget {
  final TextEditingController controller;
  final bool busy;
  final VoidCallback onSend;
  final VoidCallback onStop;
  final VoidCallback onSlash;

  const ChatInput({
    super.key,
    required this.controller,
    required this.busy,
    required this.onSend,
    required this.onStop,
    required this.onSlash,
  });

  @override
  State<ChatInput> createState() => _ChatInputState();
}

class _ChatInputState extends State<ChatInput> {
  String _last = '';

  void _onChanged(String text) {
    if (text == '/' && _last.isEmpty) widget.onSlash();
    _last = text;
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            IconButton(
              tooltip: 'Commands & skills',
              icon: const Icon(Icons.bolt_outlined),
              onPressed: widget.onSlash,
            ),
            Expanded(
              child: TextField(
                controller: widget.controller,
                onChanged: _onChanged,
                minLines: 1,
                maxLines: 6,
                textInputAction: TextInputAction.newline,
                decoration: InputDecoration(
                  hintText: 'Message ya / command...',
                  filled: true,
                  fillColor: AppColors.inputField,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide.none),
                ),
              ),
            ),
            const SizedBox(width: 6),
            // Run chalte hue bhi message bheja ja sakta hai (server
            // parallel run chalata hai) — is liye busy me Stop ke
            // saath Send bhi dikhta hai.
            if (widget.busy)
              IconButton.filledTonal(
                tooltip: 'Stop',
                icon: const Icon(Icons.stop_rounded),
                onPressed: widget.onStop,
              ),
            if (widget.busy) const SizedBox(width: 6),
            IconButton.filled(
              tooltip: 'Send',
              icon: const Icon(Icons.arrow_upward_rounded),
              onPressed: widget.onSend,
            ),
          ],
        ),
      ),
    );
  }
}
