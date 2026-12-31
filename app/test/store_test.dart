import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:karmify/data/models.dart';
import 'package:karmify/data/store.dart';
import 'package:karmify/platform/upi.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// What ends up saved, for the answers and receipts that arrive late or twice.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const app = UpiApp('test.superapp', 'Super', null);

  late Store store;
  late Directory dir;
  String? raw;
  var pinSeen = false;
  var late = <Map<String, Object?>>[];

  setUp(() async {
    raw = null;
    pinSeen = false;
    late = [];
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(const MethodChannel('karmify/upi'), (c) async => switch (c.method) {
          'pay' => <String, Object?>{'resultCode': raw == null ? 0 : -1, 'raw': raw},
          'pinEntered' => pinSeen,
          'lateReplies' => late,
          _ => null,
        });
    m.setMockMethodCallHandler(SystemChannels.platform, (c) async => null);
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    dir = await Directory.systemTemp.createTemp('karmify_store');
    await databaseFactory.setDatabasesPath(dir.path);
    store = await Store.open();
  });
  tearDown(() async => databaseFactory.deleteDatabase('${dir.path}/karmify.db'));

  var tick = 0;
  PendingPayment draft([String vpa = 'shop@okaxis']) => PendingPayment(
      30000, 'dinner ### me rahul amit', 'Shop', vpa, DateTime.fromMillisecondsSinceEpoch(DateTime.now().millisecondsSinceEpoch + tick++),
      via: 'Super', app: app.package);

  test('editing a payment that was removed meanwhile leaves no one owing', () async {
    final t = await store.recordManual(amount: 30000, note: 'dinner ### me rahul');
    await store.deleteTxn(t);
    expect(await store.edit(t, 'dinner ### me rahul amit'), isNull);
    expect(store.txns, isEmpty);
    expect(store.owedToMe, 0);
  });

  test('editing keeps what the app confirmed meanwhile', () async {
    final opened = await store.recordManual(amount: 30000, note: 'dinner', source: 'pin');
    await store.confirm(opened, reference: '435911802276');
    final t = await store.edit(opened, 'dinner ### me rahul');
    expect((t?.source, t?.reference), ('app', '435911802276'));
  });

  test('the same receipt shared twice is saved once', () async {
    final at = DateTime(2026, 12, 26, 13, 10);
    for (final ref in ['435911802276', null]) {
      final r = Txn(at: at, amount: ref == null ? 5000 : 9000, isDebit: true, source: 'receipt', counterparty: 'Canteen', reference: ref);
      await store.saveReceipt(r, 'chai');
      await store.saveReceipt(r, 'chai ### me rahul');
    }
    expect(store.txns.length, 2);
    expect(store.balances['rahul'], 2500 + 4500);
  });

  test('a payment you said failed is saved when the app says it was paid', () async {
    raw = 'Status=SUCCESS&ApprovalRefNo=435911802276';
    final p = draft();
    // "It failed" was tapped while the app was still open.
    final going = store.startUpiPayment(p, app: app);
    await Future<void>.delayed(Duration.zero);
    await store.dropPending(p);
    final h = await going;
    expect(h.status, UpiStatus.success);
    expect(store.txns.length, 1);
    expect(store.txns.single.reference, '435911802276');
    expect(store.waiting, isEmpty);
  });

  test('a late "failed" removes what was saved from the PIN', () async {
    pinSeen = true;
    final p = draft();
    await store.startUpiPayment(p, app: app);
    expect(store.txns.single.byPin, true);
    late = [
      {'id': p.startedAt.millisecondsSinceEpoch, 'link': 'upi://pay?pa=shop@okaxis&am=300', 'resultCode': -1, 'raw': 'Status=FAILURE&responseCode=U30'}
    ];
    await store.readLateReplies();
    expect(store.txns, isEmpty);
    expect(store.owedToMe, 0);
  });

  test('a late "paid" confirms what was saved from the PIN, once', () async {
    pinSeen = true;
    final p = draft();
    await store.startUpiPayment(p, app: app);
    late = [
      {'id': p.startedAt.millisecondsSinceEpoch, 'link': 'upi://pay?pa=shop@okaxis&am=300', 'resultCode': -1, 'raw': 'Status=SUCCESS&ApprovalRefNo=435911802276'}
    ];
    await store.readLateReplies();
    await store.readLateReplies();
    expect(store.txns.single.source, 'app');
    expect(store.txns.single.reference, '435911802276');
  });

  test('a shop you marked yourself is saved from the PIN too', () async {
    pinSeen = true;
    await store.setShop('me@upi', true);
    await store.startUpiPayment(draft('me@upi'), app: app);
    expect(store.txns.length, 1);
    expect(store.waiting, isEmpty);
  });

  test('a shop\'s name in broken text does not hide its link', () {
    final qr = parseUpiQr('upi://pay?pa=shop@okaxis&pn=Caf%E9%20Goa&am=120');
    expect((qr?.vpa, qr?.amount), ('shop@okaxis', 12000));
    expect(qr!.name, contains('Goa'));
  });
}
