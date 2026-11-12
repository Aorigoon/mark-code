import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/widgets/cat_pet.dart';
import '../../core/widgets/pet_characters.dart';

/// Background presets of the home-screen widget: a two-colour gradient
/// (top-left to bottom-right). Any other colour comes from the colour wheel.
enum WidgetBg {
  mark('Mark', 0xFF3A2A6B, 0xFF1A1433),
  dark('Dark', 0xF20B0B0C, 0xF20B0B0C),
  light('Light', 0xF7FFFFFF, 0xF7FFFFFF),
  clear('Clear', 0x00000000, 0x00000000),
  sunset('Sunset', 0xFFFF7A59, 0xFF7B2FBF),
  ocean('Ocean', 0xFF1E88E5, 0xFF0B2A5B),
  mint('Mint', 0xFFB8F5D8, 0xFF6FD6C2),
  rose('Rose', 0xFFFF8FB1, 0xFF8E2C6B),
  peach('Peach', 0xFFFFD3A5, 0xFFFD6585),
  lemon('Lemon', 0xFFFFF3A6, 0xFFF6B93B),
  lavender('Lavender', 0xFFE0C3FC, 0xFF8EC5FC),
  forest('Forest', 0xFF1D6B5C, 0xFF0E2F2A),
  candy('Candy', 0xFFFBC2EB, 0xFFA6C1EE),
  ember('Ember', 0xFFFF5E3A, 0xFFB31217),
  night('Night', 0xFF2B3240, 0xFF0F1218),
  sky('Sky', 0xFF9BE2FF, 0xFF3D8BFF);

  final String label;
  final int a;
  final int b;
  const WidgetBg(this.label, this.a, this.b);

  static WidgetBg byName(String? n) => WidgetBg.values.firstWhere((b) => b.name == n, orElse: () => WidgetBg.mark);
}

/// Text fonts the widget can use (Android system families, see mui_widget.xml).
enum WidgetFont {
  clean('Clean'),
  serif('Serif'),
  mono('Mono'),
  condensed('Condensed'),
  playful('Playful');

  final String label;
  const WidgetFont(this.label);
  static WidgetFont byName(String? n) => WidgetFont.values.firstWhere((f) => f.name == n, orElse: () => WidgetFont.clean);
}

/// LED colours of the dot-matrix widget.
enum DotColor {
  white('White', 0xFFF4F4F6),
  green('Green', 0xFF5CFF8F),
  amber('Amber', 0xFFFFB547),
  pink('Pink', 0xFFFF6FAE),
  cyan('Cyan', 0xFF55E6FF),
  violet('Violet', 0xFFB18CFF),
  red('Red', 0xFFFF5C5C);

  final String label;
  final int argb;
  const DotColor(this.label, this.argb);
  static DotColor byName(String? n) => DotColor.values.firstWhere((d) => d.name == n, orElse: () => DotColor.white);
}

/// Which home-screen widget a design is for (one Android widget each).
enum WidgetLayout {
  card('Card', 'Character, status and buttons · 4×2'),
  mini('Mini', 'Just the character · 2×2'),
  dot('Dot matrix', 'Glowing LED display · 4×2');

  final String label;
  final String hint;
  const WidgetLayout(this.label, this.hint);
  static WidgetLayout byName(String? n) => WidgetLayout.values.firstWhere((l) => l.name == n, orElse: () => WidgetLayout.card);
}

/// Everything the user can change about the home-screen widget.
@immutable
class WidgetDesign {
  final PetKind pet;
  final WidgetLayout layout;

  /// Named coat of [pet] (see [petCoats]); [coatArgb] overrides it.
  final String coat;
  final int? coatArgb;
  final CatAccessory accessory;

  /// Background gradient; [bgClear] = transparent with a hairline edge.
  final int bgA;
  final int bgB;
  final bool bgClear;

  /// Null = black or white, whichever reads better on the background.
  final int? textArgb;
  final WidgetFont font;
  final int dotArgb;

  /// Small caps line above the status ("MARK").
  final String label;

  /// What the widget says while nothing runs.
  final String idleTitle;
  final String idleSub;

  /// Show the chat title and last line (off = only the mood).
  final bool details;

  const WidgetDesign({
    this.pet = PetKind.cat,
    this.layout = WidgetLayout.card,
    this.coat = 'ginger',
    this.coatArgb,
    this.accessory = CatAccessory.none,
    this.bgA = 0xFF3A2A6B,
    this.bgB = 0xFF1A1433,
    this.bgClear = false,
    this.textArgb,
    this.font = WidgetFont.clean,
    this.dotArgb = 0xFFF4F4F6,
    this.label = defaultLabel,
    this.idleTitle = defaultIdleTitle,
    this.idleSub = defaultIdleSub,
    this.details = true,
  });

  static const defaultLabel = 'MARK';
  static const defaultIdleTitle = 'Sleeping';
  static const defaultIdleSub = 'Tap to start a chat';

  /// Custom fur colours, when the coat came from the colour wheel.
  PetColors? get customColors => coatArgb == null ? null : PetColors.from(Color(coatArgb!));

  /// Colours the character is drawn with.
  PetColors get petColors => customColors ?? petCoat(pet, coat).colors;

  Color get colorA => Color(bgA);
  Color get colorB => Color(bgB);

  /// True when dark text reads better than white on the background.
  bool get autoDarkText {
    if (bgClear) return false;
    final l = (colorA.computeLuminance() * 0.5 + colorB.computeLuminance() * 0.5);
    return l > 0.5;
  }

  Color get textColor => Color(textArgb ?? (autoDarkText ? 0xFF141416 : 0xFFFFFFFF));
  bool get darkText => textColor.computeLuminance() < 0.4;

  /// The preset these background colours are, if any.
  WidgetBg? get bgPreset {
    if (bgClear) return WidgetBg.clear;
    for (final b in WidgetBg.values) {
      if (b != WidgetBg.clear && b.a == bgA && b.b == bgB) return b;
    }
    return null;
  }

  /// Identifies the character frames (character + colours + accessory + LEDs).
  String get frameKey =>
      '${pet.name}_${coatArgb == null ? coat : coatArgb!.toRadixString(16)}_${accessory.name}_${dotArgb.toRadixString(16)}';

  WidgetDesign copyWith({
    PetKind? pet,
    WidgetLayout? layout,
    String? coat,
    int? coatArgb,
    bool clearCoatArgb = false,
    CatAccessory? accessory,
    int? bgA,
    int? bgB,
    bool? bgClear,
    int? textArgb,
    bool clearTextArgb = false,
    WidgetFont? font,
    int? dotArgb,
    String? label,
    String? idleTitle,
    String? idleSub,
    bool? details,
  }) =>
      WidgetDesign(
        pet: pet ?? this.pet,
        layout: layout ?? this.layout,
        coat: coat ?? this.coat,
        coatArgb: clearCoatArgb ? null : (coatArgb ?? this.coatArgb),
        accessory: accessory ?? this.accessory,
        bgA: bgA ?? this.bgA,
        bgB: bgB ?? this.bgB,
        bgClear: bgClear ?? this.bgClear,
        textArgb: clearTextArgb ? null : (textArgb ?? this.textArgb),
        font: font ?? this.font,
        dotArgb: dotArgb ?? this.dotArgb,
        label: label ?? this.label,
        idleTitle: idleTitle ?? this.idleTitle,
        idleSub: idleSub ?? this.idleSub,
        details: details ?? this.details,
      );

  /// Background from one picked colour: a soft gradient from a lighter to a
  /// deeper tone of it.
  WidgetDesign withBgColor(Color c) {
    final h = HSLColor.fromColor(c);
    final a = h.withLightness((h.lightness + 0.1).clamp(0.0, 0.95)).toColor();
    final b = h.withLightness((h.lightness - 0.16).clamp(0.04, 1.0)).withHue((h.hue + 12) % 360).toColor();
    return copyWith(bgA: a.toARGB32(), bgB: b.toARGB32(), bgClear: false);
  }

  WidgetDesign withPreset(WidgetBg b) =>
      copyWith(bgA: b.a, bgB: b.b, bgClear: b == WidgetBg.clear);

  Map<String, Object?> toJson() => {
        'pet': pet.name,
        'layout': layout.name,
        'coat': coat,
        'coatArgb': coatArgb,
        'acc': accessory.name,
        'bgA': bgA,
        'bgB': bgB,
        'bgClear': bgClear,
        'text': textArgb,
        'font': font.name,
        'dot': dotArgb,
        'label': label,
        'idleTitle': idleTitle,
        'idleSub': idleSub,
        'details': details,
      };

  factory WidgetDesign.fromJson(Map<String, Object?> j) => WidgetDesign(
        pet: PetKind.byName(j['pet'] as String?),
        layout: WidgetLayout.byName(j['layout'] as String?),
        coat: (j['coat'] as String?) ?? 'ginger',
        coatArgb: (j['coatArgb'] as num?)?.toInt(),
        accessory: CatAccessory.byName(j['acc'] as String?),
        bgA: (j['bgA'] as num?)?.toInt() ?? WidgetBg.mark.a,
        bgB: (j['bgB'] as num?)?.toInt() ?? WidgetBg.mark.b,
        bgClear: j['bgClear'] == true,
        textArgb: (j['text'] as num?)?.toInt(),
        font: WidgetFont.byName(j['font'] as String?),
        dotArgb: (j['dot'] as num?)?.toInt() ?? DotColor.white.argb,
        label: (j['label'] as String?) ?? defaultLabel,
        idleTitle: (j['idleTitle'] as String?) ?? defaultIdleTitle,
        idleSub: (j['idleSub'] as String?) ?? defaultIdleSub,
        details: j['details'] != false,
      );

  @override
  bool operator ==(Object other) => other is WidgetDesign && jsonEncode(other.toJson()) == jsonEncode(toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}

/// A ready-made look in the gallery.
class WidgetTemplate {
  final String name;
  final WidgetDesign design;
  const WidgetTemplate(this.name, this.design);
}

/// Backgrounds the gallery pairs with the coats; each character starts at its
/// own place in the list, so every character card has its own colour.
const _templateBgs = [
  WidgetBg.mark,
  WidgetBg.sunset,
  WidgetBg.ocean,
  WidgetBg.peach,
  WidgetBg.night,
  WidgetBg.mint,
  WidgetBg.candy,
  WidgetBg.lavender,
  WidgetBg.sky,
  WidgetBg.ember,
  WidgetBg.forest,
  WidgetBg.lemon,
  WidgetBg.rose,
];
const _petBgStart = {
  PetKind.cat: 1,
  PetKind.dog: 8,
  PetKind.cow: 5,
  PetKind.ship: 2,
  PetKind.owl: 4,
  PetKind.robot: 0,
};
const _templateAcc = [
  CatAccessory.headphones,
  CatAccessory.none,
  CatAccessory.bow,
  CatAccessory.glasses,
  CatAccessory.headphones,
  CatAccessory.crown,
  CatAccessory.beanie,
  CatAccessory.wizard,
];

/// The colourful looks of [pet]: one per coat, each on its own background.
List<WidgetTemplate> templatesFor(PetKind pet, {WidgetLayout layout = WidgetLayout.card}) {
  final coats = petCoats(pet);
  final start = _petBgStart[pet] ?? 0;
  return [
    for (var i = 0; i < coats.length; i++)
      WidgetTemplate(
        '${coats[i].label} · ${_templateBgs[(start + i) % _templateBgs.length].label}',
        WidgetDesign(
          pet: pet,
          layout: layout,
          coat: coats[i].name,
          accessory: _templateAcc[i % _templateAcc.length],
          bgA: _templateBgs[(start + i) % _templateBgs.length].a,
          bgB: _templateBgs[(start + i) % _templateBgs.length].b,
          dotArgb: DotColor.values[i % DotColor.values.length].argb,
        ),
      ),
  ];
}

/// The user's widget design (shared by every Mark widget on the home screen).
class HomeWidgetPrefs extends ChangeNotifier {
  HomeWidgetPrefs._();
  static final instance = HomeWidgetPrefs._();

  WidgetDesign design = const WidgetDesign();

  /// Colours picked on the wheel lately (newest first), offered as swatches.
  List<int> recent = const [];
  bool _loaded = false;

  // Shortcuts kept for older callers.
  bool get details => design.details;
  CatAccessory get accessory => design.accessory;
  WidgetFont get font => design.font;

  Future<void> load() async {
    if (_loaded) return;
    final p = await SharedPreferences.getInstance();
    final raw = p.getString('hw.design');
    if (raw != null) {
      try {
        design = WidgetDesign.fromJson((jsonDecode(raw) as Map).cast<String, Object?>());
      } catch (_) {}
    } else if (p.getString('hw.coat') != null || p.getString('hw.bg') != null) {
      // Choices saved before the widget studio.
      final bg = WidgetBg.byName(p.getString('hw.bg'));
      design = WidgetDesign(
        coat: CatCoat.byName(p.getString('hw.coat')).name,
        accessory: CatAccessory.byName(p.getString('hw.acc')),
        font: WidgetFont.byName(p.getString('hw.font')),
        dotArgb: DotColor.byName(p.getString('hw.dot')).argb,
        details: p.getBool('hw.details') ?? true,
      ).withPreset(bg);
    }
    recent = (p.getStringList('hw.recent') ?? const []).map((s) => int.tryParse(s) ?? 0).where((v) => v != 0).toList();
    _loaded = true;
    notifyListeners();
  }

  Future<void> save(WidgetDesign d) async {
    design = d;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setString('hw.design', jsonEncode(d.toJson()));
  }

  /// Older call style: change single choices.
  Future<void> set({bool? details, CatAccessory? accessory, WidgetFont? font}) =>
      save(design.copyWith(details: details, accessory: accessory, font: font));

  Future<void> remember(Color c) async {
    final v = c.toARGB32();
    recent = [v, ...recent.where((r) => r != v)].take(8).toList();
    final p = await SharedPreferences.getInstance();
    await p.setStringList('hw.recent', recent.map((r) => '$r').toList());
  }
}
