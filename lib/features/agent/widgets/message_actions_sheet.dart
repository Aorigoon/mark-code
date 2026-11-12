import 'package:flutter/material.dart';

import '../../../core/widgets/sheet_ui.dart';

/// Long-press on a sent message: Copy · Edit message · Revert to here.
/// Returns 'copy', 'edit' or 'revert' (null when dismissed). Uses the shared
/// sheet surface and card, so it looks the same as every other sheet.
Future<String?> showMessageActionsSheet(BuildContext context) => showMuiSheet<String>(
      context,
      maxHeightFactor: 0.5,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        padding: EdgeInsets.fromLTRB(16, 4, 16, 16 + MediaQuery.paddingOf(ctx).bottom),
        children: [
          SheetCard(
            dividerIndent: 53,
            children: [
              SheetRow(
                leading: const Icon(Icons.copy_rounded, size: 21),
                title: 'Copy',
                onTap: () => Navigator.pop(ctx, 'copy'),
              ),
              SheetRow(
                leading: const Icon(Icons.edit_outlined, size: 21),
                title: 'Edit message',
                subtitle: 'Go back to this message and send it again',
                onTap: () => Navigator.pop(ctx, 'edit'),
              ),
              SheetRow(
                leading: const Icon(Icons.undo_rounded, size: 21),
                title: 'Revert to here',
                subtitle: 'Undo this message and everything after it',
                onTap: () => Navigator.pop(ctx, 'revert'),
              ),
            ],
          ),
        ],
      ),
    );
