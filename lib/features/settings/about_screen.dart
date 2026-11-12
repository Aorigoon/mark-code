import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/settings_ui.dart';
import '../../utils/url_opener.dart';
import '../agent/widgets/markdown_text.dart';

const kSupportEmail = 'contact@aorigoon.com';

/// Settings > About: one rounded card, like Hark's: Terms of Service,
/// Privacy Policy, License (OpenCode's MIT license) and Contact Support.
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[
      _AboutRow(
        title: 'Terms of Service',
        trailing: const _ExternalIcon(),
        onTap: () => _doc(context, 'Terms of Service', 'terms'),
      ),
      _AboutRow(
        title: 'Privacy Policy',
        trailing: const _ExternalIcon(),
        onTap: () => _doc(context, 'Privacy Policy', 'privacy'),
      ),
      _AboutRow(title: 'License', trailing: const _ExternalIcon(), onTap: () => _doc(context, 'License', 'notices')),
      _AboutRow(
        title: 'Contact',
        trailing: Text(kSupportEmail, style: TextStyle(fontSize: 16, color: AppColors.textTertiary)),
        onTap: () => openUrl(context, 'mailto:$kSupportEmail'),
      ),
    ];
    return MuiPage(
      title: 'About',
      padding: const EdgeInsets.symmetric(horizontal: 16),
      children: [
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: AppColors.light ? Colors.white : const Color(0xFF07090F),
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: AppColors.ink.withValues(alpha: AppColors.light ? 0.06 : 0.0)),
          ),
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 26),
                    child: Divider(height: 1, thickness: 0.8, color: AppColors.ink.withValues(alpha: 0.08)),
                  ),
                rows[i],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

void _doc(BuildContext context, String title, String name) => Navigator.push(
  context,
  MaterialPageRoute(
    builder: (_) => LegalDocScreen(title: title, asset: 'assets/legal/$name.md'),
  ),
);

class _AboutRow extends StatelessWidget {
  final Widget? leading;
  final String title;
  final Widget trailing;
  final VoidCallback onTap;
  const _AboutRow({this.leading, required this.title, required this.trailing, required this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(30),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(26, 22, 22, 22),
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 14)],
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w500,
                letterSpacing: -0.3,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Flexible(flex: 0, child: trailing),
        ],
      ),
    ),
  );
}

class _ExternalIcon extends StatelessWidget {
  const _ExternalIcon();

  @override
  Widget build(BuildContext context) => Icon(Icons.open_in_new_rounded, size: 24, color: AppColors.textPrimary);
}

/// Terms, Privacy Policy or the open-source notices (bundled markdown).
class LegalDocScreen extends StatefulWidget {
  final String title;
  final String asset;
  const LegalDocScreen({super.key, required this.title, required this.asset});

  @override
  State<LegalDocScreen> createState() => _LegalDocScreenState();
}

class _LegalDocScreenState extends State<LegalDocScreen> {
  // Loaded once, so a rebuild does not show the spinner again.
  late final Future<String> _text = rootBundle.loadString(widget.asset);
  String get title => widget.title;

  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
    future: _text,
    builder: (context, snap) => MuiPage(
      title: title,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      children: [
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
          decoration: BoxDecoration(
            color: AppColors.light ? Colors.white : const Color(0xFF07090F),
            borderRadius: BorderRadius.circular(30),
          ),
          child: snap.hasData
              ? MarkdownText(text: snap.data!)
              : const Padding(
                  padding: EdgeInsets.all(30),
                  child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                ),
        ),
        const SizedBox(height: 32),
      ],
    ),
  );
}
