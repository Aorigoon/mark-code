import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/theme/app_theme.dart';
import 'core/theme/theme_controller.dart';
import 'core/theme/ui_style.dart';
import 'features/shell/bootstrap_gate.dart';
import 'features/shell/home_shell.dart';
import 'features/splash/splash_screen.dart';

class TermooxApp extends StatefulWidget {
  const TermooxApp({super.key});

  @override
  State<TermooxApp> createState() => _TermooxAppState();
}

class _TermooxAppState extends State<TermooxApp> with WidgetsBindingObserver {
  final _theme = ThemeController.instance;
  bool? _light;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _theme.addListener(_apply);
    _theme.load();
    UiStyle.instance.load();
    _light = _theme.resolveLight(WidgetsBinding.instance.platformDispatcher.platformBrightness);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _theme.removeListener(_apply);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() => _apply();

  void _apply() {
    final l = _theme.resolveLight(WidgetsBinding.instance.platformDispatcher.platformBrightness);
    if (l == _light) return;
    _light = l;
    setState(() {});
    // Colors are read from AppColors getters, so every element must rebuild.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      void rebuild(Element e) {
        e.markNeedsBuild();
        e.visitChildren(rebuild);
      }

      (context as Element).visitChildren(rebuild);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = buildMuiTheme();
    return MaterialApp(
      title: 'Mark',
      debugShowCheckedModeBanner: false,
      theme: t,
      darkTheme: t,
      themeMode: _light == true ? ThemeMode.light : ThemeMode.dark,
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        final light = _light == true;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: (light ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light).copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: Colors.transparent,
          ),
          child: MediaQuery(
            // Keep text at a calm size even when the phone's font scale is large.
            data: mq.copyWith(textScaler: mq.textScaler.clamp(minScaleFactor: 0.9, maxScaleFactor: 1.0)),
            child: child!,
          ),
        );
      },
      // No login screen (Zain, 24 Dec): the app opens straight on the main
      // screen. BootstrapGate still prepares the Linux workspace once.
      home: const SplashGate(child: BootstrapGate(child: HomeShell())),
    );
  }
}
