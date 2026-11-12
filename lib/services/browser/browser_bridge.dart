import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../secrets/secret_store.dart';

/// The live browser the agent drives through the `browser` tool. The app
/// listens on 127.0.0.1:4097 (the Linux side shares the phone's loopback),
/// runs each action in one WebView, and moves a cursor the user can watch.
class BrowserBridge extends ChangeNotifier {
  BrowserBridge._();
  static final instance = BrowserBridge._();
  static const port = 4097;

  HttpServer? _server;
  WebViewController? _controller;
  Completer<void>? _load;

  String url = '';
  String title = '';
  bool loading = false;
  bool used = false;

  /// Cursor position as fractions of the page view, null when hidden.
  Offset? cursor;
  bool pressing = false;
  String? action;

  /// Set while the AI waits for the user to do something in the browser
  /// themselves (log in, solve a captcha, approve on their phone). The card
  /// shows "Action Required" and the sheet a "Done, continue" bar.
  String? handoffReason;
  Completer<String>? _handoff;

  bool get needsUser => handoffReason != null;

  /// The user finished (or gave up on) the step the AI handed over.
  void finishHandoff({bool done = true}) {
    final c = _handoff;
    handoffReason = null;
    _handoff = null;
    if (c != null && !c.isCompleted) c.complete(done ? 'done' : 'cancelled');
    // If the tool call already ended (timeout, or the turn was stopped while
    // the user was busy), nobody gets that answer: the app checks a moment
    // later and, when the chat is idle, tells Mark so it picks it up.
    final sid = ownerSession;
    if (done && sid != null) onOrphanDone?.call(sid);
    notifyListeners();
  }

  /// Set by the app: after Done, sends "done" to the chat when its run is
  /// idle (the handoff's tool call no longer waits).
  static void Function(String sessionId)? onOrphanDone;

  /// The user chose to log in themselves from a secret card: opens the site
  /// and waits like an AI handoff. Returns 'done', 'cancelled' or 'timeout'.
  Future<String> userLogin(String url, String reason) async {
    await openUrl(url);
    return _waitForUser(reason, const Duration(minutes: 15));
  }

  Future<String> _waitForUser(String reason, Duration limit) async {
    if (_handoff != null && !_handoff!.isCompleted) _handoff!.complete('replaced');
    final c = _handoff = Completer<String>();
    handoffReason = reason;
    action = null;
    cursor = null;
    notifyListeners();
    final r = await c.future.timeout(limit, onTimeout: () => 'timeout');
    if (identical(_handoff, c)) {
      handoffReason = null;
      _handoff = null;
      notifyListeners();
    }
    return r;
  }

  /// True while the full-screen sheet shows the browser (the card then
  /// shows a placeholder, since one WebView can only be on screen once).
  final ValueNotifier<bool> sheetOpen = ValueNotifier(false);

  WebViewController get controller => _controller ??= WebViewController()
    ..setJavaScriptMode(JavaScriptMode.unrestricted)
    ..setUserAgent(_mobileUa)
    ..setBackgroundColor(Colors.white)
    ..setNavigationDelegate(
      NavigationDelegate(
        onPageStarted: (u) {
          url = u;
          loading = true;
          notifyListeners();
        },
        onPageFinished: (u) async {
          url = u;
          loading = false;
          title = (await _controller?.getTitle()) ?? '';
          // One WebView, no extra windows: "Continue with Google" popups open in place.
          await _controller
              ?.runJavaScript(
                "if(!window.__muiOpen){window.__muiOpen=1;window.open=function(u){if(u){location.href=u;}return window;};}",
              )
              .catchError((_) {});
          if (!(_load?.isCompleted ?? true)) _load!.complete();
          notifyListeners();
        },
        onWebResourceError: (e) {
          if (e.isForMainFrame ?? true) {
            loading = false;
            if (!(_load?.isCompleted ?? true)) _load!.complete();
            notifyListeners();
          }
        },
      ),
    );

  Future<void> start() async {
    if (_server != null) return;
    try {
      _server = await HttpServer.bind(InternetAddress.loopbackIPv4, port, shared: true);
      _server!.listen(_handle, onError: (_) {});
    } catch (_) {}
  }

  Future<void> _handle(HttpRequest req) async {
    Map<String, dynamic> body = {};
    try {
      final raw = await utf8.decoder.bind(req).join();
      if (raw.isNotEmpty) body = (jsonDecode(raw) as Map).cast<String, dynamic>();
    } catch (_) {}
    Object result;
    try {
      result = await _run(req.uri.path.replaceAll('/', ''), body);
    } catch (e) {
      result = {'ok': false, 'error': '$e'};
    }
    req.response
      ..headers.contentType = ContentType.json
      ..write(SecretStore.instance.mask(jsonEncode(result)));
    await req.response.close();
  }

  /// True while the agent is in the middle of an action.
  bool busy = false;
  bool desktop = false;
  Timer? _idle;

  /// The chat that is using the browser now. A chat only shows the live
  /// page while it owns it, so a new chat never shows the last chat's page.
  String? ownerSession;

  Future<Object> _run(String name, Map<String, dynamic> a) async {
    final sid = a.remove('_session')?.toString();
    if (sid != null && sid.isNotEmpty && sid != ownerSession) {
      final first = ownerSession != null;
      ownerSession = sid;
      if (first) {
        // A different chat took over: start it on a blank page.
        url = '';
        title = '';
        action = null;
        cursor = null;
        notifyListeners();
        if (name != 'open') {
          try {
            await controller.loadRequest(Uri.parse('about:blank'));
          } catch (_) {}
        }
      }
    }
    used = true;
    busy = true;
    _idle?.cancel();
    try {
      return await _runInner(name, a);
    } finally {
      busy = false;
      notifyListeners();
      // Hide the action chip and cursor once the agent goes quiet.
      _idle = Timer(const Duration(seconds: 4), () {
        if (busy) return;
        action = null;
        cursor = null;
        notifyListeners();
      });
    }
  }

  /// The user opens an address from the full-screen browser.
  Future<void> openUrl(String input) async {
    var u = input.trim();
    if (u.isEmpty) return;
    if (!u.contains('://')) {
      u = u.contains('.') && !u.contains(' ')
          ? 'https://$u'
          : 'https://www.google.com/search?q=${Uri.encodeQueryComponent(u)}';
    }
    used = true;
    await controller.loadRequest(Uri.parse(u));
  }

  /// Plain mobile Chrome, without the WebView "; wv" mark: Google refuses
  /// "Sign in with Google" inside apps that announce themselves as a WebView.
  static const _mobileUa =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/129.0.0.0 Mobile Safari/537.36';

  static const _desktopUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/129.0 Safari/537.36';

  Future<void> setDesktop(bool on) async {
    desktop = on;
    await controller.setUserAgent(on ? _desktopUa : _mobileUa);
    notifyListeners();
    await controller.reload();
  }

  /// Nudges the page so a WebView that was re-attached paints again.
  Future<void> repaint() async {
    try {
      await controller.runJavaScript(
        "window.scrollBy(0,1);window.scrollBy(0,-1);"
        "var d=document.documentElement;if(d){d.style.opacity='0.999';"
        "requestAnimationFrame(function(){d.style.opacity='';});}"
        "window.dispatchEvent(new Event('resize'));",
      );
    } catch (_) {}
  }

  Future<Object> _runInner(String action, Map<String, dynamic> a) async {
    switch (action) {
      case 'open':
        var u = (a['url'] ?? '').toString().trim();
        if (u.isEmpty) return {'ok': false, 'error': 'url is required'};
        if (!u.contains('://')) u = 'https://$u';
        _say('Opening ${Uri.tryParse(u)?.host ?? u}');
        cursor = null;
        await _navigate(() => controller.loadRequest(Uri.parse(u)));
        return _read();
      case 'read':
        _say('Reading the page');
        return _read();
      case 'click':
        final el = await _locate(a);
        if (el == null) return {'ok': false, 'error': 'Element not found. Call read first and use its numbers.'};
        _say('Clicking ${_short(el['text'])}');
        await _moveTo(el);
        await _press();
        await _navigate(() => controller.runJavaScript('window.__muiEl && window.__muiEl.click();'), quick: true);
        return _read();
      case 'type':
        final el = await _locate(a);
        if (el == null) return {'ok': false, 'error': 'Field not found. Call read first and use its numbers.'};
        final text = (a['text'] ?? '').toString();
        _say('Typing');
        await _moveTo(el);
        await _press();
        await controller.runJavaScript(
          '''
          (function(){var e=window.__muiEl; if(!e) return; e.focus();
          var p=Object.getPrototypeOf(e); var d=Object.getOwnPropertyDescriptor(p,'value');
          if(d&&d.set){d.set.call(e, ${jsonEncode(text)});} else {e.value=${jsonEncode(text)};}
          e.dispatchEvent(new Event('input',{bubbles:true})); e.dispatchEvent(new Event('change',{bubbles:true}));})();''',
        );
        if (a['submit'] == true) {
          await _navigate(
            () => controller.runJavaScript('''
            (function(){var e=window.__muiEl; if(!e) return;
            ['keydown','keypress','keyup'].forEach(function(t){e.dispatchEvent(new KeyboardEvent(t,{key:'Enter',code:'Enter',keyCode:13,which:13,bubbles:true}));});
            if(e.form){ if(e.form.requestSubmit) e.form.requestSubmit(); else e.form.submit(); }})();'''),
            quick: true,
          );
        }
        return _read();
      case 'type_secret':
        // Types a saved secret (password, code) without the AI ever seeing it.
        final name = SecretStore.normalize((a['secret'] ?? a['name'] ?? '').toString());
        await SecretStore.instance.load();
        final value = SecretStore.instance.valueOf(name);
        if (name.isEmpty || value == null || value.isEmpty) {
          return {
            'ok': false,
            'error':
                'Secret ${name.isEmpty ? '(none given)' : name} is not saved. Ask for it with request_secret '
                '(fields + domain), or use action handoff so the user logs in themselves.',
          };
        }
        final field = await _locate(a);
        if (field == null) return {'ok': false, 'error': 'Field not found. Call read first and use its numbers.'};
        _say('Filling in ${name.toLowerCase().contains('pass') ? 'the password' : 'a saved value'}');
        await _moveTo(field);
        await _press();
        await controller.runJavaScript(
          '''
          (function(){var e=window.__muiEl; if(!e) return; e.focus(); e.setAttribute('data-mui-secret','1');
          var p=Object.getPrototypeOf(e); var d=Object.getOwnPropertyDescriptor(p,'value');
          if(d&&d.set){d.set.call(e, ${jsonEncode(value)});} else {e.value=${jsonEncode(value)};}
          e.dispatchEvent(new Event('input',{bubbles:true})); e.dispatchEvent(new Event('change',{bubbles:true}));})();''',
        );
        if (a['submit'] == true) {
          await _navigate(
            () => controller.runJavaScript('''
            (function(){var e=window.__muiEl; if(!e) return;
            ['keydown','keypress','keyup'].forEach(function(t){e.dispatchEvent(new KeyboardEvent(t,{key:'Enter',code:'Enter',keyCode:13,which:13,bubbles:true}));});
            if(e.form){ if(e.form.requestSubmit) e.form.requestSubmit(); else e.form.submit(); }})();'''),
            quick: true,
          );
        }
        return {...(await _read() as Map), 'typed_secret': name};
      case 'capture_secret':
        // Saves a key the page shows (or the clipboard after a Copy click) as
        // a secret. The AI gets the name back, never the value.
        final name = SecretStore.normalize((a['secret'] ?? a['name'] ?? '').toString());
        if (name.isEmpty)
          return {'ok': false, 'error': 'Give secret: the env var name to save it as, e.g. OPENROUTER_API_KEY.'};
        String? value;
        if (a['clipboard'] == true) {
          value = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
        } else {
          final el = await _locate(a);
          if (el == null) return {'ok': false, 'error': 'Element not found. Call read first and use its numbers.'};
          final raw = await controller.runJavaScriptReturningResult(
            "(function(){var e=window.__muiEl; if(!e) return ''; return (e.value||e.innerText||e.textContent||'').trim();})()",
          );
          value = raw is String ? (raw.startsWith('"') ? jsonDecode(raw) as String : raw) : '$raw';
        }
        value = value?.trim();
        if (value == null || value.length < 8 || value.contains(' ')) {
          return {
            'ok': false,
            'error':
                'No key-like text there. Point at the element that shows the key, or click its Copy button and use clipboard: true.',
          };
        }
        await SecretStore.instance.save(name, value);
        _say('Saved the key');
        return {
          'ok': true,
          'saved': name,
          'length': value.length,
          'note': 'Saved as \$$name. It is in the env of new commands.',
        };
      case 'handoff':
        // The user does this step themselves; the AI waits.
        final reason = (a['text'] ?? '').toString().trim();
        final secs = ((a['seconds'] as num?)?.toInt() ?? 600).clamp(30, 1800);
        final r = await _waitForUser(
          reason.isEmpty ? 'Finish this step in the browser' : reason,
          Duration(seconds: secs),
        );
        final page = await _read();
        return {
          ...(page is Map ? page : const {}),
          'handoff': r,
          'note': switch (r) {
            'done' => 'The user finished the step in the browser. Read the page and continue.',
            'cancelled' => 'The user declined. Ask how they want to continue; do not hand over again right away.',
            _ => 'The user did not finish in time. Tell them in one line and ask if they want to try again.',
          },
        };
      case 'scroll':
        final dy = (a['dy'] as num?)?.toInt() ?? 600;
        _say(dy < 0 ? 'Scrolling up' : 'Scrolling down');
        await controller.runJavaScript('window.scrollBy({top: $dy, behavior: "smooth"});');
        await Future.delayed(const Duration(milliseconds: 500));
        return _read();
      case 'back':
        _say('Going back');
        await _navigate(() => controller.goBack(), quick: true);
        return _read();
    }
    return {'ok': false, 'error': 'Unknown action $action'};
  }

  void _say(String s) {
    action = s;
    notifyListeners();
  }

  String _short(Object? t) {
    final s = (t ?? '').toString().trim();
    if (s.isEmpty) return 'element';
    return '“${s.length > 28 ? '${s.substring(0, 28)}…' : s}”';
  }

  Future<void> _navigate(Future<void> Function() go, {bool quick = false}) async {
    _load = Completer<void>();
    await go();
    try {
      // A click may not navigate at all; give it a moment either way.
      await _load!.future.timeout(Duration(milliseconds: quick ? 1500 : 20000));
      await Future.delayed(const Duration(milliseconds: 350));
    } catch (_) {}
  }

  Future<void> _moveTo(Map el) async {
    final x = (el['x'] as num?)?.toDouble();
    final y = (el['y'] as num?)?.toDouble();
    if (x == null || y == null) return;
    cursor = Offset(x.clamp(0.02, 0.98), y.clamp(0.02, 0.98));
    notifyListeners();
    await Future.delayed(const Duration(milliseconds: 700));
  }

  Future<void> _press() async {
    pressing = true;
    notifyListeners();
    await Future.delayed(const Duration(milliseconds: 220));
    pressing = false;
    notifyListeners();
  }

  Future<dynamic> _js(String code) async {
    var r = await controller.runJavaScriptReturningResult(code);
    for (var i = 0; i < 2 && r is String; i++) {
      try {
        r = jsonDecode(r);
      } catch (_) {
        break;
      }
    }
    return r;
  }

  Future<Map?> _locate(Map<String, dynamic> a) async {
    final idx = (a['index'] as num?)?.toInt();
    final text = (a['text'] ?? '').toString();
    final r = await _js(
      '''
      (function(){var e=null; var idx=${idx ?? -1}; var t=${jsonEncode(text.toLowerCase())};
      if(idx>=0){e=document.querySelector('[data-mui-idx="'+idx+'"]');}
      if(!e&&t){var all=document.querySelectorAll('a,button,input,textarea,select,[role=button],[onclick],label,summary');
        for(var i=0;i<all.length;i++){var s=(all[i].innerText||((all[i].type=='password'||all[i].hasAttribute('data-mui-secret'))?'':all[i].value)||all[i].placeholder||all[i].getAttribute('aria-label')||'').toLowerCase();
        if(s.indexOf(t)>=0){e=all[i];break;}}}
      if(!e) return JSON.stringify(null);
      e.scrollIntoView({block:'center',inline:'center'}); window.__muiEl=e;
      var b=e.getBoundingClientRect();
      return JSON.stringify({x:(b.left+b.width/2)/window.innerWidth, y:(b.top+b.height/2)/window.innerHeight,
        text:(e.innerText||((e.type=='password'||e.hasAttribute('data-mui-secret'))?'':e.value)||e.placeholder||e.getAttribute('aria-label')||e.tagName).trim().slice(0,60)});})();''',
    );
    if (r is Map) {
      await Future.delayed(const Duration(milliseconds: 250));
      return r;
    }
    return null;
  }

  Future<Object> _read() async {
    final r = await _js(r'''
      (function(){var out=[]; var n=0;
      var all=document.querySelectorAll('a[href],button,input,textarea,select,[role=button],[onclick],summary');
      for(var i=0;i<all.length&&out.length<80;i++){var e=all[i]; var b=e.getBoundingClientRect();
        if(b.width<2||b.height<2) continue; var st=getComputedStyle(e); if(st.visibility=='hidden'||st.display=='none') continue;
        e.setAttribute('data-mui-idx', n);
        var secret=(e.type=='password'||e.hasAttribute('data-mui-secret'));
        var label=(e.innerText||(secret?(e.value?'[filled]':''):e.value)||e.placeholder||e.getAttribute('aria-label')||e.getAttribute('title')||e.name||'').trim().replace(/\s+/g,' ').slice(0,80);
        var item={i:n, tag:e.tagName.toLowerCase(), text:label};
        if(e.type) item.type=e.type; if(e.href) item.href=e.href.slice(0,120);
        out.push(item); n++;}
      var txt=(document.body?document.body.innerText:'').replace(/\n{3,}/g,'\n\n').slice(0,5000);
      return JSON.stringify({ok:true, url:location.href, title:document.title, text:txt, elements:out});})();''');
    return r is Map ? r : {'ok': true, 'url': url, 'title': title, 'text': '', 'elements': []};
  }
}
