import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../services/workspace_service.dart';
import '../agent/composer/attachment.dart';
import '../agent/composer/composer.dart';
import '../agent/state/agent_controller.dart';
import '../agent/widgets/model_sheet.dart';
import '../agent/widgets/thinking_sheet.dart';
import '../connectors/connector_sheet.dart';
import 'automation_store.dart';

/// "Build with AI" inside an automation: the chat's own composer (model,
/// thinking, files, accounts, mic) without the mode picker. [onSend] gets
/// the text and the imported files; the page opens the automation's chat.
class AutomationBuildComposer extends StatefulWidget {
  final void Function(String text, List<Attachment> attachments) onSend;
  const AutomationBuildComposer({super.key, required this.onSend});

  /// The first message of a Build with AI chat for [a].
  static String prompt(Automation a, String want) {
    final has = a.nodes.isNotEmpty;
    final b = StringBuffer(has ? 'Change my Mark automation "${a.title}":\n\n' : 'Build my Mark automation "${a.title}":\n\n')
      ..write(want.trim())
      ..write('\n\n');
    if (has) {
      b.write('It now has the trigger "${a.trigger.label}" and these agents:\n');
      for (final n in a.nodes) {
        final after = a.inputsOf(n.id).map((p) => a.node(p)?.name).whereType<String>();
        b.write('- ${n.name}${after.isEmpty ? '' : ' (after ${after.join(', ')})'}: ${n.instruction.trim()}\n');
      }
      b.write('\n');
    }
    b.write('Plan it first: the trigger, and the agents with one clear job each, running in parallel where they can. '
        'Use the files I attached if any. Save it with create_automation and automation_id "${a.id}" (that fills '
        'this automation, it does not make a new one). Then set up every agent for me: tell me what each one needs '
        '(API keys, accounts, logins, GitHub) and ask for each with the right card, build and test the tools, '
        'scripts or skills they need, and ask short questions if anything is unclear. Finish with one line saying '
        'it is ready, and one idea to make it better.');
    return b.toString();
  }

  @override
  State<AutomationBuildComposer> createState() => _AutomationBuildComposerState();
}

class _AutomationBuildComposerState extends State<AutomationBuildComposer> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _attachments = <Attachment>[];
  final _agent = AgentController.instance;

  @override
  void initState() {
    super.initState();
    _agent.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _agent.removeListener(_changed);
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  /// Files go to the workspace and the AI gets their paths.
  Future<void> _pickFiles() async {
    final files = await FilePicker.pickFiles();
    if (!mounted) return;
    for (final f in files) {
      final size = f.lengthSync() ?? await f.length();
      if (!mounted) return;
      final a = Attachment.pending(name: f.name, mime: Attachment.mimeFor(f.name), size: size)..hostPath = f.path;
      setState(() => _attachments.add(a));
      unawaited(a.run((a) async {
        final guest = await WorkspaceService.importStream(f.readAsByteStream(), f.name,
            totalBytes: size, onProgress: a.setProgress);
        a.guestPath = guest;
        a.hostPath = await WorkspaceService.hostPath(guest);
      }));
    }
  }

  void _send() {
    final t = _input.text.trim();
    if (t.isEmpty || _attachments.any((a) => !a.isReady)) return;
    final atts = List.of(_attachments);
    setState(() {
      _input.clear();
      _attachments.clear();
    });
    widget.onSend(t, atts);
  }

  @override
  Widget build(BuildContext context) {
    final model = _agent.selectedModel;
    return Composer(
      controller: _input,
      focusNode: _focus,
      busy: false,
      compact: true,
      modeLabel: 'Agent',
      modeIcon: Icons.auto_awesome_rounded,
      modelLabel: (model?.name.trim().isNotEmpty ?? false) ? model!.name : (model?.id ?? 'Choose model'),
      onModel: () => showModelSheet(context),
      thinkingLabel: thinkingLabel(_agent.selectedVariant),
      onThinking: () => showThinkingSheet(context),
      attachments: _attachments,
      onPlus: _pickFiles,
      onConnectors: () => showConnectorSheet(context),
      onAgent: () {},
      onMode: () {},
      onClearMode: () {},
      onSend: _send,
      onStop: () {},
      onRemoveAttachment: (a) => setState(() => _attachments.remove(a)),
    );
  }
}
