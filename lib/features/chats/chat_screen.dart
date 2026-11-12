import 'package:flutter/material.dart';

import '../shell/home_shell.dart';

/// Opens a chat (or a new one) inside the home shell's Chat tab.
Future<void> openChat(BuildContext context, {String? sessionId}) async {
  Navigator.of(context).popUntil((r) => r.isFirst);
  HomeShellState.current?.openChat(sessionId);
}
