import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:karmify/data/store.dart';
import 'package:karmify/platform/upi.dart';
import 'package:karmify/ui/done_screen.dart';
import 'package:karmify/ui/theme.dart';
import 'package:karmify/ui/waiting_screen.dart';
import 'package:karmify/ui/widgets.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const gpay = UpiApp('com.google.android.apps.nbu.paisa.user', 'GPay', null);

void main() {
  setUpAll(() => plainFonts = true);

  late Store store;
  late Directory dir;
  var comesBack = false;

  // The phone side: the QR is handed over and nothing else happens.
  void phone(WidgetTester tester) {
    final m = tester.binding.defaultBinaryMessenger;
    m.setMockMethodCallHandler(const MethodChannel('karmify/upi'), (c) async => switch (c.method) {
          'returnAccess' => {'screens': comesBack, 'front': comesBack},
          'remind' => null,
          _ => true,
        });
    m.setMockMethodCallHandler(SystemChannels.platform, (c) async => null);
  }

  Future<Handoff> pay() => store.payInsideApp(
      amount: 30000, note: 'dinner ### me rahul amit', payee: 'Shop', vpa: 'shop@okaxis', app: gpay);

  Future<void> show(WidgetTester tester, {bool retry = true}) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    phone(tester);
    late Handoff h;
    await tester.runAsync(() async {
      databaseFactory = databaseFactoryFfiNoIsolate;
      dir = await Directory.systemTemp.createTemp('karmify_test');
      await databaseFactory.setDatabasesPath(dir.path);
      store = await Store.open();
      h = await pay();
    });
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(StoreScope(
      store: store,
      child: MaterialApp(navigatorKey: nav, home: const Scaffold(body: Text('home'))),
    ));
    nav.currentState!.push(WaitingScreen.route(h.payment, opened: h.opened, filled: h.filled, retry: retry ? pay : null));
    await settle(tester);
  }

  testWidgets('asks once you are back, then saves the split once', (tester) async {
    await show(tester);
    expect(find.text('Waiting for your payment'), findsOneWidget);
    expect(find.text('Rahul will owe you'), findsOneWidget);

    leaveAndReturn(tester);
    await settle(tester);
    expect(find.text('Did it go through?'), findsOneWidget);

    await tester.tap(find.text('It went through'));
    await tester.tap(find.text('It went through')); // double tap
    await settle(tester);
    expect(find.byType(DoneScreen), findsOneWidget);
    expect(store.txns.length, 1);
    expect(store.waiting, isEmpty);
    expect(store.balances['rahul'], 10000);
  });

  testWidgets('a failed payment saves nothing and can be tried again', (tester) async {
    await show(tester);
    await tester.tap(find.text('It failed'));
    await settle(tester);
    expect(find.text('Payment didn\'t go through'), findsOneWidget);
    expect(store.waiting, isEmpty);
    expect(store.txns, isEmpty);

    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(find.text('Waiting for your payment'), findsOneWidget);
    expect(store.waiting.length, 1);
    leaveAndReturn(tester);
    await settle(tester);
    expect(find.text('Did it go through?'), findsOneWidget);
  });

  testWidgets('not sure keeps the payment for Home', (tester) async {
    await show(tester);
    await tester.tap(find.textContaining('Not sure yet'));
    await settle(tester);
    expect(find.text('home'), findsOneWidget);
    expect(find.byType(WaitingScreen), findsNothing);
    expect(store.waiting.length, 1);
  });

  testWidgets('closes when a shared receipt settles the payment', (tester) async {
    await show(tester);
    await tester.runAsync(() => store.dropPending(store.waiting.single));
    await settle(tester);
    expect(find.byType(WaitingScreen), findsNothing);
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('no Try again when Karmify was closed meanwhile', (tester) async {
    await show(tester, retry: false);
    await tester.tap(find.text('It failed'));
    await settle(tester);
    expect(find.text('Try again'), findsNothing);
    expect(find.text('Close'), findsOneWidget);
  });

  testWidgets('offers to come back by itself only until it is set up', (tester) async {
    comesBack = false;
    await show(tester);
    expect(find.textContaining('come back by itself'), findsNothing); // not while paying
    leaveAndReturn(tester);
    await settle(tester);
    expect(find.textContaining('come back by itself'), findsOneWidget);

    comesBack = true; // turned on in the phone's Settings
    leaveAndReturn(tester);
    await settle(tester);
    expect(find.textContaining('come back by itself'), findsNothing);
    comesBack = false;
  });

  testWidgets('fits a small phone with large text', (tester) async {
    await show(tester);
    tester.view.physicalSize = const Size(960, 1700);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    leaveAndReturn(tester);
    await settle(tester);
    expect(tester.takeException(), isNull);
  });
}

void leaveAndReturn(WidgetTester tester) {
  for (final s in [
    AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused,
    AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(s);
  }
}

/// The arc never stops while waiting, so pumpAndSettle can't be used. Real
/// time in between lets the database answer.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}
