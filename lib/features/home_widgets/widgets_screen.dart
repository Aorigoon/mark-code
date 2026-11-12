import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/cat_pet.dart';
import '../../core/widgets/pet_characters.dart';
import '../../core/widgets/settings_ui.dart';
import '../../services/native_bridge.dart';
import 'widget_editor.dart';
import 'widget_prefs.dart';
import 'widget_previews.dart';

export 'widget_previews.dart' show widgetFontFamily;

/// Settings > Widgets: the widget studio's template gallery. Your widget on
/// top, then the characters (each wearing headphones), then the three
/// layouts. A character opens its colourful looks; a look opens the editor.
class WidgetsScreen extends StatefulWidget {
  const WidgetsScreen({super.key});

  @override
  State<WidgetsScreen> createState() => _WidgetsScreenState();
}

/// Each character's card mood in the gallery, so the grid feels alive.
const _galleryMood = {
  PetKind.cat: CatMood.work,
  PetKind.dog: CatMood.done,
  PetKind.cow: CatMood.sleep,
  PetKind.ship: CatMood.work,
  PetKind.owl: CatMood.ask,
  PetKind.robot: CatMood.work,
};

class _WidgetsScreenState extends State<WidgetsScreen> {
  final _prefs = HomeWidgetPrefs.instance;
  int _placed = 0;

  @override
  void initState() {
    super.initState();
    _prefs.addListener(_changed);
    _prefs.load();
    _count();
  }

  @override
  void dispose() {
    _prefs.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _count() async {
    final n = await NativeBridge.widgetCount();
    if (mounted) setState(() => _placed = n);
  }

  Future<void> _edit(WidgetDesign d, {String? name}) async {
    await openWidgetEditor(context, d, name: name);
    _count();
  }

  @override
  Widget build(BuildContext context) {
    final d = _prefs.design;
    return MuiPage(
      title: 'Widgets',
      subtitle: 'Pick a character, then make it yours',
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: _YourWidget(design: d, placed: _placed, onEdit: () => _edit(d, name: 'Your widget')),
        ),
        const _Section('Characters', trailing: Icons.headphones_rounded),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 0.82,
            children: [
              for (final k in PetKind.values)
                CharacterCard(
                  kind: k,
                  mood: _galleryMood[k]!,
                  onTap: () => Navigator.of(context)
                      .push(MaterialPageRoute<void>(builder: (_) => CharacterTemplatesPage(kind: k))),
                ),
            ],
          ),
        ),
        const _Section('Layouts'),
        SizedBox(
          height: 150,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              for (final l in WidgetLayout.values)
                _LayoutCard(
                  design: d.copyWith(layout: l),
                  selected: l == d.layout,
                  onTap: () => _edit(d.copyWith(layout: l), name: '${l.label} · ${d.pet.label}'),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 18, 28, 24),
          child: Text(
            'Tap the widget to open the chat it shows. Resting? A tap starts a new chat.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, height: 1.4, color: AppColors.textSecondary),
          ),
        ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  final String text;
  final IconData? trailing;
  const _Section(this.text, {this.trailing});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(22, 26, 22, 12),
        child: Row(children: [
          Text(text, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            Icon(trailing, size: 18, color: AppColors.textSecondary),
          ],
        ]),
      );
}

/// The widget as it is now, with Customize.
class _YourWidget extends StatelessWidget {
  final WidgetDesign design;
  final int placed;
  final VoidCallback onEdit;
  const _YourWidget({required this.design, required this.placed, required this.onEdit});

  @override
  Widget build(BuildContext context) => GlassCard(
        radius: 30,
        onTap: onEdit,
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            height: design.layout == WidgetLayout.mini ? 150 : 172,
            child: ScaledWidgetPreview(design: design, mood: CatMood.work, animate: true),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Your widget',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                const SizedBox(height: 2),
                Text(
                  placed > 0
                      ? 'On your home screen: $placed · updates right away'
                      : '${design.pet.label} · ${design.layout.label}',
                  style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                ),
              ]),
            ),
            Container(
              height: 38,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(19)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.tune_rounded, size: 17, color: AppColors.onAccent),
                const SizedBox(width: 6),
                Text('Customize',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.onAccent)),
              ]),
            ),
          ]),
        ]),
      );
}

/// A character in the gallery: on its first look's colours, wearing
/// headphones, with a headphones badge on top.
class CharacterCard extends StatelessWidget {
  final PetKind kind;
  final CatMood mood;
  final VoidCallback onTap;
  final bool animate;
  const CharacterCard({super.key, required this.kind, required this.mood, required this.onTap, this.animate = true});

  @override
  Widget build(BuildContext context) {
    final t = templatesFor(kind).first.design;
    final n = petCoats(kind).length;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [t.colorA, t.colorB]),
          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          boxShadow: [BoxShadow(color: t.colorB.withValues(alpha: 0.18), blurRadius: 20, spreadRadius: -4)],
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(children: [
          // Soft light in the corner.
          Positioned(
            right: -30,
            bottom: -40,
            child: Container(
              width: 140,
              height: 140,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [Colors.white.withValues(alpha: 0.28), Colors.white.withValues(alpha: 0)]),
              ),
            ),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: Center(
                child: LayoutBuilder(
                  builder: (_, box) => PetView(
                    kind: kind,
                    mood: mood,
                    coat: t.coat,
                    accessory: CatAccessory.headphones,
                    size: box.biggest.shortestSide.clamp(60.0, 150.0),
                    animate: animate,
                    fps: 24,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(kind.label,
                        style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: t.textColor,
                            shadows: const [Shadow(color: Color(0x33000000), blurRadius: 6)])),
                    Text('$n looks',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: t.textColor.withValues(alpha: 0.75))),
                  ]),
                ),
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: 0.22)),
                  child: Icon(Icons.arrow_forward_rounded, size: 17, color: t.textColor),
                ),
              ]),
            ),
          ]),
          // Headphones badge (top left: speech bubbles live top right).
          Positioned(
            top: 10,
            left: 10,
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.24),
                border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
              ),
              child: const Icon(Icons.headphones_rounded, size: 18, color: Colors.white),
            ),
          ),
        ]),
      ),
    );
  }
}

class _LayoutCard extends StatelessWidget {
  final WidgetDesign design;
  final bool selected;
  final VoidCallback onTap;
  const _LayoutCard({required this.design, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 12),
        child: SizedBox(
          width: 190,
          child: GlassCard(
            radius: 24,
            onTap: onTap,
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: Center(child: ScaledWidgetPreview(design: design, mood: CatMood.done))),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: Text(design.layout.label,
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                ),
                if (selected) Icon(Icons.check_circle_rounded, size: 18, color: AppColors.textPrimary),
              ]),
            ]),
          ),
        ),
      );
}

/// A character's colourful looks, in the chosen layout.
class CharacterTemplatesPage extends StatefulWidget {
  final PetKind kind;
  final WidgetLayout layout;
  const CharacterTemplatesPage({super.key, required this.kind, this.layout = WidgetLayout.card});

  @override
  State<CharacterTemplatesPage> createState() => _CharacterTemplatesPageState();
}

class _CharacterTemplatesPageState extends State<CharacterTemplatesPage> {
  late WidgetLayout _layout = widget.layout;

  @override
  Widget build(BuildContext context) {
    final k = widget.kind;
    final list = templatesFor(k, layout: _layout);
    final hero = list.first.design;
    return MuiPage(
      title: k.label,
      subtitle: '${k.tagline} · ${list.length} looks, every colour can change',
      children: [
        // Hero: the character, alive, with headphones on.
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Container(
            height: 170,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(30),
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [hero.colorA, hero.colorB]),
            ),
            child: Row(children: [
              const SizedBox(width: 6),
              PetView(kind: k, mood: CatMood.done, coat: hero.coat, accessory: CatAccessory.headphones, size: 158),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 18),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Icon(Icons.headphones_rounded, size: 16, color: hero.textColor.withValues(alpha: 0.8)),
                      const SizedBox(width: 6),
                      Text('NOW PLAYING',
                          style: TextStyle(
                              fontSize: 10.5,
                              letterSpacing: 1.4,
                              fontWeight: FontWeight.w800,
                              color: hero.textColor.withValues(alpha: 0.75))),
                    ]),
                    const SizedBox(height: 6),
                    Text(k.label,
                        style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: hero.textColor)),
                    Text('Sleeps, works, asks and dances with Mark.',
                        style: TextStyle(fontSize: 12.5, height: 1.35, color: hero.textColor.withValues(alpha: 0.8))),
                  ]),
                ),
              ),
            ]),
          ),
        ),
        const SizedBox(height: 16),
        Center(
          child: FrostedBox(
            radius: 22,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                for (final l in WidgetLayout.values)
                  GestureDetector(
                    onTap: () => setState(() => _layout = l),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: l == _layout ? AppColors.accent : Colors.transparent,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Text(l.label,
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: l == _layout ? AppColors.onAccent : AppColors.textPrimary)),
                    ),
                  ),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: list.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 14,
              crossAxisSpacing: 12,
              childAspectRatio: _layout == WidgetLayout.mini ? 0.86 : 1.28,
            ),
            itemBuilder: (_, i) => _TemplateTile(
              template: list[i],
              onTap: () => openWidgetEditor(context, list[i].design, name: list[i].name),
            ),
          ),
        ),
      ],
    );
  }
}

class _TemplateTile extends StatelessWidget {
  final WidgetTemplate template;
  final VoidCallback onTap;
  const _TemplateTile({required this.template, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: Center(
              child: ScaledWidgetPreview(design: template.design, mood: CatMood.done, animate: false),
            ),
          ),
          const SizedBox(height: 6),
          Text(template.name,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
        ]),
      );
}
