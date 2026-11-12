import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/sheet_ui.dart';

/// Pet sheet: pick what kind of pet. The name is its own row on Profile.
Future<String?> showPetsSheet(BuildContext context, String current) {
  return showMuiSheet<String>(
    context,
    maxHeightFactor: 0.7,
    builder: (ctx) => SafeArea(
      child: SheetListView(
        title: 'Your pet',
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        children: [
          SheetCard(children: [
            for (final k in _kinds)
              SheetRow(title: k, selected: k == current, onTap: () => Navigator.pop(ctx, k)),
            SheetRow(title: 'No pet', selected: current.isEmpty, onTap: () => Navigator.pop(ctx, '')),
          ]),
        ],
      ),
    ),
  );
}

/// Interests sheet: tap chips, or add your own. Saved as "Design, Cricket".
Future<String?> showInterestsSheet(BuildContext context, String current) {
  return showMuiSheet<String>(context, maxHeightFactor: 0.85, builder: (ctx) => _InterestsSheet(initial: current));
}

const _kinds = ['Cat', 'Dog', 'Bird', 'Fish', 'Rabbit', 'Cow', 'Other'];

const _suggested = [
  'Design',
  'Coding',
  'AI',
  'Gaming',
  'Cricket',
  'Football',
  'Music',
  'Movies',
  'Reading',
  'Travel',
  'Food',
  'Fitness',
  'Photography',
  'Business',
  'Art',
  'Cars',
];

class _InterestsSheet extends StatefulWidget {
  final String initial;
  const _InterestsSheet({required this.initial});
  @override
  State<_InterestsSheet> createState() => _InterestsSheetState();
}

class _InterestsSheetState extends State<_InterestsSheet> {
  late final List<String> _sel = widget.initial.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _toggle(String v) {
    HapticFeedback.selectionClick();
    setState(() => _sel.contains(v) ? _sel.remove(v) : _sel.add(v));
  }

  void _addCustom() {
    final v = _c.text.trim();
    if (v.isEmpty) return;
    setState(() {
      if (!_sel.contains(v)) _sel.add(v);
      _c.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final fg = AppColors.textPrimary;
    final all = [..._suggested, ..._sel.where((s) => !_suggested.contains(s))];
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SheetListView(
          title: 'What do you like?',
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (final s in all) _Chip(label: s, selected: _sel.contains(s), onTap: () => _toggle(s))],
            ),
            const SizedBox(height: 14),
            SheetCard(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 8, 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _c,
                          textCapitalization: TextCapitalization.sentences,
                          style: TextStyle(fontSize: 16, color: fg),
                          cursorColor: fg,
                          onSubmitted: (_) => _addCustom(),
                          decoration: InputDecoration(
                            hintText: 'Add your own',
                            hintStyle: TextStyle(color: AppColors.textTertiary),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            filled: false,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: Icon(Icons.add_rounded, color: fg),
                        onPressed: _addCustom,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _DoneButton(onTap: () => Navigator.pop(context, _sel.join(', '))),
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _Chip({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        color: selected ? AppColors.textPrimary : AppColors.textPrimary.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: selected ? AppColors.onAccent : AppColors.textPrimary,
        ),
      ),
    ),
  );
}

class _DoneButton extends StatelessWidget {
  final VoidCallback onTap;
  const _DoneButton({required this.onTap});
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      height: 52,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: AppColors.textPrimary, borderRadius: BorderRadius.circular(26)),
      child: Text(
        'Done',
        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.onAccent),
      ),
    ),
  );
}
