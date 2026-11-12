import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/glass.dart';
import '../../../core/widgets/settings_ui.dart';
import 'markdown_text.dart';

/// Splits a plan into its title (first heading or line) and the rest.
(String, String) splitPlan(String text) {
  final kind = cardKind(text);
  text = stripCardMarker(text);
  final lines = text.trim().split('\n');
  var i = 0;
  while (i < lines.length && lines[i].trim().isEmpty) {
    i++;
  }
  if (i >= lines.length) return (kind, '');
  final first = lines[i].trim();
  final title = first.replaceFirst(RegExp(r'^#+\s*'), '').replaceAll('**', '').trim();
  final rest = lines.skip(i + 1).join('\n').trim();
  final isHeading = first.startsWith('#') || (first.startsWith('**') && first.endsWith('**'));
  return isHeading && title.isNotEmpty ? (title, rest) : (kind, text.trim());
}

/// The agent puts this first when it chooses to answer as a card. It may
/// name the card: `<!-- card: Research -->`, `<!-- card: Summary -->`.
const cardMarker = '<!-- card -->';

final _markerRe = RegExp(r'^\s*<!--\s*card\s*(?::\s*([^>]*?))?\s*-->');

String stripCardMarker(String text) => text.replaceFirst(_markerRe, '').trimLeft();

/// The label the agent gave the card, if any (`<!-- card: Research -->`).
String? cardLabelOf(String text) {
  final m = _markerRe.firstMatch(text);
  final l = m?.group(1)?.trim();
  return l == null || l.isEmpty ? null : (l.length > 28 ? l.substring(0, 28) : l);
}

/// What the card and its sheet are called: the agent's label, "Plan" for a
/// real plan, else a word guessed from the title.
String cardKind(String text, {bool planMode = false}) {
  final l = cardLabelOf(text);
  if (l != null) return l;
  if (isRealPlan(text, planMode: planMode)) return 'Plan';
  final first = stripCardMarker(text.trim()).split('\n').first.toLowerCase();
  for (final (k, v) in const [
    ('research', 'Research'),
    ('summary', 'Summary'),
    ('report', 'Report'),
    ('overview', 'Overview'),
    ('guide', 'Guide'),
    ('comparison', 'Comparison'),
    ('notes', 'Notes'),
  ]) {
    if (first.contains(k)) return v;
  }
  return 'Note';
}

/// True when the plan's Approve button makes sense (a real plan, not a summary).
bool isRealPlan(String text, {required bool planMode}) {
  if (planMode) return true;
  if (cardLabelOf(text) != null) return cardLabelOf(text)!.toLowerCase().contains('plan');
  final first = stripCardMarker(text.trim()).split('\n').first.toLowerCase();
  return first.contains('plan') && !RegExp(r'summary|report|research').hasMatch(first);
}

/// True when an answer should show as a card: the agent asked for one with
/// [cardMarker], or it is a plan.
bool looksLikePlan(String text, {required bool planMode}) {
  final t = text.trim();
  if (_markerRe.hasMatch(t)) return true;
  if (t.length < 160) return false;
  final first = t.split('\n').first.toLowerCase().trim();
  if (!first.startsWith('#')) return false;
  // Only a real plan becomes a card; summaries, reports and answers stay text.
  if (RegExp(r'summary|report|overview|recap|notes|answer|explanation').hasMatch(first)) return false;
  return first.contains('plan') || (planMode && RegExp(r'^#+\s*(steps|roadmap|approach)').hasMatch(first));
}

const _serif = TextStyle(fontFamily: 'serif', fontWeight: FontWeight.w500, letterSpacing: -0.3);

/// Glass card in the chat: serif title and the opening lines fading out.
/// Tap opens the plan sheet; long-press shows Reply · Copy · Share; swipe
/// right to reply (ask for changes).
class PlanCard extends StatefulWidget {
  final String text;
  final ValueChanged<String>? onReply;
  final ValueChanged<String>? onApprove;
  const PlanCard({super.key, required this.text, this.onReply, this.onApprove});

  @override
  State<PlanCard> createState() => _PlanCardState();
}

class _PlanCardState extends State<PlanCard> {
  double _dx = 0;

  void _reply() => widget.onReply?.call(widget.text);

  Future<void> _menu(BuildContext anchor) async {
    final v = await showGlassMenu<String>(anchor, const [
      GlassMenuItem('reply', Icons.reply_rounded, 'Reply'),
      GlassMenuItem('copy', Icons.copy_rounded, 'Copy'),
      GlassMenuItem('share', Icons.ios_share_rounded, 'Share'),
    ]);
    if (!mounted || v == null) return;
    _handle(context, v, widget.text, onReply: widget.onReply);
  }

  @override
  Widget build(BuildContext context) {
    final (title, body) = splitPlan(widget.text);
    final progress = (_dx / 80).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          Opacity(
            opacity: progress,
            child: Padding(
              padding: EdgeInsets.only(left: 8),
              child: Icon(Icons.reply_rounded, color: AppColors.textSecondary),
            ),
          ),
          GestureDetector(
            onHorizontalDragUpdate: (d) => setState(() => _dx = (_dx + d.delta.dx).clamp(0.0, 110.0)),
            onHorizontalDragEnd: (_) {
              if (_dx > 70) {
                HapticFeedback.lightImpact();
                _reply();
              }
              setState(() => _dx = 0);
            },
            onTap: () => showPlanSheet(context, widget.text, onReply: widget.onReply, onApprove: widget.onApprove),
            child: Builder(
              builder: (anchor) => GestureDetector(
                onLongPress: () => _menu(anchor),
                child: AnimatedContainer(
                  duration: Duration(milliseconds: _dx == 0 ? 220 : 0),
                  curve: Curves.easeOutBack,
                  transform: Matrix4.translationValues(_dx, 0, 0),
                  child: GlassTitledCard(
                    title: title,
                    trailing: _KindChip(cardKind(widget.text)),
                    child: SizedBox(
                      height: 112,
                      child: ShaderMask(
                        shaderCallback: (r) => const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.white, Colors.white, Colors.transparent],
                          stops: [0, 0.5, 1],
                        ).createShader(r),
                        blendMode: BlendMode.dstIn,
                        child: ClipRect(
                          child: OverflowBox(
                            alignment: Alignment.topLeft,
                            maxHeight: 400,
                            child: IgnorePointer(
                              child: DefaultTextStyle.merge(
                                style: const TextStyle(fontSize: 14),
                                child: MarkdownText(text: body.isEmpty ? widget.text : body),
                              ),
                            ),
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
    );
  }
}

void _handle(BuildContext context, String action, String text, {ValueChanged<String>? onReply}) {
  final kind = cardKind(text);
  switch (action) {
    case 'reply':
      onReply?.call(text);
    case 'copy':
      Clipboard.setData(ClipboardData(text: stripCardMarker(text)));
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$kind copied')));
    case 'share':
      Clipboard.setData(ClipboardData(text: stripCardMarker(text)));
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$kind copied. Paste it anywhere to share.')));
  }
}

/// Small rounded label on the card ("Plan", "Research", "Summary").
class _KindChip extends StatelessWidget {
  final String label;
  const _KindChip(this.label);

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 4),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(color: AppColors.ink.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12)),
    child: Text(
      label.toUpperCase(),
      style: TextStyle(fontSize: 10.5, letterSpacing: 0.9, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
    ),
  );
}

/// Counts for the sheet's meta line: sections, steps and reading time.
(int, int, int) _stats(String body) {
  final lines = body.split('\n');
  final sections = lines.where((l) => RegExp(r'^#{1,4}\s').hasMatch(l.trim())).length;
  final steps = lines.where((l) => RegExp(r'^(\d+[.)]|[-*]\s\[[ x]\]|[-*])\s').hasMatch(l.trim())).length;
  final words = body.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
  return (sections, steps, (words / 200).ceil().clamp(1, 99));
}

/// The plan (or summary, research, ...) as its own full page on the chat
/// background: big label title, serif heading, meta line, then the text with
/// no box around it. The ⋮ menu has Reply · Copy · Share; a real Plan also
/// gets a floating glass bar with Change / Approve.
Future<void> showPlanSheet(
  BuildContext context,
  String text, {
  ValueChanged<String>? onReply,
  ValueChanged<String>? onApprove,
}) =>
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => PlanPage(text: text, onReply: onReply, onApprove: onApprove)));

class PlanPage extends StatelessWidget {
  final String text;
  final ValueChanged<String>? onReply;
  final ValueChanged<String>? onApprove;
  const PlanPage({super.key, required this.text, this.onReply, this.onApprove});

  @override
  Widget build(BuildContext context) {
    final (title, body) = splitPlan(text);
    final kind = cardKind(text);
    final (sections, steps, minutes) = _stats(body);
    final meta = [
      if (sections > 1) '$sections sections',
      if (steps > 0) '$steps ${kind == 'Plan' ? 'steps' : 'points'}',
      '$minutes min read',
    ].join('  ·  ');
    return MuiPage(
      title: kind,
      actions: [
        Builder(
          builder: (anchor) => GlassIconButton(
            icon: Icons.more_vert_rounded,
            tooltip: 'More',
            onTap: () async {
              final v = await showGlassMenu<String>(anchor, [
                if (onReply != null) const GlassMenuItem('reply', Icons.reply_rounded, 'Reply'),
                const GlassMenuItem('copy', Icons.copy_rounded, 'Copy'),
                const GlassMenuItem('share', Icons.ios_share_rounded, 'Share'),
              ]);
              if (v == null || !anchor.mounted) return;
              if (v == 'reply') Navigator.pop(anchor);
              _handle(anchor, v, text, onReply: onReply);
            },
          ),
        ),
      ],
      bottomBar: onApprove == null
          ? null
          : Glass(
              radius: 32,
              padding: const EdgeInsets.all(6),
              child: Row(children: [
                if (onReply != null)
                  _BarButton(
                    icon: Icons.edit_outlined,
                    label: 'Change',
                    onTap: () {
                      Navigator.pop(context);
                      onReply!(text);
                    },
                  ),
                const SizedBox(width: 6),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 15), shape: const StadiumBorder()),
                    onPressed: () {
                      Navigator.pop(context);
                      onApprove!(text);
                    },
                    icon: const Icon(Icons.check_rounded, size: 19),
                    label: const Text('Approve', style: TextStyle(fontWeight: FontWeight.w600)),
                  ),
                ),
              ]),
            ),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 4, 22, 8),
          child: Text(title, style: _serif.copyWith(fontSize: 30, height: 1.14, color: AppColors.textPrimary)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
          child: Text(meta, style: TextStyle(fontSize: 13, color: AppColors.textTertiary)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: SelectionArea(
            child: DefaultTextStyle.merge(
              style: const TextStyle(fontSize: 16, height: 1.55),
              child: MarkdownText(text: body.isEmpty ? stripCardMarker(text) : body),
            ),
          ),
        ),
      ],
    );
  }
}

class _BarButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _BarButton({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.ink.withValues(alpha: 0.08),
    shape: const StadiumBorder(),
    child: InkWell(
      customBorder: const StadiumBorder(),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: AppColors.textPrimary),
            const SizedBox(width: 7),
            Text(
              label,
              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
            ),
          ],
        ),
      ),
    ),
  );
}
