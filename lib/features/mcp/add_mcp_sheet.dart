import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import 'mcp_service.dart';
import '../../core/widgets/glass.dart' show showSmokedSheet, SheetLook;

Future<bool?> showAddMcpSheet(BuildContext context) => showSmokedSheet<bool>(
      context,
      builder: (_) => const _AddMcpSheet(),
    );

/// Form for a local (command + args + env) or remote (URL + headers) server.
class _AddMcpSheet extends StatefulWidget {
  const _AddMcpSheet();

  @override
  State<_AddMcpSheet> createState() => _AddMcpSheetState();
}

class _AddMcpSheetState extends State<_AddMcpSheet> {
  bool _remote = true;
  bool _saving = false;
  String? _error;
  final _name = TextEditingController();
  final _command = TextEditingController();
  final _args = TextEditingController();
  final _env = TextEditingController();
  final _url = TextEditingController();
  final _headers = TextEditingController();

  @override
  void dispose() {
    for (final c in [_name, _command, _args, _env, _url, _headers]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Parses `KEY=value` (env) or `Key: value` (headers) lines.
  static Map<String, String> _pairs(String text, String sep) {
    final out = <String, String>{};
    for (final line in text.split('\n')) {
      final i = line.indexOf(sep);
      if (i <= 0) continue;
      out[line.substring(0, i).trim()] = line.substring(i + 1).trim();
    }
    return out;
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) return setState(() => _error = 'Name is required');
    final config = _remote
        ? McpService.remoteConfig(_url.text.trim(), _pairs(_headers.text, ':'))
        : McpService.localConfig(
            [
              _command.text.trim(),
              ..._args.text.split(RegExp(r'\s+')).where((a) => a.isNotEmpty),
            ],
            _pairs(_env.text, '='),
          );
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await McpService.add(name, config);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() {
        _saving = false;
        _error = '$e';
      });
    }
  }

  Widget _field(TextEditingController c, String label, String hint, {int lines = 1, bool mono = false}) => Padding(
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
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: AppColors.ink.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(22)),
            child: Row(children: [
              for (final (v, l) in const [(true, 'Remote URL'), (false, 'Local command')])
                Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => _remote = v),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _remote == v ? AppColors.accent : Colors.transparent,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Text(l,
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              color: _remote == v ? AppColors.onAccent : AppColors.textSecondary)),
                    ),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 14),
          _field(_name, 'Name', 'e.g. my-tools'),
          if (_remote) ...[
            _field(_url, 'Server URL', 'https://example.com/mcp', mono: true),
            _field(_headers, 'Headers (optional)', 'Authorization: Bearer …', lines: 2, mono: true),
          ] else ...[
            _field(_command, 'Command', 'npx', mono: true),
            _field(_args, 'Arguments', '-y @scope/server', mono: true),
            _field(_env, 'Environment (optional)', 'API_KEY=…', lines: 2, mono: true),
          ],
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
