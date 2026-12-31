import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:karmify/data/models.dart';
import 'package:karmify/data/store.dart';
import 'package:karmify/platform/upi.dart';
import 'package:karmify/ui/pay_request_screen.dart';
import 'package:karmify/ui/theme.dart';
import 'package:karmify/ui/waiting_screen.dart';
import 'package:karmify/ui/widgets.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'waiting_screen_test.dart' show comeBack, leave, settle;

/// A made-up shop's checkout link, signed and with fields Karmify doesn't know.
const link = 'upi://pay?pa=shop.test@okbank&pn=Test%20Foods&tr=ORDER1&am=249.00&cu=INR&mc=5812&mode=04&orgid=000000&sign=abc%2Bd%2F==';

void main() {
  setUpAll(() => plainFonts = true);

  late Store store;
  late List<MethodCall> calls;
  late Object? Function() answer;
  var pinSeen = false;
  var lateAnswers = <Map<String, Object?>>[];

  /// [leaves] is false when the UPI app never comes to the front.
  Future<void> open(WidgetTester tester, {String uri = link, bool leaves = true, bool restored = false, Future<void> Function(Store s)? before}) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    calls = [];
    pinSeen = false;
    answer = () => {'resultCode': -1, 'raw': 'txnId=T1&responseCode=00&Status=SUCCESS&ApprovalRefNo=435911802276'};
    Upi.forgetApps();
    final m = tester.binding.defaultBinaryMessenger;
    m.setMockMethodCallHandler(const MethodChannel('karmify/upi'), (c) async {
      calls.add(c);
      return switch (c.method) {
        'apps' => [
            {'package': 'test.superapp', 'label': 'Super', 'icon': null},
          ],
        'returnAccess' => {'screens': true, 'front': true},
        'pay' => await () {
            if (leaves) {
              leave(tester);
              Timer(const Duration(milliseconds: 50), () => comeBack(tester)); // after its answer
            }
            return Future.value(answer());
          }(),
        'lateReplies' => () {
            final all = lateAnswers;
            lateAnswers = [];
            return all;
          }(),
        'pinEntered' => pinSeen,
        _ => null,
      };
    });
    m.setMockMethodCallHandler(SystemChannels.platform, (c) async => null);
    await tester.runAsync(() async {
      databaseFactory = databaseFactoryFfiNoIsolate;
      final dir = await Directory.systemTemp.createTemp('karmify_test');
      await databaseFactory.setDatabasesPath(dir.path);
      store = await Store.open();
      await before?.call(store);
    });
    await tester.pumpWidget(StoreScope(
      store: store,
      child: MaterialApp(home: PayRequestScreen(PayRequest(uri, 'Test Foods App', restored: restored))),
    ));
    await settle(tester);
  }

  Future<void> payWithSuper(WidgetTester tester) async {
    await tester.tap(find.text('Pay ₹249 with UPI app'));
    await settle(tester);
    await tester.tap(find.text('Super'));
    await settle(tester);
  }

  Iterable<MethodCall> of(String method) => calls.where((c) => c.method == method);

  testWidgets('passes the link on unchanged, saves, and goes back to the shop', (tester) async {
    await open(tester);
    expect(find.text('Pay Test Foods App'), findsOneWidget);
    expect(find.text('Set by Test Foods App'), findsOneWidget);
    expect(find.text('Already paid'), findsNothing);
    await payWithSuper(tester);

    expect((of('pay').single.arguments as Map)['uri'], link);
    expect((of('pay').single.arguments as Map)['package'], 'test.superapp');
    expect((of('finishRequest').single.arguments as Map)['say'], 'Saved in Karmify');
    expect(of('remind'), isEmpty, reason: 'it must not bring Karmify in front of the shop');
    final t = store.txns.single;
    expect((t.amount, t.counterparty, t.reference, t.source), (24900, 'Test Foods', '435911802276', 'app'));
    expect(store.waiting, isEmpty);
  });

  testWidgets('opens at the top, with the amount in view', (tester) async {
    await open(tester);
    tester.view.physicalSize = const Size(1080, 1800); // too short to fit it all
    await settle(tester);
    final page = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    expect(page.maxScrollExtent, greaterThan(0));
    expect(page.pixels, 0);
    await tester.enterText(find.byType(TextField).at(1), 'uber to the station'); // guesses another category
    await settle(tester);
    expect(page.pixels, lessThan(1)); // only the categories moved
  });

  testWidgets('a declined payment saves nothing and still goes back', (tester) async {
    await open(tester);
    answer = () => {'resultCode': -1, 'raw': 'Status=FAILURE&responseCode=U30'};
    await payWithSuper(tester);
    expect((of('finishRequest').single.arguments as Map)['say'], isNull);
    expect(store.txns, isEmpty);
    expect(store.waiting, isEmpty);
  });

  testWidgets('no clear answer and no PIN: Home asks later', (tester) async {
    await open(tester);
    answer = () => {'resultCode': 0, 'raw': null};
    await payWithSuper(tester);
    expect((of('finishRequest').single.arguments as Map)['say'], 'Karmify will ask if it went through');
    expect(store.txns, isEmpty);
    expect(store.waiting.single.app, 'test.superapp');
  });

  // A slow phone may take a second or more to show the UPI app.
  for (final ms in [100, 1200]) {
    testWidgets('an app that answers $ms ms before it opens does not end the payment', (tester) async {
      await open(tester, leaves: false);
      answer = () {
        Timer(Duration(milliseconds: ms), () => leave(tester));
        return {'resultCode': 0, 'raw': null};
      };
      await payWithSuper(tester);
      await settle(tester);
      expect(of('finishRequest'), isEmpty);

      pinSeen = true;
      comeBack(tester);
      await settle(tester);
      expect((of('finishRequest').single.arguments as Map)['say'], 'Saved in Karmify, not confirmed');
      expect(store.txns.single.unsure, true);
    });
  }

  testWidgets('"submitted" is asked about, even after the PIN', (tester) async {
    await open(tester);
    pinSeen = true;
    answer = () => {'resultCode': -1, 'raw': 'Status=SUBMITTED&txnId=T1'};
    await payWithSuper(tester);
    expect((of('finishRequest').single.arguments as Map)['say'], 'Karmify will ask if it went through');
    expect(store.txns, isEmpty);
    expect(store.waiting.single.ask, true);
    await tester.runAsync(store.settleWaiting); // the next time you open Karmify
    expect(store.txns, isEmpty);
  });

  testWidgets('going back while paying ends the checkout, not a second payment', (tester) async {
    await open(tester, leaves: false);
    answer = () => Completer<Object?>().future; // never answers
    await payWithSuper(tester);
    leave(tester);
    comeBack(tester);
    await settle(tester);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.byType(WaitingScreen), findsOneWidget);
    expect(of('finishRequest').length, 1);
    expect(of('pay').length, 1);
    expect(store.waiting.length, 1);
  });

  testWidgets('without an amount in the link, it says to type it', (tester) async {
    await open(tester, leaves: false, uri: 'upi://pay?pa=shop.test@okbank&pn=Test%20Foods&mc=5812');
    answer = () => Completer<Object?>().future;
    await tester.enterText(find.byType(TextField).first, '80');
    await tester.pump();
    await tester.tap(find.text('Pay ₹80 with UPI app'));
    await settle(tester);
    await tester.tap(find.text('Super'));
    await settle(tester);
    expect(find.textContaining('Type ₹80 in Super'), findsOneWidget);
  });

  testWidgets('a personal ID is not called a shop', (tester) async {
    await open(tester, uri: 'upi://pay?pa=9876543210@ybl&pn=Test&am=249');
    expect(find.text('Shop'), findsNothing);
    expect(find.text('Pay ₹249 with UPI app'), findsOneWidget);
  });

  group('after Android closed the checkout window', () {
    PendingPayment started() =>
        PendingPayment(24900, 'lunch', 'Test Foods', 'shop.test@okbank', DateTime.now(), via: 'Super', app: 'test.superapp');
    Future<void> begin(Store s) => s.startUpiPayment(started(), app: const UpiApp('test.superapp', 'Super', null), request: link);

    testWidgets('it saves the payment instead of offering it again', (tester) async {
      await open(tester, restored: true, leaves: false, before: (s) async {
        // Empty reply, no PIN seen yet: it's left waiting.
        answer = () => {'resultCode': 0, 'raw': null};
        await begin(s);
        expect(s.waiting.length, 1);
        pinSeen = true;
      });
      expect(find.textContaining('Pay ₹'), findsNothing);
      expect(of('finishRequest').length, 1);
      expect(store.txns.length, 1);
    });

    testWidgets('it uses the answer that came meanwhile, not the PIN', (tester) async {
      await open(tester, restored: true, leaves: false, before: (s) async {
        answer = () => {'resultCode': 0, 'raw': null};
        final payment = started();
        await s.startUpiPayment(payment, app: const UpiApp('test.superapp', 'Super', null), request: link);
        pinSeen = true;
        lateAnswers = [
          {'id': payment.startedAt.millisecondsSinceEpoch, 'link': link, 'resultCode': -1, 'raw': 'Status=FAILURE&responseCode=U30'}
        ];
      });
      expect(of('finishRequest').length, 1);
      expect(store.txns, isEmpty);
      expect(store.waiting, isEmpty);
    });

    testWidgets('it closes when Karmify already dealt with it', (tester) async {
      await open(tester, restored: true);
      expect(find.textContaining('Pay ₹'), findsNothing);
      expect(of('finishRequest').length, 1);
    });
  });

  testWidgets('an app that is gone leads back to the choice', (tester) async {
    await open(tester, leaves: false);
    answer = () => throw PlatformException(code: 'NO_APP');
    await payWithSuper(tester);
    expect(of('finishRequest'), isEmpty);
    expect(find.byType(WaitingScreen), findsNothing);
    expect(find.text('Pay ₹249 with UPI app'), findsOneWidget);
    expect(store.waiting, isEmpty);
  });

  testWidgets('closing it goes back without paying', (tester) async {
    await open(tester);
    await tester.tap(find.bySemanticsLabel('Close'));
    await settle(tester);
    expect(of('finishRequest').length, 1);
    expect(of('pay'), isEmpty);
  });

  testWidgets('says so when the link can\'t be read', (tester) async {
    await open(tester, uri: 'upi://pay?am=10');
    expect(find.textContaining('can\'t read this payment'), findsOneWidget);
    await tester.tap(find.text('Go back'));
    await settle(tester);
    expect(of('finishRequest').length, 1);
  });

  testWidgets('two open windows save a payment once', (tester) async {
    await open(tester);
    await tester.runAsync(() async {
      final p = PendingPayment(30000, 'dinner ### me rahul amit', 'Shop', 'shop@okaxis', DateTime(2026, 12, 27, 13, 5));
      await store.payInsideApp(p, app: const UpiApp('test.superapp', 'Super', null));
      final other = await Store.open(); // the second window
      expect(other.waiting.length, 1);
      final both = await Future.wait([store.confirmPending(p), other.confirmPending(p)]);
      expect(both.nonNulls.length, 1);
      await other.refresh();
      expect(other.txns.length, 1);
      expect(other.waiting, isEmpty);
    });
    await settle(tester);
  });

  testWidgets('remembers which IDs are shops', (tester) async {
    await open(tester);
    await tester.runAsync(() async {
      await store.setShop('Kirana@okhdfcbank', true);
      final other = await Store.open();
      expect(other.isShop('kirana@OKHDFCBANK'), true);
      await other.setShop('kirana@okhdfcbank', false);
      await store.refresh();
      expect(store.isShop('kirana@okhdfcbank'), false);
    });
    await settle(tester);
  });
}

