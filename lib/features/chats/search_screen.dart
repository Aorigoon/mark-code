import 'package:termoox/core/widgets/back_icon.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../agent/state/agent_controller.dart';
import '../shared_time.dart';
import 'chat_screen.dart';

/// Full-page search over chat titles (and loaded messages).
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = AgentController.instance.store;
    final q = _q.text.trim().toLowerCase();
    final home = store.rootSessions.where((s) => !s.directory.startsWith('/root/projects/')).toList();
    final results = q.isEmpty
        ? home
        : home.where((s) {
            if (s.title.toLowerCase().contains(q)) return true;
            if (!store.hasMessages(s.id)) return false;
            return store.messages(s.id).any((e) => e.plainText.toLowerCase().contains(q));
          }).toList();
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 8, 16, 8),
            child: Row(children: [
              IconButton(
                  icon: const MarkBackIcon(size: 22), onPressed: () => Navigator.pop(context)),
              Expanded(
                child: TextField(
                  controller: _q,
                  autofocus: true,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Search chats',
                    prefixIcon: Icon(Icons.search_rounded, color: AppColors.textTertiary),
                    filled: true,
                    fillColor: AppColors.surfaceHigh,
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                    enabledBorder:
                        OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                    focusedBorder:
                        OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                  ),
                ),
              ),
            ]),
          ),
          Expanded(
            child: ListView(children: [
              for (final s in results)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 2),
                  leading: Icon(Icons.chat_bubble_outline_rounded, color: AppColors.textSecondary),
                  title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: Text(timeAgo(s.updated), style: TextStyle(fontSize: 12, color: AppColors.textTertiary)),
                  onTap: () => openChat(context, sessionId: s.id),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}
