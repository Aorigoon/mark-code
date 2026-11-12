import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import 'glass.dart' show showSmokedSheet, SheetLook, SheetPanel;
import 'settings_ui.dart' show GlassScope, GlassCard;

/// A plain bottom sheet: a title and text-only rows in one rounded group.
/// Sized to its content and anchored to the bottom. Returns the tapped row.
Future<String?> showSimpleSheet(BuildContext context, {String? title, required List<String> rows, Set<String> danger = const {}}) {
  return showSmokedSheet<String>(
    context,
    builder: (ctx) => SimpleSheetBody(
      title: title,
      children: [
        SheetGroup(children: [
          for (final r in rows) SheetRow(r, () => Navigator.pop(ctx, r), danger: danger.contains(r)),
        ]),
      ],
    ),
  );
}

/// Scrolls only when taller than 85% of the screen; otherwise wraps content.
class SimpleSheetBody extends StatelessWidget {
  final String? title;
  final List<Widget> children;
  const SimpleSheetBody({super.key, this.title, required this.children});

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        // The title stays put; only the rows scroll.
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 0, 22, 14),
              child: Text(title!,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
            ),
          Flexible(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(14, 0, 14, 14 + MediaQuery.paddingOf(context).bottom),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
            ),
          ),
        ]),
      );
}

/// Marks a sheet whose groups run edge to edge (no side margins, square
/// sides), see [HalfSheetBody.edgeToEdge].
class SheetEdgeToEdge extends InheritedWidget {
  const SheetEdgeToEdge({super.key, required super.child});

  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<SheetEdgeToEdge>() != null;

  @override
  bool updateShouldNotify(SheetEdgeToEdge oldWidget) => false;
}

class SheetGroup extends StatelessWidget {
  final List<Widget> children;
  const SheetGroup({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    final edge = SheetEdgeToEdge.of(context);
    final column = Column(children: [
      for (var i = 0; i < children.length; i++) ...[
        if (i > 0)
          Divider(
              height: 1,
              indent: edge ? 22 : 18,
              endIndent: edge ? 22 : 18,
              color: SheetLook.divider()),
        children[i],
      ],
    ]);
    if (edge) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: SheetPanel(edgeToEdge: true, child: column),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassScope.of(context) ? GlassCard(radius: 20, child: column) : SheetPanel(child: column),
    );
  }
}

/// Text-only row; [value] shows on the right, a chevron when tappable.
class SheetRow extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final String? value;
  final bool danger;
  const SheetRow(this.label, this.onTap, {super.key, this.value, this.danger = false});

  @override
  Widget build(BuildContext context) {
    final c = danger ? AppColors.danger : AppColors.textPrimary;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: SheetEdgeToEdge.of(context) ? 22 : 18, vertical: 14),
        child: Row(children: [
          Expanded(child: Text(label, style: TextStyle(fontSize: 15, color: c))),
          if (value != null)
            Text(value!, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
        ]),
      ),
    );
  }
}


/// Opens half way; drag or scroll for the rest. Same look as SimpleSheetBody.
class HalfSheetBody extends StatelessWidget {
  final String? title;
  final List<Widget> children;

  /// Groups run edge to edge, with no side margins (chat options sheet).
  final bool edgeToEdge;
  const HalfSheetBody({super.key, this.title, required this.children, this.edgeToEdge = false});

  @override
  Widget build(BuildContext context) {
    final body = _sheet(context);
    return edgeToEdge ? SheetEdgeToEdge(child: body) : body;
  }

  Widget _sheet(BuildContext context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.5,
        minChildSize: 0.3,
        maxChildSize: 0.92,
        snap: true,
        snapSizes: const [0.5],
        // The title stays put; only the rows scroll.
        builder: (context, scroll) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 0, 22, 14),
              child: Text(title!,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
            ),
          Expanded(
            child: ListView(
              controller: scroll,
              padding: EdgeInsets.fromLTRB(
                  edgeToEdge ? 0 : 14, 0, edgeToEdge ? 0 : 14, 14 + MediaQuery.paddingOf(context).bottom),
              children: children,
            ),
          ),
        ]),
      );
}
