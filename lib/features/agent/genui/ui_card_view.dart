import 'package:flutter/material.dart';

import '../../../services/opencode/models/models.dart';
import '../../../core/theme/app_colors.dart';
import '../../connectors/account_connect_sheet.dart';
import '../../connectors/connector_registry.dart';
import '../../secrets/secret_card.dart';
import '../../preview/live_preview.dart';
import 'apk_installer.dart';
import 'ui_card_model.dart';

/// Action card rendered from a `ui_card` tool result or fenced block.
class UiCardView extends StatelessWidget {
  final UiCardModel card;
  const UiCardView({super.key, required this.card});

  static UiCardView? fromToolPart(OcToolPart part) {
    final card = UiCardModel.fromToolPart(part);
    return card == null ? null : UiCardView(card: card);
  }

  (IconData, String?) get _visual => switch (card.type) {
    UiCardType.connectGithub => (Icons.hub_outlined, 'Connect GitHub'),
    UiCardType.connectCloudflare => (Icons.cloud_outlined, 'Connect Cloudflare'),
    UiCardType.addApiKey => (Icons.key_outlined, 'Add API key'),
    UiCardType.openPreview => (Icons.open_in_browser, 'Open preview'),
    UiCardType.installApk => (Icons.android, 'Install APK'),
    UiCardType.info => (Icons.info_outline, null),
  };

  /// A service the card is about, when it is one of the accounts.
  ConnectorInfo? get _account {
    if (card.type == UiCardType.connectGithub) return ConnectorRegistry.byId('github');
    if (card.type == UiCardType.connectCloudflare) return ConnectorRegistry.byId('cloudflare');
    final p = (card.provider ?? '').toLowerCase();
    if (p.isEmpty) return null;
    return ConnectorRegistry.all.where((c) => c.kind != AccountKind.builtIn && p.contains(c.id)).firstOrNull;
  }

  Future<void> _act(BuildContext context) async {
    final acc = _account;
    if (acc != null) {
      await showAccountConnectSheet(context, acc);
      return;
    }
    switch (card.type) {
      case UiCardType.connectGithub || UiCardType.connectCloudflare || UiCardType.addApiKey || UiCardType.info:
        break;
      case UiCardType.openPreview:
        final url = card.url ?? 'http://127.0.0.1:3000';
        await showMobilePreviewSheet(context, url);
      case UiCardType.installApk:
        if (card.path != null) await ApkInstaller.install(context, card.path!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final acc = _account;
    // A key for anything that is not an account goes in the inline secret box.
    if (card.type == UiCardType.addApiKey && acc == null) {
      final name = (card.provider ?? card.title).toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]+'), '_');
      return SecretRequestCard(
        name: name.endsWith('KEY') || name.endsWith('TOKEN') ? name : '${name}_API_KEY',
        label: card.title,
        help: card.description,
      );
    }
    final (icon, action) = _visual;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: BoxDecoration(
        color: AppColors.ink.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.ink.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (acc != null)
                AccountLogo(info: acc, size: 40)
              else
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppColors.ink.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, size: 20, color: AppColors.textPrimary),
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  card.title,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                ),
              ),
            ],
          ),
          if (card.description != null) ...[
            const SizedBox(height: 10),
            Text(card.description!, style: TextStyle(color: AppColors.textSecondary, fontSize: 14, height: 1.4)),
          ],
          if (action != null) ...[
            const SizedBox(height: 14),
            SizedBox(
              height: 44,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: AppColors.onAccent,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                ),
                onPressed: () => _act(context),
                child: Text(
                  acc != null ? 'Connect ${acc.name}' : action,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
