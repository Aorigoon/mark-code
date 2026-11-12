import 'automation_store.dart';

/// Ready-made automations: tap Start and the graph is laid out.
class AutomationTemplate {
  final String title;
  final String blurb;
  final List<String> looks;
  final List<({String name, String look, String instruction})> agents;

  /// Links by agent index; -1 is the trigger.
  final List<(int, int)> links;
  final AutoTriggerKind trigger;
  final int hour;
  final int everyHours;

  const AutomationTemplate({
    required this.title,
    required this.blurb,
    required this.looks,
    required this.agents,
    required this.links,
    this.trigger = AutoTriggerKind.daily,
    this.hour = 9,
    this.everyHours = 6,
  });

  Automation build() {
    final now = DateTime.now();
    final ids = [for (var i = 0; i < agents.length; i++) '${Automation.newNodeId()}$i'];
    final depth = List<int>.filled(agents.length, 0);
    for (var pass = 0; pass < agents.length; pass++) {
      for (final (f, t) in links) {
        if (f >= 0 && depth[t] < depth[f] + 1) depth[t] = depth[f] + 1;
      }
    }
    final perDepth = <int, int>{};
    final nodes = <AutoNode>[];
    for (var i = 0; i < agents.length; i++) {
      final row = perDepth[depth[i]] = (perDepth[depth[i]] ?? -1) + 1;
      final a = agents[i];
      nodes.add(AutoNode(
        id: ids[i],
        name: a.name,
        instruction: a.instruction,
        look: a.look,
        x: 260 + depth[i] * 200.0,
        y: 160 + row * 170.0 + depth[i] * 40,
        setupPending: true,
      ));
    }
    return Automation(
      id: Automation.newId(),
      title: title,
      trigger: AutoTrigger(
        kind: trigger,
        at: DateTime(now.year, now.month, now.day, hour),
        weekdays: const {1, 3, 5},
        everyHours: everyHours,
      ),
      nodes: nodes,
      edges: [for (final (f, t) in links) AutoEdge(f < 0 ? kTriggerId : ids[f], ids[t])],
      created: now,
      triggerX: 40,
      triggerY: 200,
    );
  }

  static const all = [
    AutomationTemplate(
      title: 'YouTube Shorts from trends',
      blurb: 'Find trending videos, cut them into Shorts, upload to your channel.',
      looks: ['research', 'video', 'upload'],
      hour: 10,
      agents: [
        (
          name: 'Trend finder',
          look: 'research',
          instruction: 'Find today\'s 5 trending YouTube videos in my niche that allow reuse (Creative Commons or '
              'my own). Return their titles, links, why they trend and the best 30-60 s moment of each.',
        ),
        (
          name: 'Shorts maker',
          look: 'video',
          instruction: 'Download the videos you are given (yt-dlp), cut the best moment of each into a 9:16 '
              'Short under 60 s with ffmpeg, add burned-in captions, and save them in ~/shorts/<date>/. '
              'Return the file paths with a title and description for each.',
        ),
        (
          name: 'Uploader',
          look: 'upload',
          instruction: 'Upload the Shorts you are given to my YouTube channel with their titles, descriptions and '
              '#shorts. Use the YouTube account set up in this chat. Return the video links.',
        ),
      ],
      links: [(-1, 0), (0, 1), (1, 2)],
    ),
    AutomationTemplate(
      title: 'Morning news digest',
      blurb: 'Two researchers read the news in parallel, a writer sends you one digest.',
      looks: ['research', 'data', 'write'],
      hour: 8,
      agents: [
        (
          name: 'Tech news',
          look: 'research',
          instruction: 'Collect the 5 most important tech and AI news stories of the last 24 hours with links.',
        ),
        (
          name: 'World news',
          look: 'data',
          instruction: 'Collect the 5 most important world and Pakistan news stories of the last 24 hours with links.',
        ),
        (
          name: 'Digest writer',
          look: 'write',
          instruction: 'Write one short digest from the stories you are given: a headline and two lines each, '
              'grouped by topic, in the language I chat in.',
        ),
      ],
      links: [(-1, 0), (-1, 1), (0, 2), (1, 2)],
    ),
    AutomationTemplate(
      title: 'GitHub repo check',
      blurb: 'Check a repo for new issues and failing builds, then write a report.',
      looks: ['code', 'write'],
      trigger: AutoTriggerKind.interval,
      everyHours: 6,
      agents: [
        (
          name: 'Repo checker',
          look: 'code',
          instruction: 'Check my GitHub repo for new issues, pull requests and failing Actions runs since the last '
              'check (use the GitHub account set up in this chat). List each with its link.',
        ),
        (
          name: 'Reporter',
          look: 'write',
          instruction: 'Turn the findings you are given into a short report: what needs me first, then the rest.',
        ),
      ],
      links: [(-1, 0), (0, 1)],
    ),
  ];
}
