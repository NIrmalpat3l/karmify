import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:karmify/data/models.dart';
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
  var pinSeen = false;
  String? raw; // what the app answers to a link, often nothing

  // The phone side: the QR is handed over and nothing else happens.
  void phone(WidgetTester tester) {
    final m = tester.binding.defaultBinaryMessenger;
    m.setMockMethodCallHandler(const MethodChannel('karmify/upi'), (c) async => switch (c.method) {
          'returnAccess' => {'screens': comesBack, 'front': comesBack},
          'remind' => null,
          'pinEntered' => pinSeen,
          'pay' => <String, Object?>{'resultCode': 0, 'raw': raw},
          'lateReplies' => <Object?>[],
          _ => true,
        });
    m.setMockMethodCallHandler(SystemChannels.platform, (c) async => null);
  }

  PendingPayment draft() =>
      PendingPayment(30000, 'dinner ### me rahul amit', 'Shop', 'shop@okaxis', DateTime.now(), via: 'GPay', app: gpay.package);
  Future<Handoff> pay(PendingPayment p, {bool inside = false}) => store.payInsideApp(p, app: gpay);

  Future<void> show(WidgetTester tester, {bool cold = false, Launch? launch, bool wait = true}) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    phone(tester);
    final p = draft();
    await tester.runAsync(() async {
      databaseFactory = databaseFactoryFfiNoIsolate;
      dir = await Directory.systemTemp.createTemp('karmify_test');
      await databaseFactory.setDatabasesPath(dir.path);
      store = await Store.open();
      if (cold) await pay(p);
    });
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(StoreScope(
      store: store,
      child: MaterialApp(navigatorKey: nav, home: const Scaffold(body: Text('home'))),
    ));
    nav.currentState!.push(WaitingScreen.route(p, launch: cold ? null : launch ?? pay));
    if (wait) return settle(tester);
    await tester.pump(); // builds the screen, then lets it arrive
    await tester.pump(const Duration(milliseconds: 400));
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

  testWidgets('shows which app is opening before it opens', (tester) async {
    var opened = false;
    await show(tester, launch: (p, {bool inside = false}) {
      opened = true;
      return pay(p);
    }, wait: false);
    expect(find.text('Opening GPay'), findsOneWidget);
    expect(opened, false);
    await settle(tester);
    expect(opened, true);
    expect(find.text('Waiting for your payment'), findsOneWidget);
  });

  testWidgets('comes back to the question, not to Opening', (tester) async {
    await show(tester);
    leaveAndReturn(tester);
    await tester.pump(); // the first frame after coming back
    expect(find.text('Did it go through?'), findsOneWidget);
    expect(find.text('Opening GPay'), findsNothing);
    await settle(tester);
    expect(find.text('Did it go through?'), findsOneWidget);
  });

  testWidgets('a declined shop payment can be paid inside the app', (tester) async {
    final how = <bool>[];
    await show(tester, launch: (p, {bool inside = false}) async {
      how.add(inside);
      if (inside) return pay(p);
      return (opened: true, filled: true, status: UpiStatus.failure, txn: null);
    });
    expect(find.text('GPay declined it'), findsOneWidget);
    await tester.tap(find.text('Pay inside GPay'));
    await settle(tester);
    expect(how, [false, true]);
    expect(find.text('Waiting for your payment'), findsOneWidget);
    expect(store.waiting.length, 1);
  });

  testWidgets('a payment the app wrongly called failed can still be saved', (tester) async {
    await show(tester, launch: (p, {bool inside = false}) async =>
        (opened: true, filled: true, status: UpiStatus.failure, txn: null));
    await tester.tap(find.text('It did go through'));
    await tester.tap(find.text('It did go through')); // double tap
    await settle(tester);
    expect(find.byType(DoneScreen), findsOneWidget);
    expect(store.txns.length, 1);
    expect(store.balances['rahul'], 10000);
  });

  testWidgets('keeps paying inside once the link was declined', (tester) async {
    final how = <bool>[];
    await show(tester, launch: (p, {bool inside = false}) async {
      how.add(inside);
      if (inside) return pay(p);
      return (opened: true, filled: true, status: UpiStatus.failure, txn: null);
    });
    await tester.tap(find.text('Pay inside GPay'));
    await settle(tester);
    await tester.tap(find.text('It failed'));
    await settle(tester);
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(how, [false, true, true]);
  });

  testWidgets('offers paying inside when the app said nothing about the link', (tester) async {
    final how = <bool>[];
    await show(tester, launch: (p, {bool inside = false}) async {
      how.add(inside);
      final h = await pay(p);
      return inside ? h : (opened: true, filled: true, status: UpiStatus.unknown, txn: null);
    });
    await tester.tap(find.text('It failed'));
    await settle(tester);
    expect(find.text('Try again'), findsOneWidget);
    await tester.tap(find.text('Pay inside GPay'));
    await settle(tester);
    expect(how, [false, true]);
  });

  testWidgets('leaving before the app opens starts nothing', (tester) async {
    var opened = false;
    Future<Handoff> launch(PendingPayment p, {bool inside = false}) {
      opened = true;
      return pay(p);
    }

    await show(tester, launch: launch, wait: false);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive); // Home
    await settle(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
    expect(opened, false);
    expect(find.text('Payment not started'), findsOneWidget);
    expect(store.waiting, isEmpty);
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(opened, true);
  });

  testWidgets('going back before the app opens starts nothing', (tester) async {
    var opened = false;
    await show(tester, launch: (p, {bool inside = false}) {
      opened = true;
      return pay(p);
    }, wait: false);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.binding.handlePopRoute(); // Back, just before it would open
    await settle(tester);
    expect(opened, false);
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('a tap right after an automatic save still ends on Home', (tester) async {
    final reply = Completer<UpiStatus>();
    await show(tester, launch: (p, {bool inside = false}) async {
      await pay(p);
      await reply.future;
      final t = await store.confirmPending(p); // what a success reply does
      return (opened: true, filled: true, status: UpiStatus.success, txn: t);
    });
    leaveAndReturn(tester);
    reply.complete(UpiStatus.success);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(store.txns.length, 1);
    await tester.tap(find.text('Not sure yet, ask me on Home'));
    await settle(tester);
    expect(find.text('home'), findsOneWidget);
    expect(find.byType(DoneScreen), findsNothing);
    expect(find.byType(WaitingScreen), findsNothing);
    expect(store.txns.length, 1);
  });

  testWidgets('a payment saved from its receipt is not asked about again', (tester) async {
    await show(tester);
    final p = store.waiting.single;
    await tester.runAsync(() async {
      await store.recordManual(amount: p.amount, note: p.note, payee: p.payee); // reloads
      await store.dropPending(p);
      expect(await store.confirmPending(p), isNull);
    });
    await settle(tester);
    expect(store.waiting, isEmpty);
    expect(store.balances['rahul'], 10000);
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
    await show(tester, cold: true);
    await tester.tap(find.text('It failed'));
    await settle(tester);
    expect(find.text('Try again'), findsNothing);
    expect(find.text('Close'), findsOneWidget);
  });

  testWidgets('saves by itself when the phone saw the PIN', (tester) async {
    comesBack = pinSeen = true;
    addTearDown(() => comesBack = pinSeen = false);
    await show(tester);
    leaveAndReturn(tester);
    await tester.pump(); // the first frame after coming back
    expect(find.text('Checking your payment'), findsOneWidget);
    expect(find.text('Did it go through?'), findsNothing);
    await settle(tester);
    expect(find.byType(DoneScreen), findsOneWidget);
    expect(find.text('Saved, not confirmed'), findsOneWidget);
    expect(find.text('Paid with GPay'), findsNothing);
    expect(find.textContaining('You entered your UPI PIN'), findsOneWidget);
    expect(store.waiting, isEmpty);
    expect(store.txns.single.unsure, true);
    expect(store.txns.single.via, 'GPay');
    expect(store.balances['rahul'], 10000);

    await tester.tap(find.text('Done')); // seen, and left as it is
    await settle(tester);
    expect(find.text('home'), findsOneWidget);
    expect(store.txns.single.unsure, false);
    expect(store.balances['rahul'], 10000);
  });

  testWidgets('a payment saved from the PIN can still be marked as failed', (tester) async {
    comesBack = pinSeen = true;
    addTearDown(() => comesBack = pinSeen = false);
    await show(tester);
    leaveAndReturn(tester);
    await settle(tester);
    await tester.tap(find.text('It failed'));
    await tester.tap(find.text('It failed'), warnIfMissed: false); // double tap
    await settle(tester);
    expect(find.text('Payment didn\'t go through'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(store.txns, isEmpty);
    expect(store.balances['rahul'], 0);
  });

  testWidgets('asks when no PIN was seen', (tester) async {
    comesBack = true;
    addTearDown(() => comesBack = false);
    await show(tester);
    leaveAndReturn(tester);
    await settle(tester);
    expect(find.text('Did it go through?'), findsOneWidget);
    expect(store.txns, isEmpty);
  });

  testWidgets('an empty reply from the app is settled by the PIN too', (tester) async {
    comesBack = pinSeen = true;
    addTearDown(() => comesBack = pinSeen = false);
    await show(tester, launch: (p, {bool inside = false}) => store.startUpiPayment(p, app: gpay));
    leaveAndReturn(tester);
    await settle(tester);
    expect(store.txns.length, 1);
    expect(store.waiting, isEmpty);
    expect(find.byType(DoneScreen), findsOneWidget);
  });

  for (final odd in ['Status=SUCCESS&responseCode=ZM', 'Status=SUBMITTED&responseCode=']) {
    testWidgets('asks after "$odd", even when the PIN was seen', (tester) async {
      comesBack = pinSeen = true;
      raw = odd;
      addTearDown(() => (comesBack = pinSeen = false, raw = null));
      await show(tester, launch: (p, {bool inside = false}) => store.startUpiPayment(p, app: gpay));
      leaveAndReturn(tester);
      await settle(tester);
      expect(find.text('Did it go through?'), findsOneWidget);
      expect(store.txns, isEmpty);
      expect(store.waiting.length, 1);
    });
  }

  testWidgets('turning on usage access does not answer the question', (tester) async {
    await show(tester);
    leaveAndReturn(tester);
    await settle(tester);
    expect(find.text('Did it go through?'), findsOneWidget);
    comesBack = pinSeen = true;
    addTearDown(() => comesBack = pinSeen = false);
    leaveAndReturn(tester);
    await settle(tester);
    expect(find.text('Did it go through?'), findsOneWidget);
    expect(store.txns, isEmpty);
  });

  testWidgets('a receipt being read counts for more than the PIN', (tester) async {
    comesBack = pinSeen = true;
    addTearDown(() => comesBack = pinSeen = false);
    await show(tester);
    store.receiptComing = true;
    leaveAndReturn(tester);
    await settle(tester);
    expect(store.txns, isEmpty);
    expect(store.waiting.length, 1);
  });

  testWidgets('a receipt completes a payment saved from the PIN', (tester) async {
    comesBack = pinSeen = true;
    addTearDown(() => comesBack = pinSeen = false);
    await show(tester);
    final p = store.waiting.single;
    leaveAndReturn(tester);
    await settle(tester);
    await tester.runAsync(() => store.saveReceipt(
        Txn(at: DateTime.now(), amount: 30000, isDebit: true, source: 'receipt', counterparty: 'Ramesh', reference: '435911802276'),
        'dinner ### me rahul amit', pending: p));
    await settle(tester);
    final t = store.txns.single;
    expect((t.reference, t.source, t.byPin), ('435911802276', 'receipt', false));
    expect(store.balances['rahul'], 10000);
  });

  testWidgets('"It did go through" does not save it twice', (tester) async {
    await show(tester, launch: (p, {bool inside = false}) async => (opened: true, filled: true, status: UpiStatus.failure, txn: null));
    await tester.runAsync(() => store.recordManual(amount: 30000, note: 'dinner ### me rahul amit', payee: 'Shop', vpa: 'shop@okaxis'));
    await settle(tester);
    expect(find.byType(WaitingScreen), findsNothing); // it was saved after all
    expect(store.txns.length, 1);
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

  testWidgets('a payment saved from the PIN fits a small phone with large text', (tester) async {
    comesBack = pinSeen = true;
    addTearDown(() => comesBack = pinSeen = false);
    await show(tester);
    tester.view.physicalSize = const Size(960, 1700);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    leaveAndReturn(tester);
    await settle(tester);
    expect(find.byType(DoneScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.text('Done')).bottom, lessThan(1700 / 3));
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
  leave(tester);
  comeBack(tester);
}

void leave(WidgetTester tester) {
  for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
    tester.binding.handleAppLifecycleStateChanged(s);
  }
}

void comeBack(WidgetTester tester) {
  for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
    tester.binding.handleAppLifecycleStateChanged(s);
  }
}

/// The arc never stops while waiting, so pumpAndSettle can't be used. Real
/// time in between lets the database answer.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 18; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}
