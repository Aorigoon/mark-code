import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_colors.dart';
import 'mark_logo.dart';

/// One look for every card the AI puts in the chat to ask the user for
/// something (a login, a secret, a key, an approval, a choice):
///
///   [icon] Title                         (x)
///   One line on what it is for.
///   ( pill input )
///   ( pill input with eye )
///                                  [ Login ]
///   ───────────────────────────────────────
///              Secured by Mark
class InputCard extends StatelessWidget {
  /// Usually a [SiteIcon]; null hides the icon.
  final Widget? leading;
  final String title;
  final String? description;
  final VoidCallback? onClose;

  /// Inputs and anything else between the description and the actions.
  final List<Widget> children;

  /// Buttons, right-aligned (the primary one last).
  final List<Widget> actions;

  /// Shows the divider and "Secured by Mark" (cards that take a secret).
  final bool secured;

  /// A red-tinted border for risky questions (delete, overwrite, ...).
  final bool danger;

  const InputCard({
    super.key,
    required this.title,
    this.leading,
    this.description,
    this.onClose,
    this.children = const [],
    this.actions = const [],
    this.secured = false,
    this.danger = false,
  });

  @override
  Widget build(BuildContext context) {
    return InputCardSurface(
      secured: secured,
      danger: danger,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 12)],
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.4,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              if (onClose != null) ...[const SizedBox(width: 8), CardCloseButton(onTap: onClose!)],
            ],
          ),
          if (description != null && description!.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              description!,
              style: TextStyle(fontSize: 15, height: 1.38, color: AppColors.textPrimary.withValues(alpha: 0.86)),
            ),
          ],
          if (children.isNotEmpty) ...[const SizedBox(height: 16), ...children],
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 16),
            Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: actions),
          ],
        ],
      ),
    );
  }
}

/// The card surface alone, for cards with their own header layout.
class InputCardSurface extends StatelessWidget {
  final Widget child;
  final bool secured;
  final bool danger;
  const InputCardSurface({super.key, required this.child, this.secured = false, this.danger = false});

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.symmetric(vertical: 8),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(28),
      border: Border.all(
        color: danger ? AppColors.danger.withValues(alpha: 0.4) : AppColors.ink.withValues(alpha: 0.07),
        width: 0.8,
      ),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: AppColors.light ? 0.06 : 0.18),
          blurRadius: 18,
          offset: const Offset(0, 6),
        ),
      ],
    ),
    child: Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, secured ? 14 : 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          child,
          if (secured) ...[
            const SizedBox(height: 18),
            Divider(height: 1, thickness: 0.8, color: AppColors.ink.withValues(alpha: 0.10)),
            const SizedBox(height: 12),
            const SecuredByMark(),
          ],
        ],
      ),
    ),
  );
}

/// "Secured by Mark" footer.
class SecuredByMark extends StatelessWidget {
  const SecuredByMark({super.key});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Text('Secured by', style: TextStyle(fontSize: 14, color: AppColors.textTertiary)),
      const SizedBox(width: 7),
      MarkLogo(size: 19, color: AppColors.textPrimary),
      const SizedBox(width: 3),
      Text(
        'Mark',
        style: TextStyle(
          fontSize: 17.5,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.5,
          color: AppColors.textPrimary,
        ),
      ),
    ],
  );
}

/// Round × in the card's top-right corner.
class CardCloseButton extends StatelessWidget {
  final VoidCallback onTap;
  const CardCloseButton({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.ink.withValues(alpha: 0.08),
    shape: const CircleBorder(),
    child: InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: SizedBox(
        width: 36,
        height: 36,
        child: Icon(Icons.close_rounded, size: 19, color: AppColors.textPrimary, semanticLabel: 'Close'),
      ),
    ),
  );
}

/// Stadium-shaped input. [secret] hides the text and adds the eye toggle.
class PillField extends StatefulWidget {
  final TextEditingController controller;
  final String hint;
  final bool secret;
  final bool autofocus;
  final TextInputType? keyboardType;
  final TextInputAction? action;
  final ValueChanged<String>? onSubmitted;
  final bool error;
  final List<String>? autofillHints;

  const PillField({
    super.key,
    required this.controller,
    required this.hint,
    this.secret = false,
    this.autofocus = false,
    this.keyboardType,
    this.action,
    this.onSubmitted,
    this.error = false,
    this.autofillHints,
  });

  @override
  State<PillField> createState() => _PillFieldState();
}

class _PillFieldState extends State<PillField> {
  late bool _hidden = widget.secret;
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final focused = _focus.hasFocus;
    final borderColor = widget.error
        ? AppColors.danger.withValues(alpha: 0.7)
        : focused
        ? AppColors.textPrimary.withValues(alpha: 0.55)
        : AppColors.ink.withValues(alpha: 0.14);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      height: 58,
      padding: EdgeInsets.only(left: 22, right: widget.secret ? 8 : 22),
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(29),
        border: Border.all(color: borderColor, width: focused ? 1.6 : 1),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: widget.controller,
              focusNode: _focus,
              autofocus: widget.autofocus,
              obscureText: _hidden,
              enableSuggestions: !widget.secret,
              autocorrect: false,
              keyboardType: widget.keyboardType,
              textInputAction: widget.action,
              autofillHints: widget.autofillHints,
              onSubmitted: widget.onSubmitted,
              style: TextStyle(fontSize: 16.5, color: AppColors.textPrimary),
              decoration: InputDecoration(
                isCollapsed: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                hintText: widget.hint,
                hintStyle: TextStyle(color: AppColors.textTertiary, fontSize: 16.5),
              ),
            ),
          ),
          if (widget.secret)
            IconButton(
              icon: Icon(
                _hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                size: 22,
                color: AppColors.textTertiary,
              ),
              onPressed: () => setState(() => _hidden = !_hidden),
            ),
        ],
      ),
    );
  }
}

/// Card button: [primary] is the light filled one ("Login", "Save").
class CardButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final bool primary;
  final bool danger;
  final bool busy;
  final IconData? icon;

  const CardButton({
    super.key,
    required this.label,
    this.onTap,
    this.primary = false,
    this.danger = false,
    this.busy = false,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final bg = danger
        ? AppColors.danger
        : primary
        ? AppColors.textPrimary
        : AppColors.ink.withValues(alpha: 0.08);
    final fg = danger
        ? Colors.white
        : primary
        ? AppColors.background
        : AppColors.textPrimary;
    return Opacity(
      opacity: onTap == null && !busy ? 0.5 : 1,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: busy
              ? null
              : onTap == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  onTap!();
                },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 96, minHeight: 54),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (busy)
                    SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
                  else ...[
                    if (icon != null) ...[Icon(icon, size: 18, color: fg), const SizedBox(width: 8)],
                    Text(
                      label,
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: fg),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Small text link under the inputs ("Log in myself in the browser").
class CardLink extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  const CardLink({super.key, required this.label, required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton.icon(
      onPressed: onTap,
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        foregroundColor: AppColors.textSecondary,
      ),
      icon: Icon(icon, size: 17),
      label: Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
    ),
  );
}

/// The website's own icon (favicon), else a coloured letter tile. The
/// domain may be a full URL; `www.` and paths are ignored.
class SiteIcon extends StatelessWidget {
  final String? domain;
  final String name;
  final double size;
  final IconData? fallbackIcon;
  const SiteIcon({super.key, this.domain, required this.name, this.size = 34, this.fallbackIcon});

  static String? hostOf(String? d) {
    if (d == null) return null;
    var s = d.trim().toLowerCase();
    if (s.isEmpty) return null;
    if (!s.contains('://')) s = 'https://$s';
    final h = Uri.tryParse(s)?.host.replaceFirst(RegExp(r'^www\.'), '');
    return (h == null || h.isEmpty || !h.contains('.')) ? null : h;
  }

  /// Well-known names the AI may send without a domain.
  static const _known = {
    'google': 'google.com',
    'gmail': 'gmail.com',
    'github': 'github.com',
    'gitlab': 'gitlab.com',
    'colab': 'colab.research.google.com',
    'modal': 'modal.com',
    'kaggle': 'kaggle.com',
    'vercel': 'vercel.com',
    'netlify': 'netlify.com',
    'cloudflare': 'cloudflare.com',
    'stripe': 'stripe.com',
    'paypal': 'paypal.com',
    'openai': 'openai.com',
    'anthropic': 'anthropic.com',
    'hugging face': 'huggingface.co',
    'huggingface': 'huggingface.co',
    'supabase': 'supabase.com',
    'firebase': 'firebase.google.com',
    'notion': 'notion.so',
    'youtube': 'youtube.com',
    'facebook': 'facebook.com',
    'instagram': 'instagram.com',
    'twitter': 'x.com',
    'x': 'x.com',
    'linkedin': 'linkedin.com',
    'discord': 'discord.com',
    'slack': 'slack.com',
    'aws': 'aws.amazon.com',
    'amazon': 'amazon.com',
    'microsoft': 'microsoft.com',
    'replit': 'replit.com',
    'render': 'render.com',
    'railway': 'railway.app',
    'expo': 'expo.dev',
  };

  /// Best guess at a domain from a name like "Google login" or "Stripe key".
  static String? guess(String? domain, String name) {
    final h = hostOf(domain);
    if (h != null) return h;
    final n = name.toLowerCase();
    for (final e in _known.entries) {
      if (RegExp('\\b${RegExp.escape(e.key)}\\b').hasMatch(n)) return e.value;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final host = guess(domain, name);
    final letter = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: _tint(name).withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: fallbackIcon != null
          ? Icon(fallbackIcon, size: size * 0.55, color: _tint(name))
          : Text(
              name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase(),
              style: TextStyle(fontSize: size * 0.5, fontWeight: FontWeight.w700, color: _tint(name)),
            ),
    );
    if (host == null) return letter;
    return SizedBox(
      width: size,
      height: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.22),
        child: Image.network(
          // Google's favicon service returns the site's own icon in high resolution.
          'https://www.google.com/s2/favicons?domain=$host&sz=128',
          width: size,
          height: size,
          fit: BoxFit.contain,
          // The service answers a tiny grey globe (16 px) when a site has none.
          frameBuilder: (context, child, frame, _) => frame == null ? letter : child,
          errorBuilder: (_, _, _) => letter,
        ),
      ),
    );
  }

  static Color _tint(String s) {
    const colors = [
      Color(0xFF60A5FA),
      Color(0xFF34D399),
      Color(0xFFF59E0B),
      Color(0xFFF472B6),
      Color(0xFFA78BFA),
      Color(0xFF22D3EE),
      Color(0xFFFB7185),
    ];
    final h = s.codeUnits.fold<int>(0, (a, b) => (a * 31 + b) & 0x7fffffff);
    return colors[h % colors.length];
  }
}

/// The small rounded chip a card turns into once done: "✓ Google login saved".
class DoneChip extends StatelessWidget {
  final String text;
  final IconData icon;
  final VoidCallback? onTap;

  /// Small link at the end when the line can be tapped (e.g. "Share").
  final String? actionLabel;
  const DoneChip({super.key, required this.text, this.icon = Icons.check_rounded, this.onTap, this.actionLabel});

  /// A quiet status line, not a button: a small tinted icon and the
  /// outcome in grey ("Not shared", "Approved on your phone").
  @override
  Widget build(BuildContext context) {
    final muted = AppColors.textSecondary;
    final line = Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.ink.withValues(alpha: 0.07)),
            child: Icon(icon, size: 14, color: muted),
          ),
          const SizedBox(width: 9),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: muted),
            ),
          ),
          if (onTap != null && actionLabel != null) ...[
            Text('  ·  ', style: TextStyle(fontSize: 14, color: AppColors.textTertiary)),
            Text(
              actionLabel!,
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
            ),
          ],
        ],
      ),
    );
    return Align(
      alignment: Alignment.centerLeft,
      child: onTap == null ? line : InkWell(borderRadius: BorderRadius.circular(12), onTap: onTap, child: line),
    );
  }
}
