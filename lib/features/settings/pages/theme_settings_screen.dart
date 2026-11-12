import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/ui_style.dart';
import '../../../core/widgets/animated_mascot/companion.dart';
import '../../../core/widgets/animated_mascot/mascot.dart' show MascotState;
import '../../../core/widgets/settings_ui.dart';
import '../../../core/widgets/sheet_ui.dart';

/// Settings > Theme settings: a live preview on top, then the companion
/// character (which one, where it sits), the message box and the bottom
/// sheet styles as picture tiles. Saved at once and applied live.
class ThemeSettingsScreen extends StatelessWidget {
  const ThemeSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final style = UiStyle.instance;
    final comp = CompanionPrefs.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([style, comp]),
      builder: (context, _) => MuiPage(
        title: 'Theme settings',
        subtitle: 'Your companion, the message box and bottom sheets.',
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          const _Hero(),
          const SizedBox(height: 22),
          const SheetLabel('Character'),
          SizedBox(
            height: 132,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              itemCount: Companion.values.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, i) {
                final c = Companion.values[i];
                return _CharacterTile(character: c, selected: comp.character == c, onTap: () => comp.setCharacter(c));
              },
            ),
          ),
          if (comp.character != Companion.none) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 12, 6, 0),
              child: Text(
                'It walks along the message box by itself. Drag it anywhere in a chat to leave it there, drop it on the message box to send it walking again. Tap it to say hello.',
                style: TextStyle(fontSize: 13, color: AppColors.textTertiary),
              ),
            ),
          ],
          const SizedBox(height: 22),
          const SheetLabel('Message box'),
          Row(
            children: [
              Expanded(
                child: _StyleTile(
                  label: 'Dark',
                  caption: 'Solid card',
                  selected: style.composer == ComposerStyle.dark,
                  onTap: () => style.setComposer(ComposerStyle.dark),
                  preview: _MiniComposer(glass: false),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _StyleTile(
                  label: 'Glass',
                  caption: 'Frosted, see-through',
                  selected: style.composer == ComposerStyle.glass,
                  onTap: () => style.setComposer(ComposerStyle.glass),
                  preview: _MiniComposer(glass: true),
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          const SheetLabel('Bottom sheets'),
          Row(
            children: [
              Expanded(
                child: _StyleTile(
                  label: 'Smoked',
                  caption: 'Dark smoked glass',
                  selected: style.sheet == SheetStyle.smoked,
                  onTap: () => style.setSheet(SheetStyle.smoked),
                  preview: _MiniSheet(light: false),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _StyleTile(
                  label: 'Glass',
                  caption: 'Light frosted glass',
                  selected: style.sheet == SheetStyle.glass,
                  onTap: () => style.setSheet(SheetStyle.glass),
                  preview: _MiniSheet(light: true),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 50,
            child: OutlinedButton.icon(
              key: const ValueKey('preview-sheet'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.textPrimary,
                side: BorderSide(color: AppColors.ink.withValues(alpha: 0.16)),
                shape: const StadiumBorder(),
              ),
              onPressed: () => showThemePreviewSheet(context),
              icon: const Icon(Icons.visibility_outlined, size: 19),
              label: const Text('Preview a bottom sheet', style: TextStyle(fontWeight: FontWeight.w600)),
            ),
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }
}

/// Live preview: the message box in the chosen style with the companion on
/// it, cycling through its moods.
class _Hero extends StatefulWidget {
  const _Hero();
  @override
  State<_Hero> createState() => _HeroState();
}

class _HeroState extends State<_Hero> with SingleTickerProviderStateMixin {
  late final AnimationController _walk = AnimationController(vsync: this, duration: const Duration(seconds: 12))
    ..repeat();
  static const _moods = [MascotState.idle, MascotState.thinking, MascotState.typing, MascotState.success];
  int _i = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 2800), (_) {
      if (!mounted) return;
      setState(() => _i = (_i + 1) % _moods.length);
      // Stops to think or celebrate, walks while idle or writing.
      final m = _moods[_i];
      if (m == MascotState.idle || m == MascotState.typing) {
        _walk.repeat();
      } else {
        _walk.stop();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _walk.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final comp = CompanionPrefs.instance;
    final mood = _moods[_i];
    return Container(
      height: 210,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1B1F3B), Color(0xFF2B1D3F), Color(0xFF0E1A2B)],
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(
            top: 18,
            left: 20,
            right: 20,
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Text(
                    'Preview',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white),
                  ),
                ),
                const Spacer(),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: Text(
                    comp.character == Companion.none ? '' : CompanionActivity.label(mood),
                    key: ValueKey(mood),
                    style: TextStyle(fontSize: 13, color: Colors.white.withValues(alpha: 0.75)),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: 18,
            right: 18,
            bottom: 22,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (comp.character != Companion.none)
                  SizedBox(
                    height: 44,
                    child: AnimatedBuilder(
                      animation: _walk,
                      builder: (context, _) {
                        // Walks to one end and back (triangle wave).
                        final v = _walk.value;
                        final pos = v < 0.5 ? v * 2 : 2 - v * 2;
                        final walking = _walk.isAnimating;
                        return Align(
                          alignment: Alignment(pos * 2 - 1, 1),
                          child: Transform.translate(
                            offset: const Offset(0, 10),
                            child: CompanionView(
                              character: comp.character,
                              mood: mood,
                              size: 54,
                              walking: walking,
                              facing: v < 0.5 ? 1 : -1,
                              step: (v * 14) % 1,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                _MiniComposer(glass: UiStyle.instance.glassComposer, big: true),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CharacterTile extends StatelessWidget {
  final Companion character;
  final bool selected;
  final VoidCallback onTap;
  const _CharacterTile({required this.character, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: 100,
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: selected ? AppColors.textPrimary : AppColors.ink.withValues(alpha: 0.06),
          width: selected ? 2 : 1,
        ),
      ),
      child: Column(
        children: [
          SizedBox(
            height: 56,
            child: character == Companion.none
                ? Icon(Icons.block_rounded, size: 30, color: AppColors.textTertiary)
                : IgnorePointer(child: CompanionView(character: character, size: 56, greet: false)),
          ),
          const Spacer(),
          Text(
            character.label,
            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
          ),
          Text(
            character.blurb,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.5, color: AppColors.textTertiary),
          ),
        ],
      ),
    ),
  );
}

class _Segmented<T> extends StatelessWidget {
  final T value;
  final List<(T, String)> items;
  final ValueChanged<T> onChanged;
  const _Segmented({required this.value, required this.items, required this.onChanged});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(5),
    decoration: BoxDecoration(color: AppColors.ink.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(30)),
    child: Row(
      children: [
        for (final (v, l) in items)
          Expanded(
            child: GestureDetector(
              onTap: () => onChanged(v),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: v == value ? AppColors.accent : Colors.transparent,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Text(
                  l,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: v == value ? AppColors.onAccent : AppColors.textSecondary,
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class _StyleTile extends StatelessWidget {
  final String label;
  final String caption;
  final bool selected;
  final VoidCallback onTap;
  final Widget preview;
  const _StyleTile({
    required this.label,
    required this.caption,
    required this.selected,
    required this.onTap,
    required this.preview,
  });

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: selected ? AppColors.textPrimary : AppColors.ink.withValues(alpha: 0.06),
          width: selected ? 2 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 86,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF2A2F55), Color(0xFF3B2A50)],
              ),
            ),
            padding: const EdgeInsets.all(10),
            alignment: Alignment.bottomCenter,
            child: preview,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                ),
              ),
              AnimatedOpacity(
                opacity: selected ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: Icon(Icons.check_circle_rounded, size: 20, color: AppColors.textPrimary),
              ),
            ],
          ),
          Text(caption, style: TextStyle(fontSize: 12.5, color: AppColors.textTertiary)),
        ],
      ),
    ),
  );
}

class _MiniComposer extends StatelessWidget {
  final bool glass;
  final bool big;
  const _MiniComposer({required this.glass, this.big = false});

  @override
  Widget build(BuildContext context) => Container(
    height: big ? 56 : 34,
    padding: EdgeInsets.symmetric(horizontal: big ? 16 : 10),
    decoration: BoxDecoration(
      color: glass ? Colors.white.withValues(alpha: 0.16) : const Color(0xFF121214),
      borderRadius: BorderRadius.circular(big ? 28 : 17),
      border: Border.all(color: Colors.white.withValues(alpha: glass ? 0.28 : 0.08)),
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(
            'Ask Mark anything',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: big ? 15 : 10.5, color: Colors.white.withValues(alpha: 0.55)),
          ),
        ),
        Container(
          width: big ? 34 : 20,
          height: big ? 34 : 20,
          decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
          child: Icon(Icons.arrow_upward_rounded, size: big ? 19 : 12, color: const Color(0xFF111114)),
        ),
      ],
    ),
  );
}

class _MiniSheet extends StatelessWidget {
  final bool light;
  const _MiniSheet({required this.light});

  @override
  Widget build(BuildContext context) {
    final fg = light ? const Color(0xFF17171A) : Colors.white;
    return Container(
      height: 56,
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: light ? Colors.white.withValues(alpha: 0.82) : const Color(0xE61A1A1E),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16), bottom: Radius.circular(10)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          for (final w in [0.7, 0.5, 0.6])
            FractionallySizedBox(
              widthFactor: w,
              child: Container(
                height: 6,
                decoration: BoxDecoration(color: fg.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(3)),
              ),
            ),
        ],
      ),
    );
  }
}

/// A sample sheet in the current style.
Future<void> showThemePreviewSheet(BuildContext context) => showMuiSheet<void>(
  context,
  maxHeightFactor: 0.6,
  builder: (ctx) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetLabel('Preview'),
          SheetCard(
            dividerIndent: 54,
            children: [
              SheetRow(
                leading: const Icon(Icons.copy_rounded, size: 21),
                title: 'Copy',
                onTap: () => Navigator.pop(ctx),
              ),
              SheetRow(
                leading: const Icon(Icons.edit_outlined, size: 21),
                title: 'Edit message',
                subtitle: 'Go back to this message and send it again',
                onTap: () => Navigator.pop(ctx),
              ),
              SheetRow(
                leading: const Icon(Icons.undo_rounded, size: 21),
                title: 'Revert to here',
                subtitle: 'Undo this message and everything after it',
                onTap: () => Navigator.pop(ctx),
              ),
            ],
          ),
        ],
      ),
    ),
  ),
);
