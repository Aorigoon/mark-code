import 'package:flutter/material.dart';

import '../../core/widgets/settings_ui.dart';
import '../../core/widgets/simple_sheet.dart';
import '../../services/secrets/secret_store.dart';
import '../shell/glass_search_bar.dart';

/// Settings → Secrets: names of the saved secrets (never the values), with a
/// floating search bar at the bottom.
class SecretsScreen extends StatefulWidget {
  const SecretsScreen({super.key});

  @override
  State<SecretsScreen> createState() => _SecretsScreenState();
}

class _SecretsScreenState extends State<SecretsScreen> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: SecretStore.instance,
        builder: (context, _) {
          final all = SecretStore.instance.names.where((n) => !n.startsWith('PAUSED__')).toList();
          final q = _query.trim().toLowerCase();
          final names = all.where((n) => q.isEmpty || n.toLowerCase().contains(q)).toList();
          return MuiPage(
            title: 'Secrets',
            subtitle: 'Keys and tokens you gave Mark. They are encrypted on this phone and passed to '
                'the AI\'s commands as environment variables.',
            padding: const EdgeInsets.symmetric(horizontal: 16),
            bottomBar: GlassSearchBar(
              controller: _search,
              hint: 'Search secrets',
              onChanged: (v) => setState(() => _query = v),
            ),
            empty: all.isEmpty
                ? const EmptyHint(
                    icon: Icons.lock_outline_rounded,
                    text: 'No secrets yet. Mark asks for one in the chat when a task needs it.')
                : names.isEmpty
                    ? EmptyHint(icon: Icons.search_off_rounded, text: 'No secrets match "${_query.trim()}"')
                    : null,
            children: [
              if (names.isNotEmpty)
                SheetGroup(children: [
                  for (final n in names)
                    SheetRow(n, () async {
                      final pick = await showSimpleSheet(context, title: n, rows: ['Delete'], danger: {'Delete'});
                      if (pick == 'Delete') await SecretStore.instance.delete(n);
                    }, value: '••••••'),
                ]),
            ],
          );
        },
      );
}
