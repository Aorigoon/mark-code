import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

/// Input-box modes. Each maps to an OpenCode agent written by `MuiAgents`
/// ([agent] null = OpenCode's default `build` agent, shown as "Agent").
enum ChatMode {
  auto('Agent', 'Plans and does the work end to end', Icons.auto_awesome_rounded, null),
  chat('Chat', 'Talk only, never runs anything', Icons.chat_bubble_outline_rounded, 'chat'),
  search('Deep search', 'Reads many sources, cites every answer', Icons.travel_explore_rounded, 'search'),
  appDev('Develop apps', 'Plans, builds and runs apps', Icons.developer_mode_rounded, 'app-dev'),
  website('Build website', 'Builds a site and previews it', Icons.web_rounded, 'website'),
  media('Media generation', 'Makes videos, voiceovers and images', Icons.movie_creation_outlined, 'media'),
  plan('Plan', 'Writes a plan first, changes nothing', Icons.map_outlined, 'plan');

  final String label;
  final String description;
  final IconData icon;

  /// OpenCode agent name sent with the prompt.
  final String? agent;

  const ChatMode(this.label, this.description, this.icon, this.agent);

  /// The mode's own colour: its composer token and its icon when picked.
  /// Darker shades on the light theme so the text stays readable.
  Color get color {
    final l = AppColors.light;
    return switch (this) {
      auto => l ? const Color(0xFF8E3BC4) : const Color(0xFFBF5AF2),
      chat => l ? const Color(0xFF0060D6) : const Color(0xFF0A84FF),
      search => l ? const Color(0xFF0089B3) : const Color(0xFF64D2FF),
      appDev => l ? const Color(0xFF1E9E45) : const Color(0xFF30D158),
      website => l ? const Color(0xFF4442C9) : const Color(0xFF7D7AFF),
      media => l ? const Color(0xFFD1345B) : const Color(0xFFFF5C8A),
      plan => l ? const Color(0xFF0E9C94) : const Color(0xFF63E6DA),
    };
  }

  /// Short id used in the composer token, e.g. `mode/develop`.
  String get slug => switch (this) {
        auto => 'agent',
        chat => 'chat',
        search => 'search',
        appDev => 'develop',
        website => 'website',
        media => 'media',
        plan => 'plan',
      };

  static ChatMode? forSlug(String s) {
    for (final m in values) {
      if (m.slug == s.toLowerCase()) return m;
    }
    return null;
  }

  /// The mode that maps to an OpenCode agent name, if any.
  static ChatMode? forAgent(String? name) {
    for (final m in values) {
      if (m.agent == name) return m;
    }
    return null;
  }
}
