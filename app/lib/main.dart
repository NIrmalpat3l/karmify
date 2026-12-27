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
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: K.bg,
    systemNavigationBarIconBrightness: Brightness.light,
  ));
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
        child: MaterialApp(
          title: 'Karmify',
          debugShowCheckedModeBanner: false,
          theme: karmifyTheme(),
          home: request == null ? const Shell() : PayRequestScreen(request!),
        ),
      );
}
