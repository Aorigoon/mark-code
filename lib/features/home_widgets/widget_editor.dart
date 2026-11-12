import 'package:flutter/material.dart';
import 'package:termoox/core/widgets/back_icon.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/cat_pet.dart';
import '../../core/widgets/glass.dart' show showSmokedSheet;
import '../../core/widgets/mui_background.dart';
import '../../core/widgets/pet_characters.dart';
import '../../core/widgets/settings_ui.dart' show FrostedBox, GlassCircleButton;
import '../../services/native_bridge.dart';
import 'color_wheel.dart';
import 'widget_prefs.dart';
import 'widget_previews.dart';
import 'widget_sync.dart';

/// Opens the widget studio editor as a full page.
Future<void> openWidgetEditor(BuildContext context, WidgetDesign design, {String? name}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => WidgetEditorPage(initial: design, name: name),
  ),
);

/// Full-page editor: a big live preview, a floating glass colour bar over the
/// widget's top edge, and a floating bottom bar (Background, Character, Text,
/// Style) whose items open sheets. Edits stay a draft until Save or Add to
/// home screen.
class WidgetEditorPage extends StatefulWidget {
  final WidgetDesign initial;
  final String? name;
  const WidgetEditorPage({super.key, required this.initial, this.name});

  @override
  State<WidgetEditorPage> createState() => WidgetEditorPageState();
}

enum StudioTab {
  background('Background', Icons.format_paint_rounded),
  character('Character', Icons.pets_rounded),
  text('Text', Icons.text_fields_rounded),
  style('Style', Icons.dashboard_customize_rounded);

  final String label;
  final IconData icon;
  const StudioTab(this.label, this.icon);
}

class WidgetEditorPageState extends State<WidgetEditorPage> {
  final _prefs = HomeWidgetPrefs.instance;
  late final ValueNotifier<WidgetDesign> draft = ValueNotifier(widget.initial);
  CatMood _mood = CatMood.work;
  StudioTab? _open;

  bool get _dirty => draft.value != _prefs.design;

  @override
  void initState() {
    super.initState();
    draft.addListener(_changed);
    _prefs.load();
  }

  @override
  void dispose() {
    draft.removeListener(_changed);
    draft.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _save({bool quiet = false}) async {
    await _prefs.save(draft.value);
    if (!mounted || quiet) return;
    setState(() {});
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Saved. Your home screen widgets update now.')));
  }

  Future<void> _add() async {
    await _save(quiet: true);
    await WidgetSync.instance.push(force: true);
    final ok = await NativeBridge.pinWidget(draft.value.layout.name);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Pick a spot on your home screen to place it.'
              : 'Long-press your home screen, tap Widgets, then pick Mark ${draft.value.layout.label}.',
        ),
      ),
    );
  }

  /// Done: keep the changes and close. Back asks Save / Discard instead.
  Future<void> _done() async {
    if (_dirty) await _save(quiet: true);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _leave() async {
    final r = await showSmokedSheet<String>(
      context,
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 14),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Save your changes?',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
            const SizedBox(height: 6),
            Text('Your home screen widgets will switch to this look.',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: AppColors.textSecondary)),
            const SizedBox(height: 16),
            _PrimaryButton(label: 'Save', icon: Icons.check_rounded, onTap: () => Navigator.pop(ctx, 'save')),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'discard'),
              child: Text('Discard', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.danger)),
            ),
          ]),
        ),
      ),
    );
    if (!mounted || r == null) return;
    if (r == 'save') await _save(quiet: true);
    draft.value = _prefs.design;
    if (mounted) Navigator.of(context).pop();
  }

  /// Opens the sheet of [tab] (public for screenshots).
  Future<void> openTab(StudioTab tab) async {
    setState(() => _open = tab);
    final h = MediaQuery.sizeOf(context).height;
    await showSmokedSheet<void>(
      context,
      constraints: BoxConstraints(maxHeight: h * 0.88),
      builder: (_) => switch (tab) {
        StudioTab.background => BackgroundSheet(draft: draft),
        StudioTab.character => CharacterSheet(draft: draft),
        StudioTab.text => TextSheet(draft: draft),
        StudioTab.style => StyleSheet(draft: draft),
      },
    );
    if (mounted) setState(() => _open = null);
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final d = draft.value;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: MuiBackground(
          child: Stack(
            children: [
              Positioned.fill(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16, mq.padding.top + 60, 16, mq.padding.bottom + 104),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        widget.name ?? '${d.pet.label} widget',
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
                      ),
                      const SizedBox(height: 12),
                      Expanded(
                        child: _Stage(design: d, mood: _mood),
                      ),
                      const SizedBox(height: 16),
                      _MoodBar(mood: _mood, onChanged: (m) => setState(() => _mood = m)),
                      const SizedBox(height: 14),
                      _PrimaryButton(label: 'Add to home screen', icon: Icons.add_to_home_screen_rounded, onTap: _add),
                    ],
                  ),
                ),
              ),
              // Header: back, title, save.
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(12, mq.padding.top + 6, 12, 8),
                  child: SizedBox(
                    height: 42,
                    child: Row(
                      children: [
                        GlassCircleButton(
                          tooltip: 'Back',
                          onTap: () => Navigator.maybePop(context),
                          child: MarkBackIcon(size: 23, color: AppColors.textPrimary),
                        ),
                        Expanded(
                          child: Text(
                            'Widget studio',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                          ),
                        ),
                        AnimatedOpacity(
                          duration: const Duration(milliseconds: 200),
                          opacity: 1,
                          child: FrostedBox(
                            radius: 21,
                            child: Material(
                              type: MaterialType.transparency,
                              child: InkWell(
                                customBorder: const StadiumBorder(),
                                onTap: _done,
                                child: SizedBox(
                                  height: 42,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 16),
                                    child: Center(
                                      child: Text(
                                        'Done',
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.textPrimary,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 16,
                right: 16,
                bottom: mq.padding.bottom + 14,
                child: _StudioNav(active: _open, onTap: openTab),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The preview on a home-screen stage (wallpaper + a few app icons), with
/// the floating glass colour bar over the widget's top edge.
class _Stage extends StatelessWidget {
  final WidgetDesign design;
  final CatMood mood;
  const _Stage({required this.design, required this.mood});

  @override
  Widget build(BuildContext context) {
    Widget preview = WidgetPreview(design: design, mood: mood);
    if (design.layout == WidgetLayout.mini) {
      preview = Transform.scale(scale: 1.2, child: preview);
    }
    // Only the widget card itself, scaled down to fit so it never overflows.
    return LayoutBuilder(
      builder: (context, box) => Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: box.maxWidth,
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: design.layout == WidgetLayout.mini ? 24 : 8),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 260),
                child: KeyedSubtree(
                  key: ValueKey(design.layout),
                  child: Center(child: preview),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const _rainbow = SweepGradient(
  colors: [
    Color(0xFFFF5C5C),
    Color(0xFFFFC94D),
    Color(0xFF4ADE80),
    Color(0xFF59C3FF),
    Color(0xFF8C7BFF),
    Color(0xFFFF5CC8),
    Color(0xFFFF5C5C),
  ],
);

class _MoodBar extends StatelessWidget {
  final CatMood mood;
  final ValueChanged<CatMood> onChanged;
  const _MoodBar({required this.mood, required this.onChanged});

  @override
  Widget build(BuildContext context) => Center(
    child: FrostedBox(
      radius: 22,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final m in CatMood.values)
              GestureDetector(
                onTap: () => onChanged(m),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 13),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: m == mood ? AppColors.accent : Colors.transparent,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Text(
                    moodLabel(m),
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: m == mood ? AppColors.onAccent : AppColors.textPrimary,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Floating glass bottom navigation of the studio.
class _StudioNav extends StatelessWidget {
  final StudioTab? active;
  final ValueChanged<StudioTab> onTap;
  const _StudioNav({required this.active, required this.onTap});

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(32),
      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.16), blurRadius: 22, spreadRadius: -6)],
    ),
    child: FrostedBox(
      radius: 32,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Row(
          children: [
            for (final t in StudioTab.values)
              Expanded(
                child: _NavItem(tab: t, active: t == active, onTap: () => onTap(t)),
              ),
          ],
        ),
      ),
    ),
  );
}

/// One studio tab: same width as the others, shrinks a little while pressed.
class _NavItem extends StatefulWidget {
  final StudioTab tab;
  final bool active;
  final VoidCallback onTap;
  const _NavItem({required this.tab, required this.active, required this.onTap});
  @override
  State<_NavItem> createState() => _NavItemState();
}

class _NavItemState extends State<_NavItem> {
  bool _down = false;
  void _set(bool v) => setState(() => _down = v);

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTapDown: (_) => _set(true),
    onTapUp: (_) => _set(false),
    onTapCancel: () => _set(false),
    onTap: widget.onTap,
    child: AnimatedScale(
      scale: _down ? 0.9 : 1,
      duration: const Duration(milliseconds: 120),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        height: 54,
        margin: const EdgeInsets.symmetric(horizontal: 2),
        decoration: BoxDecoration(
          color: _down ? AppColors.ink.withValues(alpha: 0.10) : Colors.transparent,
          borderRadius: BorderRadius.circular(26),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(widget.tab.icon, size: 22, color: AppColors.textPrimary),
            const SizedBox(height: 4),
            Text(
              widget.tab.label,
              maxLines: 1,
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
            ),
          ],
        ),
      ),
    ),
  );
}

class _PrimaryButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  const _PrimaryButton({required this.label, required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) => FrostedBox(
    radius: 27,
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: SizedBox(
          height: 54,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 21, color: AppColors.textPrimary),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

// ===================================================================== sheets

/// Sheet scaffold: title row and scrollable content.
class _StudioSheet extends StatelessWidget {
  final String title;
  final IconData icon;
  final List<Widget> children;
  const _StudioSheet({required this.title, required this.icon, required this.children});

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 14, 8),
          child: Row(
            children: [
              Icon(icon, size: 20, color: AppColors.textPrimary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                ),
              ),
            ],
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
          ),
        ),
      ],
    ),
  );
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 12, 4, 10),
    child: Text(
      text,
      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
    ),
  );
}

List<Color> _wheelSwatches(List<Color> defaults) {
  final recent = HomeWidgetPrefs.instance.recent.map((v) => Color(v)).toList();
  return [...recent, ...defaults.where((d) => !recent.contains(d))].take(4).toList();
}

/// Rainbow circle that opens the custom colour wheel.
class _CustomDot extends StatelessWidget {
  final bool selected;
  final VoidCallback onTap;
  const _CustomDot({required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      width: 44,
      height: 44,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: selected ? AppColors.ink : Colors.transparent, width: 2),
      ),
      child: const DecoratedBox(
        decoration: BoxDecoration(shape: BoxShape.circle, gradient: _rainbow),
        child: Icon(Icons.colorize_rounded, size: 18, color: Colors.white),
      ),
    ),
  );
}

class _ColorDot extends StatelessWidget {
  final Color color;
  final bool selected;
  final VoidCallback onTap;
  final Widget? child;
  const _ColorDot({required this.color, required this.selected, required this.onTap, this.child});

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: 44,
      height: 44,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: selected ? AppColors.ink : Colors.transparent, width: 2),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          border: Border.all(color: AppColors.ink.withValues(alpha: 0.14)),
        ),
        child: child,
      ),
    ),
  );
}

/// Background: preset gradients, then any colour on the wheel. For the dot
/// matrix (always a black panel) it picks the LED colour instead.
class BackgroundSheet extends StatelessWidget {
  final ValueNotifier<WidgetDesign> draft;
  const BackgroundSheet({super.key, required this.draft});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<WidgetDesign>(
    valueListenable: draft,
    builder: (context, d, _) {
      if (d.layout == WidgetLayout.dot) {
        return _StudioSheet(
          title: 'LED colour',
          icon: Icons.blur_on_rounded,
          children: [
            _Label('Presets'),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final c in DotColor.values)
                  _ColorDot(
                    color: Colors.black,
                    selected: c.argb == d.dotArgb,
                    onTap: () => draft.value = d.copyWith(dotArgb: c.argb),
                    child: Center(
                      child: Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(shape: BoxShape.circle, color: Color(c.argb)),
                      ),
                    ),
                  ),
              ],
            ),
            _Label('Custom'),
            ColorWheelCard(
              value: Color(d.dotArgb),
              swatches: _wheelSwatches(const [
                Color(0xFFFF5C5C),
                Color(0xFFFFC94D),
                Color(0xFF5CFF8F),
                Color(0xFF55E6FF),
              ]),
              onChanged: (c) => draft.value = draft.value.copyWith(dotArgb: c.toARGB32()),
              onDone: HomeWidgetPrefs.instance.remember,
            ),
          ],
        );
      }
      final preset = d.bgPreset;
      return _StudioSheet(
        title: 'Background',
        icon: Icons.format_paint_rounded,
        children: [
          _Label('Presets'),
          SizedBox(
            height: 86,
            child: ListView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              children: [
                for (final b in WidgetBg.values)
                  _BgTile(bg: b, selected: b == preset, onTap: () => draft.value = d.withPreset(b)),
              ],
            ),
          ),
          _Label('Custom colour'),
          ColorWheelCard(
            value: Color.lerp(d.colorA, d.colorB, 0.4)!,
            swatches: _wheelSwatches(const [
              Color(0xFFFF6B6B),
              Color(0xFFFFB547),
              Color(0xFF34D399),
              Color(0xFF6C8CFF),
            ]),
            onChanged: (c) => draft.value = draft.value.withBgColor(c),
            onDone: HomeWidgetPrefs.instance.remember,
          ),
        ],
      );
    },
  );
}

class _BgTile extends StatelessWidget {
  final WidgetBg bg;
  final bool selected;
  final VoidCallback onTap;
  const _BgTile({required this.bg, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.only(right: 10),
      child: Column(
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 60,
            height: 60,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: selected ? AppColors.ink : Colors.transparent, width: 2),
            ),
            child: DecoratedBox(
              decoration: bg == WidgetBg.clear
                  ? BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.ink.withValues(alpha: 0.35)),
                    )
                  : BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(bg.a), Color(bg.b)],
                      ),
                      border: Border.all(color: AppColors.ink.withValues(alpha: 0.1)),
                    ),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            bg.label,
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
          ),
        ],
      ),
    ),
  );
}

/// Character: who it is, its coat (named or any colour) and what it wears.
class CharacterSheet extends StatefulWidget {
  final ValueNotifier<WidgetDesign> draft;
  const CharacterSheet({super.key, required this.draft});

  @override
  State<CharacterSheet> createState() => _CharacterSheetState();
}

class _CharacterSheetState extends State<CharacterSheet> {
  late bool _wheel = widget.draft.value.coatArgb != null;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<WidgetDesign>(
    valueListenable: widget.draft,
    builder: (context, d, _) {
      final draft = widget.draft;
      final coats = petCoats(d.pet);
      return _StudioSheet(
        title: 'Character',
        icon: Icons.pets_rounded,
        children: [
          _Label('Who'),
          SizedBox(
            height: 92,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final k in PetKind.values)
                  _PickTile(
                    selected: k == d.pet,
                    label: k.label,
                    onTap: () {
                      if (k == d.pet) return;
                      draft.value = d.copyWith(pet: k, coat: petCoats(k).first.name, clearCoatArgb: true);
                      setState(() => _wheel = false);
                    },
                    child: PetView(kind: k, mood: CatMood.done, accessory: d.accessory, size: 56, animate: false),
                  ),
              ],
            ),
          ),
          _Label('Coat'),
          Wrap(
            spacing: 4,
            runSpacing: 6,
            children: [
              for (final c in coats)
                _ColorDot(
                  color: c.colors.fur,
                  selected: d.coatArgb == null && c.name == d.coat,
                  onTap: () {
                    draft.value = d.copyWith(coat: c.name, clearCoatArgb: true);
                    setState(() => _wheel = false);
                  },
                  child: Align(
                    alignment: const Alignment(0.55, 0.55),
                    child: Container(
                      width: 13,
                      height: 13,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: c.colors.shade,
                        border: Border.all(color: Colors.white.withValues(alpha: 0.7), width: 1.2),
                      ),
                    ),
                  ),
                ),
              _CustomDot(selected: _wheel || d.coatArgb != null, onTap: () => setState(() => _wheel = !_wheel)),
            ],
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            alignment: Alignment.topCenter,
            child: _wheel
                ? Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: ColorWheelCard(
                      wheelSize: 200,
                      value: d.petColors.fur,
                      swatches: _wheelSwatches(const [
                        Color(0xFFF4A259),
                        Color(0xFF8FB4FF),
                        Color(0xFFFF8FB1),
                        Color(0xFF9EE6B8),
                      ]),
                      onChanged: (c) => draft.value = draft.value.copyWith(coatArgb: c.toARGB32()),
                      onDone: HomeWidgetPrefs.instance.remember,
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
          _Label('Wears'),
          SizedBox(
            height: 92,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final a in CatAccessory.values)
                  _PickTile(
                    selected: a == d.accessory,
                    label: a.label,
                    onTap: () => draft.value = d.copyWith(accessory: a),
                    child: PetView(
                      kind: d.pet,
                      mood: CatMood.done,
                      coat: d.coat,
                      custom: d.customColors,
                      accessory: a,
                      size: 56,
                      animate: false,
                    ),
                  ),
              ],
            ),
          ),
        ],
      );
    },
  );
}

class _PickTile extends StatelessWidget {
  final bool selected;
  final String label;
  final VoidCallback onTap;
  final Widget child;
  const _PickTile({required this.selected, required this.label, required this.onTap, required this.child});

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: 82,
      margin: const EdgeInsets.only(right: 8),
      decoration: BoxDecoration(
        color: studioCardColor(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: selected ? AppColors.ink : Colors.transparent, width: 2),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          child,
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
          ),
        ],
      ),
    ),
  );
}

/// Text: the words on the widget, the font and the text colour.
class TextSheet extends StatefulWidget {
  final ValueNotifier<WidgetDesign> draft;
  const TextSheet({super.key, required this.draft});

  @override
  State<TextSheet> createState() => _TextSheetState();
}

class _TextSheetState extends State<TextSheet> {
  late final _label = TextEditingController(text: widget.draft.value.label);
  late final _title = TextEditingController(text: widget.draft.value.idleTitle);
  late final _sub = TextEditingController(text: widget.draft.value.idleSub);
  late bool _wheel = widget.draft.value.textArgb != null && !_presets.contains(widget.draft.value.textArgb);

  static const _presets = [0xFFFFFFFF, 0xFF141416, 0xFFFFF4D6, 0xFFFFD166, 0xFF9BF6C4, 0xFFFFB3D1, 0xFFA0D8FF];

  @override
  void dispose() {
    _label.dispose();
    _title.dispose();
    _sub.dispose();
    super.dispose();
  }

  /// One row of the words card: label on the left, the text on the right.
  Widget _field(String label, TextEditingController c, int max, ValueChanged<String> on, {String? hint}) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Row(
      children: [
        SizedBox(
          width: 92,
          child: Text(
            label,
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
          ),
        ),
        Expanded(
          child: TextField(
            controller: c,
            maxLength: max,
            onChanged: on,
            textAlign: TextAlign.right,
            style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
            decoration: InputDecoration(
              hintText: hint,
              counterText: '',
              isDense: true,
              filled: false,
              hintStyle: TextStyle(color: AppColors.textTertiary),
              contentPadding: const EdgeInsets.symmetric(vertical: 17),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
            ),
          ),
        ),
        const SizedBox(width: 6),
        Icon(Icons.edit_rounded, size: 15, color: AppColors.textTertiary),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<WidgetDesign>(
    valueListenable: widget.draft,
    builder: (context, d, _) {
      final draft = widget.draft;
      return _StudioSheet(
        title: 'Text',
        icon: Icons.text_fields_rounded,
        children: [
          _Label('Words'),
          Container(
            decoration: BoxDecoration(color: studioCardColor(context), borderRadius: BorderRadius.circular(22)),
            child: Column(
              children: [
                _field('Header', _label, 14, (v) => draft.value = draft.value.copyWith(label: v), hint: 'MARK'),
                Divider(height: 0.6, indent: 16, endIndent: 16, color: AppColors.ink.withValues(alpha: 0.08)),
                _field(
                  'Resting',
                  _title,
                  24,
                  (v) => draft.value = draft.value.copyWith(idleTitle: v),
                  hint: WidgetDesign.defaultIdleTitle,
                ),
                Divider(height: 0.6, indent: 16, endIndent: 16, color: AppColors.ink.withValues(alpha: 0.08)),
                _field(
                  'Tap hint',
                  _sub,
                  40,
                  (v) => draft.value = draft.value.copyWith(idleSub: v),
                  hint: WidgetDesign.defaultIdleSub,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 2),
            child: Text(
              'Shown while Mark rests. While it works, the widget shows the chat it is on.',
              style: TextStyle(fontSize: 12.5, height: 1.35, color: AppColors.textTertiary),
            ),
          ),
          _Label('Font'),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final f in WidgetFont.values)
                  GestureDetector(
                    onTap: () => draft.value = d.copyWith(font: f),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      margin: const EdgeInsets.only(right: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: f == d.font ? AppColors.accent : studioCardColor(context),
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: Text(
                        f.label,
                        style: TextStyle(
                          fontFamily: widgetFontFamily(f),
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: f == d.font ? AppColors.onAccent : AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          _Label('Text colour'),
          Wrap(
            spacing: 4,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              GestureDetector(
                onTap: () {
                  draft.value = d.copyWith(clearTextArgb: true);
                  setState(() => _wheel = false);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  height: 38,
                  margin: const EdgeInsets.only(right: 4, top: 3),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  decoration: BoxDecoration(
                    color: d.textArgb == null ? AppColors.accent : studioCardColor(context),
                    borderRadius: BorderRadius.circular(19),
                  ),
                  child: Text(
                    'Auto',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: d.textArgb == null ? AppColors.onAccent : AppColors.textPrimary,
                    ),
                  ),
                ),
              ),
              for (final c in _presets)
                _ColorDot(
                  color: Color(c),
                  selected: d.textArgb == c,
                  onTap: () {
                    draft.value = d.copyWith(textArgb: c);
                    setState(() => _wheel = false);
                  },
                  child: Center(
                    child: Text(
                      'A',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: Color(c).computeLuminance() > 0.5 ? const Color(0xFF141416) : Colors.white,
                      ),
                    ),
                  ),
                ),
              _CustomDot(selected: _wheel, onTap: () => setState(() => _wheel = !_wheel)),
            ],
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            alignment: Alignment.topCenter,
            child: _wheel
                ? Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: ColorWheelCard(
                      wheelSize: 200,
                      value: d.textColor,
                      swatches: _wheelSwatches(const [
                        Color(0xFFFFFFFF),
                        Color(0xFFFFD166),
                        Color(0xFF9BF6C4),
                        Color(0xFFFFB3D1),
                      ]),
                      onChanged: (c) => draft.value = draft.value.copyWith(textArgb: c.toARGB32()),
                      onDone: HomeWidgetPrefs.instance.remember,
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
          const SizedBox(height: 12),
          Material(
            color: studioCardColor(context),
            borderRadius: BorderRadius.circular(20),
            clipBehavior: Clip.antiAlias,
            child: SwitchListTile(
              value: d.details,
              onChanged: (v) => draft.value = d.copyWith(details: v),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              title: Text(
                'Show chat details',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
              ),
              subtitle: Text(
                'Chat title and the last line Mark wrote',
                style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
              ),
            ),
          ),
        ],
      );
    },
  );
}

/// Style: which widget (card, mini, dot matrix).
class StyleSheet extends StatelessWidget {
  final ValueNotifier<WidgetDesign> draft;
  const StyleSheet({super.key, required this.draft});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<WidgetDesign>(
    valueListenable: draft,
    builder: (context, d, _) => _StudioSheet(
      title: 'Style',
      icon: Icons.dashboard_customize_rounded,
      children: [
        _Label('Layout'),
        for (final l in WidgetLayout.values)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: GestureDetector(
              onTap: () => draft.value = d.copyWith(layout: l),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: studioCardColor(context),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: l == d.layout ? AppColors.ink : Colors.transparent, width: 2),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 112,
                      height: 62,
                      child: ScaledWidgetPreview(
                        design: d.copyWith(layout: l),
                        mood: CatMood.done,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l.label,
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                          ),
                          const SizedBox(height: 3),
                          Text(l.hint, style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                        ],
                      ),
                    ),
                    if (l == d.layout) Icon(Icons.check_circle_rounded, color: AppColors.textPrimary),
                  ],
                ),
              ),
            ),
          ),
        if (d.layout == WidgetLayout.dot) ...[
          _Label('LED colour'),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final c in DotColor.values)
                _ColorDot(
                  color: Colors.black,
                  selected: c.argb == d.dotArgb,
                  onTap: () => draft.value = d.copyWith(dotArgb: c.argb),
                  child: Center(
                    child: Container(
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: Color(c.argb)),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    ),
  );
}
