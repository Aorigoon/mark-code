import 'package:termoox/core/widgets/back_icon.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../deploy/deploy_sheet.dart';

/// In-app browser for dev-server previews and quick research.
class PreviewScreen extends StatefulWidget {
  final String initialUrl;
  const PreviewScreen({super.key, required this.initialUrl});

  @override
  State<PreviewScreen> createState() => _PreviewScreenState();
}

class _PreviewScreenState extends State<PreviewScreen> {
  late final WebViewController _web;
  late final TextEditingController _url = TextEditingController(text: widget.initialUrl);
  int _progress = 0;

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onProgress: (p) => setState(() => _progress = p),
        onPageStarted: (u) => _url.text = u,
        onWebResourceError: (e) {
          if (e.isForMainFrame ?? true) {
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text('Load error: ${e.description}')));
          }
        },
      ))
      ..loadRequest(Uri.parse(_normalize(widget.initialUrl)));
  }

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  String _normalize(String u) {
    final t = u.trim();
    if (t.startsWith('http://') || t.startsWith('https://')) return t;
    if (t.contains(' ') || !t.contains('.') && !t.contains(':')) {
      return 'https://duckduckgo.com/?q=${Uri.encodeQueryComponent(t)}';
    }
    return t.startsWith('localhost') || t.startsWith('127.') ? 'http://$t' : 'https://$t';
  }

  Future<void> _back() async {
    if (await _web.canGoBack()) {
      await _web.goBack();
    } else if (mounted) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(icon: const MarkBackIcon(size: 22), onPressed: _back),
          titleSpacing: 0,
          title: TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.go,
            style: const TextStyle(fontSize: 14),
            decoration: const InputDecoration(isDense: true, border: InputBorder.none, hintText: 'URL or search'),
            onSubmitted: (v) => _web.loadRequest(Uri.parse(_normalize(v))),
          ),
          actions: [
            IconButton(
              tooltip: 'Deploy to Cloudflare Pages',
              icon: const Icon(Icons.cloud_upload_outlined),
              onPressed: () => showDeploySheet(context),
            ),
            IconButton(icon: const Icon(Icons.refresh), onPressed: _web.reload),
            IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
          ],
          bottom: _progress < 100
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(2),
                  child: LinearProgressIndicator(value: _progress / 100, minHeight: 2),
                )
              : null,
        ),
        body: WebViewWidget(controller: _web),
      ),
    );
  }
}
