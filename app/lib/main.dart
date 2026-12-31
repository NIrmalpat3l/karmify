import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'data/store.dart';
import 'platform/upi.dart';
import 'ui/pay_request_screen.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';
import 'ui/widgets.dart';

/// [args] are only set when another app's checkout opened Karmify.
Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  final store = await Store.open();
  runApp(KarmifyApp(store: store, request: PayRequest.fromArgs(args)));
}

class KarmifyApp extends StatelessWidget {
  const KarmifyApp({super.key, required this.store, this.request});
  final Store store;
  final PayRequest? request;

  @override
  Widget build(BuildContext context) => StoreScope(
        store: store,
        child: ValueListenableBuilder(
          valueListenable: store.appearance,
          builder: (_, mode, _) => KarmifyLook(
            mode: mode,
            home: request == null ? const Shell() : PayRequestScreen(request!),
          ),
        ),
      );
}

/// The app's frame: light or dark, and phone bars to match.
class KarmifyLook extends StatelessWidget {
  const KarmifyLook({super.key, required this.home, this.mode = ThemeMode.system});
  final Widget home;
  final ThemeMode mode;

  static final _light = karmifyTheme(Brightness.light), _dark = karmifyTheme(Brightness.dark);

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Karmify',
        debugShowCheckedModeBanner: false,
        theme: _light,
        darkTheme: _dark,
        themeMode: mode,
        // At once: a slow fade would show half the screen in the old colours.
        themeAnimationDuration: Duration.zero,
        builder: (context, child) {
          final icons = Theme.of(context).brightness == Brightness.dark ? Brightness.light : Brightness.dark;
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle(
              statusBarColor: Colors.transparent,
              statusBarIconBrightness: icons,
              systemNavigationBarColor: Colors.transparent,
              systemNavigationBarContrastEnforced: false,
              systemNavigationBarIconBrightness: icons,
            ),
            child: ThemeKeeper(child: child!),
          );
        },
        home: home,
      );
}
