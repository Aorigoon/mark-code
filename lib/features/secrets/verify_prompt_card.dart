import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/input_card.dart';
import '../../services/chat_bridge.dart';
import '../../services/opencode/models/models.dart';
import '../agent/state/agent_controller.dart';

/// The card the agent shows with `verify_prompt` when a sign-in waits on the
/// user's phone (2-step verification):
///
/// * number: Google's number match. The page shows a number (e.g. 85) and the
///   phone shows three; the user taps the same one there. The card shows that
///   number big, so the user knows which one to tap.
/// * approve: "Check your phone" and tap Yes.
/// * code: a code arrives by SMS / authenticator app.
///
/// White in light mode, black in dark, with the service logo on top. "Done"
/// and "Didn't get it" reach the waiting tool through [ChatBridge]. An old
/// card (the tool no longer waits) folds into one quiet chip, so it does not
/// pop up again when the chat is reopened.
class VerifyPromptCard extends StatefulWidget {
  final OcToolPart part;
  const VerifyPromptCard({super.key, required this.part});

  @override
  State<VerifyPromptCard> createState() => _VerifyPromptCardState();

  /// Same key rule as verify_prompt.ts.
  static String bridgeKey(Map<String, Object?> input) =>
      ChatBridge.slug('${input['service'] ?? input['domain'] ?? 'verify'}-${input['kind'] ?? 'number'}');
}

class _VerifyPromptCardState extends State<VerifyPromptCard> {
  String? _answer;

  /// × folds the card into a slim chip (the sign-in keeps waiting); a tap
  /// opens it again. It never cancels the sign-in.
  bool _min = false;

  Map<String, Object?> get _in => widget.part.input;
  String get _kind => (_in['kind'] ?? 'number').toString();
  String get _number => (_in['number'] ?? '').toString().trim();
  String get _service {
    final s = (_in['service'] ?? '').toString().trim();
    if (s.isNotEmpty) return s;
    final d = (_in['domain'] ?? '').toString().trim();
    if (d.isEmpty) return 'Google';
    final base = d.split('.').first;
    return base.isEmpty ? d : '${base[0].toUpperCase()}${base.substring(1)}';
  }

  String get _domain {
    final d = (_in['domain'] ?? '').toString().trim();
    return d.isNotEmpty ? d : (_service.toLowerCase() == 'google' ? 'google.com' : '');
  }

  String get _account => (_in['account'] ?? '').toString().trim();
  String get _device => (_in['device'] ?? '').toString().trim();

  /// The answer the finished tool recorded (survives reopening the chat).
  String? get _recorded {
    final out = widget.part.output;
    if (out == null || out.isEmpty) return null;
    try {
      final j = jsonDecode(out);
      if (j is Map) return j['status']?.toString();
    } catch (_) {}
    return null;
  }

  bool get _waiting {
    final p = widget.part;
    return p.isActive && AgentController.instance.store.isBusy(p.sessionId);
  }

  Future<void> _reply(String status) async {
    setState(() => _answer = status);
    await ChatBridge.respond('verify_prompt', VerifyPromptCard.bridgeKey(_in), status);
  }

  @override
  Widget build(BuildContext context) {
    final answer = _answer ?? _recorded;
    if (answer != null || !_waiting) {
      final (text, icon) = switch (answer) {
        'done' => ('Approved on your phone', Icons.verified_user_rounded),
        'resend' => ('Asked for a new prompt', Icons.refresh_rounded),
        'cancelled' => ('Sign-in cancelled', Icons.close_rounded),
        _ => ('Verification ended', Icons.phonelink_lock_rounded),
      };
      return DoneChip(text: text, icon: icon);
    }
    if (_min) {
      return VerifyPromptChip(
        service: _service,
        domain: _domain,
        number: _kind == 'number' ? _number : '',
        onTap: () => setState(() => _min = false),
      );
    }
    return VerifyPromptView(
      kind: _kind,
      number: _number,
      service: _service,
      domain: _domain,
      account: _account,
      device: _device,
      onDone: () => _reply('done'),
      onResend: () => _reply('resend'),
      onCancel: () => setState(() => _min = true),
    );
  }
}

/// The card itself, without the tool plumbing (also used by goldens).
class VerifyPromptView extends StatelessWidget {
  final String kind;
  final String number;
  final String service;
  final String domain;
  final String account;
  final String device;
  final VoidCallback onDone;
  final VoidCallback onResend;
  final VoidCallback onCancel;

  const VerifyPromptView({
    super.key,
    required this.kind,
    required this.number,
    required this.service,
    required this.domain,
    this.account = '',
    this.device = '',
    required this.onDone,
    required this.onResend,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final phone = device.isEmpty ? 'your phone' : device;
    final showNumber = kind == 'number' && number.isNotEmpty;
    final line = switch (kind) {
      'number' when showNumber => 'On $phone, tap the number shown here.',
      'code' => 'Enter the code $service sent to $phone.',
      _ => 'Open the $service prompt on $phone and tap Yes, it\'s me.',
    };
    final muted = AppColors.textPrimary.withValues(alpha: 0.6);
    // Wide and short: logo row, then the number beside its line, then the
    // two buttons. × only folds it away (see VerifyPromptChip).
    return InputCardSurface(
      secured: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              _Logo(domain: domain, service: service, size: 30),
              const SizedBox(width: 10),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: service,
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                      ),
                      if (account.isNotEmpty)
                        TextSpan(text: '  $account', style: TextStyle(fontSize: 13, color: muted)),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              CardCloseButton(onTap: onCancel),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              showNumber ? _NumberBadge(number: number) : _PhoneBadge(code: kind == 'code'),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      line,
                      style: TextStyle(fontSize: 15.5, height: 1.3, fontWeight: FontWeight.w500, color: AppColors.textPrimary),
                    ),
                    if (showNumber) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Your phone shows three numbers.',
                        style: TextStyle(fontSize: 13, height: 1.3, color: muted),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: CardButton(label: 'Resend it', onTap: onResend)),
              const SizedBox(width: 10),
              Expanded(child: CardButton(label: 'I approved it', primary: true, onTap: onDone)),
            ],
          ),
        ],
      ),
    );
  }
}

class _Logo extends StatelessWidget {
  final String domain;
  final String service;
  final double size;
  const _Logo({required this.domain, required this.service, required this.size});

  @override
  Widget build(BuildContext context) => domain.contains('google')
      ? Container(
          width: size,
          height: size,
          padding: EdgeInsets.all(size * 0.17),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(size * 0.3)),
          child: Image.asset('assets/logos/google-g.png'),
        )
      : SiteIcon(domain: domain, name: service, size: size, fallbackIcon: Icons.phonelink_lock_rounded);
}

/// The folded card: one slim, full-width chip (not round). Tap opens it.
class VerifyPromptChip extends StatelessWidget {
  final String service;
  final String domain;
  final String number;
  final VoidCallback onTap;
  const VerifyPromptChip({super.key, required this.service, required this.domain, this.number = '', required this.onTap});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.ink.withValues(alpha: 0.08), width: 0.8),
          ),
          child: Row(
            children: [
              _Logo(domain: domain, service: service, size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  number.isEmpty ? '$service is waiting for your phone' : '$service: tap $number on your phone',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: AppColors.textPrimary),
                ),
              ),
              Icon(Icons.unfold_more_rounded, size: 20, color: AppColors.textTertiary),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The number to tap, big, in a soft ring that slowly pulses.
class _NumberBadge extends StatefulWidget {
  final String number;
  const _NumberBadge({required this.number});

  @override
  State<_NumberBadge> createState() => _NumberBadgeState();
}

class _NumberBadgeState extends State<_NumberBadge> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ink = AppColors.textPrimary;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) {
        final t = Curves.easeInOut.transform(_c.value);
        return Container(
          width: 96,
          height: 80,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            color: ink.withValues(alpha: 0.05),
            border: Border.all(color: ink.withValues(alpha: 0.10 + 0.10 * t), width: 2 + 2 * t),
          ),
          child: child,
        );
      },
      child: Text(
        widget.number,
        style: TextStyle(
          fontSize: widget.number.length > 2 ? 38 : 50,
          fontWeight: FontWeight.w700,
          letterSpacing: -1,
          color: ink,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

class _PhoneBadge extends StatelessWidget {
  final bool code;
  const _PhoneBadge({required this.code});

  @override
  Widget build(BuildContext context) {
    final ink = AppColors.textPrimary;
    return Container(
      width: 80,
      height: 80,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), color: ink.withValues(alpha: 0.06)),
      child: Icon(code ? Icons.sms_rounded : Icons.phone_android_rounded, size: 38, color: ink),
    );
  }
}
