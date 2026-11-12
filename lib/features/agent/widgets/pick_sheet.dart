import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/glass.dart';
import '../../../core/widgets/sheet_ui.dart';

/// Simple list sheet used by the + sheet's Skills, Customize, Library, … rows.
Future<T?> showPickSheet<T>(
  BuildContext context, {
    required String title,
    required String empty,
    required List<T> items,
    required String Function(T) label,
    String Function(T)? subtitle,
    required IconData Function(T) icon,
}) => showSmokedSheet<T>(
    context,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.55,
      maxChildSize: 0.9,
      builder: (ctx, scroll) => SheetListView(
        title: title,
        shrinkWrap: false,
        controller: scroll,
        padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + MediaQuery.paddingOf(ctx).bottom),
        children: [
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(empty, style: TextStyle(color: AppColors.textSecondary)),
            )
          else
            SheetCard(
              dividerIndent: 53,
              children: [
                for (final it in items)
                  SheetRow(
                    leading: Icon(icon(it), size: 21, color: AppColors.textPrimary),
                    title: label(it),
                    subtitle: subtitle?.call(it),
                    subtitleLines: 2,
                    onTap: () => Navigator.pop(ctx, it),
                  ),
              ],
            ),
        ],
      ),
    ),
  );

