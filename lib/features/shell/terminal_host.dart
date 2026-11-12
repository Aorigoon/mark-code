import 'package:flutter/foundation.dart';

/// Keeps the terminal mounted (so its sessions survive) while it is hidden.
/// Settings → Terminal opens it full screen; back hides it again.
class TerminalHost extends ChangeNotifier {
  TerminalHost._();
  static final instance = TerminalHost._();

  bool mounted = false;
  bool visible = false;

  /// Opened from Settings: closing goes back to Settings, not the chat.
  bool fromSettings = false;

  void open({bool fromSettings = false}) {
    this.fromSettings = fromSettings;
    mounted = true;
    visible = true;
    notifyListeners();
  }

  void close() {
    visible = false;
    notifyListeners();
  }
}
