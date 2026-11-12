import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'opencode_client.dart';

/// Persisted client-side preferences for the agent.
class OpenCodeSettings extends ChangeNotifier {
  OpenCodeSettings._();
  static final instance = OpenCodeSettings._();

  static const _kBaseUrl = 'opencode.baseUrl';
  static const _kModel = 'opencode.defaultModel';
  static const _kAgent = 'opencode.agent';
  static const _kAutoStart = 'opencode.autoStart';

  String baseUrl = OpenCodeClient.defaultBaseUrl;

  /// `provider/model`, or null to let the server decide.
  String? defaultModel;
  String? agent;
  bool autoStart = true;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    baseUrl = p.getString(_kBaseUrl) ?? OpenCodeClient.defaultBaseUrl;
    defaultModel = p.getString(_kModel);
    agent = p.getString(_kAgent);
    autoStart = p.getBool(_kAutoStart) ?? true;
    notifyListeners();
  }

  Future<void> setBaseUrl(String value) async {
    baseUrl = value.trim().isEmpty ? OpenCodeClient.defaultBaseUrl : value.trim();
    await (await SharedPreferences.getInstance()).setString(_kBaseUrl, baseUrl);
    notifyListeners();
  }

  Future<void> setDefaultModel(String? ref) async {
    defaultModel = ref;
    final p = await SharedPreferences.getInstance();
    ref == null ? await p.remove(_kModel) : await p.setString(_kModel, ref);
    notifyListeners();
  }

  Future<void> setAgent(String? name) async {
    agent = name;
    final p = await SharedPreferences.getInstance();
    name == null ? await p.remove(_kAgent) : await p.setString(_kAgent, name);
    notifyListeners();
  }

  Future<void> setAutoStart(bool value) async {
    autoStart = value;
    await (await SharedPreferences.getInstance()).setBool(_kAutoStart, value);
    notifyListeners();
  }
}
