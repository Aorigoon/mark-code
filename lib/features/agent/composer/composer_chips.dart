part of 'composer.dart';

// Composer head chips, model pill and agents badge.

/// Model picker next to the connector button.
/// Shorter model name for the composer: no provider prefix, no date tag.
String shortModelName(String name) {
  var n = name.trim();
  final slash = n.lastIndexOf('/');
  if (slash >= 0) n = n.substring(slash + 1);
  n = n
      .replaceAll(RegExp(r'\s*\(.*?\)'), '')
      .replaceAll(RegExp(r'[-\s]?20\d{6}$'), '')
      .trim();
  if (n.length > 16) {
    final parts = n.split(RegExp(r'\s+'));
    if (parts.length > 2) n = parts.skip(parts.length - 2).join(' ');
  }
  return n.isEmpty ? name : n;
}

/// "Cloud ⇕" style chip in the composer's top strip (model, thinking level).
class _HeadChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _HeadChip({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(12),
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: AppColors.textSecondary),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14.5,
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 3),
          Icon(
            Icons.unfold_more_rounded,
            size: 16,
            color: AppColors.textTertiary,
          ),
        ],
      ),
    ),
  );
}

/// Accounts button: the account icon when nothing is on, otherwise the first
/// connected account's logo and "+N" for the rest.
class _AccountsChip extends StatelessWidget {
  final VoidCallback onTap;
  const _AccountsChip({required this.onTap});

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<List<ConnectorInfo>>(
        valueListenable: ConnectorRegistry.connected,
        builder: (context, list, _) => InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: SizedBox(
            height: 44,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (list.isEmpty)
                    Icon(
                      Icons.account_circle_outlined,
                      size: 25,
                      color: AppColors.textPrimary,
                    )
                  else
                    AccountLogo(info: list.first, size: 24),
                  if (list.length > 1) ...[
                    const SizedBox(width: 6),
                    Text(
                      '+${list.length - 1}',
                      style: TextStyle(
                        fontSize: 15,
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
}


/// Bot icon with a count badge, only while helper agents run in parallel.
class _AgentsBadge extends StatefulWidget {
  final int count;
  final VoidCallback onTap;
  const _AgentsBadge({super.key, required this.count, required this.onTap});

  @override
  State<_AgentsBadge> createState() => _AgentsBadgeState();
}

class _AgentsBadgeState extends State<_AgentsBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Tooltip(
    message: '${widget.count} agents running',
    child: InkWell(
      customBorder: const CircleBorder(),
      onTap: widget.onTap,
      child: SizedBox(
        width: 44,
        height: 44,
        child: Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            FadeTransition(
              opacity: Tween(begin: 0.25, end: 0.7).animate(_pulse),
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.textPrimary, width: 1.2),
                ),
              ),
            ),
            Icon(
              Icons.smart_toy_outlined,
              size: 21,
              color: AppColors.textPrimary,
            ),
            Positioned(
              right: 2,
              top: 2,
              child: Container(
                constraints: const BoxConstraints(minWidth: 17),
                height: 17,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.textPrimary,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: AppColors.surfaceHigh, width: 1.5),
                ),
                child: Text(
                  '${widget.count}',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.background,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
