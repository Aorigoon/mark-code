import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Connected providers the user turned off: their models are hidden from the
/// model pickers, but the key stays saved so turning back on needs nothing.
class DisabledProviders {
  DisabledProviders._();
  static const _k = 'mui.disabledProviders';
  static final ids = ValueNotifier<Set<String>>(<String>{});

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    ids.value = (p.getStringList(_k) ?? const []).toSet();
  }

  static Future<void> set(String id, bool enabled) async {
    final next = {...ids.value};
    enabled ? next.remove(id) : next.add(id);
    ids.value = next;
    final p = await SharedPreferences.getInstance();
    await p.setStringList(_k, next.toList());
  }
}
