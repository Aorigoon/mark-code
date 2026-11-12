import 'package:flutter/material.dart';

import '../../../core/widgets/input_card.dart';
import '../../../services/opencode/models/models.dart';
import '../state/agent_controller.dart';

/// A tool is waiting for approval. Responses per docs: once | always | reject.
class PermissionCard extends StatelessWidget {
  final OcPermission permission;
  const PermissionCard({super.key, required this.permission});

  @override
  Widget build(BuildContext context) {
    final agent = AgentController.instance;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: InputCard(
        leading: const SiteIcon(name: 'Permission', size: 34, fallbackIcon: Icons.shield_outlined),
        title: permission.title,
        description: permission.pattern,
        onClose: () => agent.answerPermission(permission, 'reject'),
        actions: [
          CardButton(label: 'Reject', onTap: () => agent.answerPermission(permission, 'reject')),
          CardButton(label: 'Always', onTap: () => agent.answerPermission(permission, 'always')),
          CardButton(label: 'Allow', primary: true, onTap: () => agent.answerPermission(permission, 'once')),
        ],
      ),
    );
  }
}
