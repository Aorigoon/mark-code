/// Mark design tokens — Meta Astryx foundations par mabni, Flutter ke liye.
///
/// Astryx (github.com/meta/astryx, MIT) React ka design system hai —
/// uske components Flutter me nahi chal sakte. Is liye hum uski
/// *foundations* lete hain: token categories (Color, Spacing, Shape,
/// Typography, Elevation, Motion), light/dark palette stops, aur 8
/// themes (butter, chocolate, gothic, matcha, neutral, probe, stone,
/// y2k). Ye sirf data hai — koi bhari dependency nahi, app par koi
/// load nahi.
///
/// - Flutter apps ke liye: agent in tokens se UI banata hai.
/// - React-web apps ke liye: agent Astryx components istemal karta hai
///   (@astryxdesign/core) — [astryxComponentMap] dekho.
library;

/// Ek rang ka light/dark jora (Astryx `light-dark()` jaisa).
class ColorPair {
  final int light; // 0xAARRGGBB
  final int dark;
  const ColorPair(this.light, this.dark);

  String get lightHex =>
      '#${light.toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';
  String get darkHex =>
      '#${dark.toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';
}

/// Semantic roles — agent sirf ye naam istemal karta hai, hex kabhi nahi.
class MarkPalette {
  final ColorPair primary;
  final ColorPair onPrimary;
  final ColorPair surface;
  final ColorPair surfaceVariant;
  final ColorPair text;
  final ColorPair mutedText;
  final ColorPair border;
  final ColorPair success;
  final ColorPair warning;
  final ColorPair danger;

  const MarkPalette({
    required this.primary,
    required this.onPrimary,
    required this.surface,
    required this.surfaceVariant,
    required this.text,
    required this.mutedText,
    required this.border,
    required this.success,
    required this.warning,
    required this.danger,
  });
}

/// Poora token set — ek theme = palette + scales.
class MarkDesignTokens {
  final String themeName;
  final MarkPalette palette;

  /// 4pt grid spacing scale.
  final List<int> spacingScale;

  /// Corner radii (small, medium, large, full).
  final List<int> radii;

  /// Type scale: display, title, headline, body, caption (font sizes).
  final Map<String, double> typeScale;

  /// Elevation (shadow) levels 0-3.
  final List<double> elevation;

  const MarkDesignTokens({
    this.themeName = 'neutral',
    this.palette = const MarkPalette(
      primary: ColorPair(0xFF2563EB, 0xFF60A5FA),
      onPrimary: ColorPair(0xFFFFFFFF, 0xFF0B1220),
      surface: ColorPair(0xFFFFFFFF, 0xFF111318),
      surfaceVariant: ColorPair(0xFFF1F5F9, 0xFF1E2126),
      text: ColorPair(0xFF0F172A, 0xFFF1F5F9),
      mutedText: ColorPair(0xFF64748B, 0xFF94A3B8),
      border: ColorPair(0xFFE2E8F0, 0xFF2A2E35),
      success: ColorPair(0xFF16A34A, 0xFF4ADE80),
      warning: ColorPair(0xFFD97706, 0xFFFBBF24),
      danger: ColorPair(0xFFDC2626, 0xFFF87171),
    ),
    this.spacingScale = const [0, 4, 8, 12, 16, 20, 24, 32, 40, 48, 64],
    this.radii = const [4, 8, 12, 16, 999],
    this.typeScale = const {
      'display': 32,
      'title': 24,
      'headline': 20,
      'body': 16,
      'caption': 13,
    },
    this.elevation = const [0, 2, 4, 8],
  });

  /// Astryx ke 8 themes (packages/themes se) — har theme ka apna
  /// primary rang, baaki roles neutral rehte hain.
  static const themeNames = [
    'butter',
    'chocolate',
    'gothic',
    'matcha',
    'neutral',
    'probe',
    'stone',
    'y2k',
  ];

  factory MarkDesignTokens.forTheme(String name) {
    const primaries = {
      'butter': ColorPair(0xFF2563EB, 0xFFFDE68A), // blue + butter yellow
      'chocolate': ColorPair(0xFF92400E, 0xFFD6A77A),
      'gothic': ColorPair(0xFF7C3AED, 0xFFC4B5FD),
      'matcha': ColorPair(0xFF15803D, 0xFF86EFAC),
      'neutral': ColorPair(0xFF2563EB, 0xFF60A5FA),
      'probe': ColorPair(0xFF0891B2, 0xFF67E8F9),
      'stone': ColorPair(0xFF57534E, 0xFFD6D3D1),
      'y2k': ColorPair(0xFFDB2777, 0xFFF9A8D4),
    };
    const base = MarkDesignTokens();
    final primary = primaries[name] ?? primaries['neutral']!;
    return MarkDesignTokens(
      themeName: themeNames.contains(name) ? name : 'neutral',
      palette: MarkPalette(
        primary: primary,
        onPrimary: base.palette.onPrimary,
        surface: base.palette.surface,
        surfaceVariant: base.palette.surfaceVariant,
        text: base.palette.text,
        mutedText: base.palette.mutedText,
        border: base.palette.border,
        success: base.palette.success,
        warning: base.palette.warning,
        danger: base.palette.danger,
      ),
    );
  }

  /// Agent ke system prompt me lagne wala token block.
  String get promptBlock {
    final p = palette;
    return '''
[DESIGN TOKENS — theme: $themeName. Sirf ye tokens istemal karo.]
Colors (light / dark):
- primary: ${p.primary.lightHex} / ${p.primary.darkHex}
- surface: ${p.surface.lightHex} / ${p.surface.darkHex}
- surfaceVariant: ${p.surfaceVariant.lightHex} / ${p.surfaceVariant.darkHex}
- text: ${p.text.lightHex} / ${p.text.darkHex}
- mutedText: ${p.mutedText.lightHex} / ${p.mutedText.darkHex}
- border: ${p.border.lightHex} / ${p.border.darkHex}
- success: ${p.success.lightHex} / ${p.success.darkHex}
- warning: ${p.warning.lightHex} / ${p.warning.darkHex}
- danger: ${p.danger.lightHex} / ${p.danger.darkHex}
Spacing (4pt grid): ${spacingScale.join(', ')}
Radii: ${radii.join(', ')}
Type sizes: ${typeScale.entries.map((e) => '${e.key} ${e.value}').join(', ')}
''';
  }
}

/// Astryx React component -> Flutter widget mapping.
/// Agent React-web banaye to Astryx component, Flutter banaye to ye widget.
const astryxComponentMap = <String, String>{
  'Button': 'FilledButton / OutlinedButton (primary/secondary)',
  'TextField': 'TextField (tokens se decoration)',
  'Card': 'Card (surface, radius 12, elevation 1)',
  'Dialog': 'AlertDialog',
  'Tabs': 'TabBar + TabBarView',
  'Table': 'DataTable / ListView rows',
  'Select': 'DropdownButtonFormField',
  'Checkbox': 'CheckboxListTile',
  'Switch': 'SwitchListTile',
  'Avatar': 'CircleAvatar',
  'Badge': 'Chip / Container dot',
  'Toast': 'SnackBar',
  'ProgressBar': 'LinearProgressIndicator',
  'Spinner': 'CircularProgressIndicator',
};
