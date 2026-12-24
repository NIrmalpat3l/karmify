import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'data/store.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';
import 'ui/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: K.bg,
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  final store = await Store.open();
  runApp(KarmifyApp(store: store));
}

class KarmifyApp extends StatelessWidget {
  const KarmifyApp({super.key, required this.store});
  final Store store;

  @override
  Widget build(BuildContext context) => StoreScope(
        store: store,
        child: MaterialApp(
          title: 'Karmify',
          debugShowCheckedModeBanner: false,
          theme: karmifyTheme(),
          home: const Shell(),
        ),
      );
}
