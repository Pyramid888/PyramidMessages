import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import 'data/engine.dart';
import 'data/store.dart';
import 'theme/one_ui.dart';
import 'ui/chat_page.dart';
import 'ui/conversations_page.dart';

final navKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState(Engine.create());
  await state.init();
  runApp(BulleApp(state));
}

class BulleApp extends StatefulWidget {
  final AppState state;
  const BulleApp(this.state, {super.key});
  @override
  State<BulleApp> createState() => _BulleAppState();
}

class _BulleAppState extends State<BulleApp> with WidgetsBindingObserver {
  StreamSubscription? _open;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.state.addListener(_rebuild);
    _open = widget.state.engine.openAddress.listen(_openAddress);
    if (Platform.isIOS) {
      const iosChannel = MethodChannel('fr.lastapps.bulle/ios');
      iosChannel.setMethodCallHandler((call) async {
        if (call.method != 'openMessagingURL' || call.arguments is! String) return;
        final address = (call.arguments as String).trim();
        if (address.isEmpty) return;
        final key = await widget.state.engine.keyFor(address);
        final nav = navKey.currentState;
        if (nav == null) return;
        nav.popUntil((route) => route.isFirst);
        nav.push(MaterialPageRoute(
          builder: (_) => ChatPage(state: widget.state, address: address, key_: key),
        ));
      });
    }
  }

  void _rebuild() => setState(() {});

  Future<void> _openAddress(String addr) async {
    final key = await widget.state.engine.keyFor(addr);
    final nav = navKey.currentState;
    if (nav == null) return;
    nav.popUntil((r) => r.isFirst);
    nav.push(MaterialPageRoute(builder: (_) => ChatPage(state: widget.state, address: addr, key_: key)));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) async {
    if (s == AppLifecycleState.resumed) {
      final st = widget.state;
      await st.engine.onResume();
      st.isDefault = await st.engine.isDefaultSmsApp();
      await st.engine.flushQueue();
      await st.refresh();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.state.removeListener(_rebuild);
    _open?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.state;
    OneUi.materialStyle = st.uiStyle == 'material';
    final mode = {'light': ThemeMode.light, 'dark': ThemeMode.dark}[st.themeMode] ?? ThemeMode.system;
    // Material You : couleurs tirées du fond d'écran (Android 12+), sinon palette bleue de repli.
    return DynamicColorBuilder(builder: (light, dark) {
      OneUi.dynLight = light?.harmonized();
      OneUi.dynDark = dark?.harmonized();
      return MaterialApp(
        navigatorKey: navKey,
        title: 'PyramidMessages',
        debugShowCheckedModeBanner: false,
        theme: OneUi.theme(false),
        darkTheme: OneUi.theme(true),
        themeMode: mode,
        builder: (c, child) {
          final dark = Theme.of(c).brightness == Brightness.dark;
          SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
          ));
          return MediaQuery(
            data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(st.textScale)),
            child: child!,
          );
        },
        home: ConversationsPage(state: st),
      );
    });
  }
}

/// Demande les autorisations SMS / contacts / notifications. Retourne vrai si SMS accordé.
Future<bool> requestSmsPermissions() async {
  final r = await [
    Permission.sms,
    Permission.contacts,
    Permission.notification,
  ].request();
  return r[Permission.sms]?.isGranted ?? false;
}
