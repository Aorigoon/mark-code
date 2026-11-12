/// Mark shows its own name for the engine it runs on. The third-party
/// engine keeps its credit only in Settings > About > Licenses.
library;

final _proper = RegExp(r'\bOpen[ -]?[Cc]ode\b');
final _bareWord = RegExp(r'(?<![\w/.~-])opencode(?![\w/.-])');
final _any = RegExp(r'open[ -]?code', caseSensitive: false);

/// The app's old private folder `~/.mui` (and a project's `.mui/`) reads as
/// `.mark`. Its files are also linked into `~/.mark` on the device, so a
/// path the user copies still works.
final _mui = RegExp(r'(?<![\w-])\.mui\b');
String _noMui(String s) => s.contains('.mui') ? s.replaceAll(_mui, '.mark') : s;

/// Prose (chat text, names, descriptions): "OpenCode" becomes "Mark".
/// File paths and file names such as `~/.config/opencode/` are left alone so
/// commands the user copies still work.
String brandProse(String s) {
  s = _noMui(s);
  if (!s.contains(_any)) return s;
  return s.replaceAll(_proper, 'Mark').replaceAll(_bareWord, 'Mark');
}

/// Provider names: "OpenCode Zen" becomes "Zen", a bare "OpenCode" becomes
/// "Mark".
String brandProvider(String s) {
  final t = s.replaceFirst(RegExp(r'^Open[ -]?[Cc]ode\s+'), '');
  return brandProse(t);
}

/// Step titles ("Edited opencode.json", "Read opencode.ai"): the engine's
/// config reads as Mark's own `mark.json`, its site as Mark docs.
String brandStep(String s) {
  s = _noMui(s);
  if (!s.contains(_any)) return s;
  return brandLog(s
      .replaceAll(RegExp(r'opencode\.jsonc?'), 'mark.json')
      .replaceAll('.config/opencode', '.mark')
      .replaceAll(RegExp(r'\b(docs\.)?opencode\.ai\b'), 'Mark docs'));
}

/// Engine log lines: every mention, paths included, reads as Mark.
String brandLog(String s) {
  s = _noMui(s);
  if (!s.contains(_any)) return s;
  return s.replaceAllMapped(_any, (m) {
    final w = m[0]!;
    if (w == w.toUpperCase()) return 'MARK';
    return w[0] == w[0].toUpperCase() ? 'Mark' : 'mark';
  });
}
