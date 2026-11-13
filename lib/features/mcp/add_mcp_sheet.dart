import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import 'mcp_service.dart';
import '../../core/widgets/glass.dart' show showSmokedSheet, SheetLook;

Future<bool?> showAddMcpSheet(BuildContext context) => showSmokedSheet<bool>(
      context,
      builder: (_) => const _AddMcpSheet(),
    );

/// Form for a custom remote MCP server: name + URL + access token.
/// Saved in opencode.json (`mcp` key) once the engine connects.
/// Local (command) servers are not offered — they cannot run on the
/// phone (no node), so they would only fail.
class _AddMcpSheet extends StatefulWidget {
  const _AddMcpSheet();

  @override
  State<_AddMcpSheet> createState() => _AddMcpSheetState();
}

class _AddMcpSheetState extends State<_AddMcpSheet> {
  bool _saving = false;
  bool _tokenVisible = false;
  String? _error;
  final _name = TextEditingController();
  final _url = TextEditingController();
  final _token = TextEditingController();
  final _headers = TextEditingController();

  @override
  void dispose() {
    for (final c in [_name, _url, _token, _headers]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Parses `Key: value` header lines.
  static Map<String, String> _pairs(String text) {
    final out = <String, String>{};
    for (final line in text.split('\n')) {
      final i = line.indexOf(':');
      if (i <= 0) continue;
      out[line.substring(0, i).trim()] = line.substring(i + 1).trim();
    }
    return out;
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) return setState(() => _error = 'Name is required');
    final url = _url.text.trim();
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https')) || uri.host.isEmpty) {
      return setState(() => _error = 'Enter a valid server URL (http:// or https://)');
    }
    final headers = _pairs(_headers.text);
    final token = _token.text.trim();
    // Token becomes a Bearer header, unless the user already wrote an
    // Authorization header themselves.
    if (token.isNotEmpty &&
        !headers.keys.any((k) => k.toLowerCase() == 'authorization')) {
      headers['Authorization'] = 'Bearer $token';
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await McpService.add(name, McpService.remoteConfig(url, headers));
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() {
        _saving = false;
        _error = '$e';
      });
    }
  }

  Widget _field(TextEditingController c, String label, String hint,
          {int lines = 1, bool mono = false, bool obscure = false, Widget? suffix}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          decoration: BoxDecoration(
            color: SheetLook.card(context),
            border: Border.all(color: SheetLook.hairline(), width: 0.7),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: TextStyle(fontSize: 12, color: AppColors.textTertiary)),
            TextField(
              controller: c,
              minLines: lines,
              maxLines: lines,
              autocorrect: false,
              obscureText: obscure,
              style: TextStyle(fontSize: 15, color: AppColors.textPrimary, fontFamily: mono ? 'monospace' : null),
              decoration: InputDecoration(
                isDense: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: const EdgeInsets.only(top: 4),
                hintText: hint,
                hintStyle: TextStyle(color: AppColors.textTertiary),
                suffixIcon: suffix,
                suffixIconConstraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              ),
            ),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 10, 20, 20 + MediaQuery.paddingOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const SizedBox(height: 4),
          const SizedBox(height: 18),
          Text('Custom MCP server',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          const SizedBox(height: 4),
          Text('Add tools from any MCP server',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: AppColors.textSecondary)),
          const SizedBox(height: 18),
          _field(_name, 'Name', 'e.g. my-tools'),
          _field(_url, 'Server URL', 'https://example.com/mcp', mono: true),
          _field(
            _token,
            'Access token (optional)',
            'Paste your token — sent as Bearer auth',
            mono: true,
            obscure: !_tokenVisible,
            suffix: IconButton(
              icon: Icon(_tokenVisible ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 20),
              onPressed: () => setState(() => _tokenVisible = !_tokenVisible),
            ),
          ),
          _field(_headers, 'Extra headers (optional)', 'X-Custom-Header: value', lines: 2, mono: true),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 4),
              child: Text(_error!, style: TextStyle(color: AppColors.danger, fontSize: 13.5)),
            ),
          const SizedBox(height: 10),
          SizedBox(
            height: 52,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: AppColors.onAccent,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
              ),
              onPressed: _saving ? null : _save,
              child: _saving
                  ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.onAccent))
                  : const Text('Add server', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            ),
          ),
        ]),
      ),
    );
  }
}
