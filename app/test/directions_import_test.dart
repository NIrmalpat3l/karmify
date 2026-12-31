import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:karmify/core/statement.dart';
import 'package:karmify/data/models.dart';
import 'package:karmify/data/statement_import.dart';
import 'package:karmify/data/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// What happens in Karmify when a statement's money in and out got mixed up.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Store store;
  late Directory dir;

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    dir = await Directory.systemTemp.createTemp('karmify_directions');
    await databaseFactory.setDatabasesPath(dir.path);
    store = await Store.open();
  });
  tearDown(() async => databaseFactory.deleteDatabase('${dir.path}/karmify.db'));

  String upi(String name, int n, [String note = 'UPI']) => 'UPI-$name-${name.replaceAll(' ', '')}@YBL-YESB0YBLUPI-${633500000000 + n}-$note';
  final lines = [(1, -450, upi('SHARMA DHABA', 1)), (2, -60, upi('CANTEEN', 2)), (3, 150, upi('RAHUL KUMAR', 3)), (5, 8000, 'NEFT CR-SBIN0004343-HOME-ME-SBIN326339123456')];

  /// [flip]: money out read as money in, as it was before.
  Statement read(List<(int, int, String)> lines, {bool flip = false, bool balance = false, bool sure = true}) {
    var b = 1000000;
    return Statement(bank: 'HDFC', last4: '4321', rows: [
      for (final (d, a, t) in lines)
        StatementRow(date: DateTime(2026, 12, d), amount: a.abs() * 100, debit: flip ? false : a < 0, narration: t, balance: balance ? b += a * 100 : null, checked: balance ? true : null, sure: sure),
    ]);
  }

  const fresh = Account(name: 'HDFC', kind: AccountKind.bank, last4: '4321', opening: 1000000);
  Account bank() => store.accounts.firstWhere((a) => a.last4 == '4321');
  int left() => store.accountBalance[bank().id]!;

  test('reading it again puts wrong ones right, without adding any', () async {
    for (final balance in [false, true]) {
      await store.wipe();
      await store.saveImport(await store.review(read(lines, flip: true, balance: balance), fresh));
      expect(store.txns.where((t) => t.isIncome).length, 4);

      final imp = await store.review(read(lines, balance: balance), bank());
      expect((imp.newCount, imp.completes, imp.fixes), (0, 0, 2), reason: 'balance $balance');
      expect([for (final i in imp.items) if (i.wrong != null) i.place], [Place.ask, Place.ask]);
      final r = await store.saveImport(imp);
      expect((r.added, r.completed, r.fixed), (0, 0, 2));
      expect(store.txns.length, 4);
      expect(store.txns.where((t) => t.isPayment).map((t) => t.amount), unorderedEquals([45000, 6000]));
      expect(left(), 1000000 - 45000 - 6000 + 15000 + 800000);

      // And then there's nothing left to do.
      final again = await store.review(read(lines, balance: balance), bank());
      expect(again.toSave, isEmpty);

      await r.undo();
      expect(store.txns.where((t) => t.isIncome).length, 4);
      expect((await store.review(read(lines, balance: balance), bank())).fixes, 2);
    }
  });

  test('a wrong one that settled what a friend owed is undone too', () async {
    await store.savePerson(const Person('canteen', 'Canteen', vpa: 'canteen@ybl'));
    await store.theyPaid('canteen', -30000, 'lent');
    final wrong = await store.review(read(lines, flip: true), fresh);
    wrong.settleWith([wrong.items.firstWhere((i) => i.payee == 'Canteen')], 'canteen');
    await store.saveImport(wrong);
    expect(store.balances['canteen'], 24000);
    await store.saveImport(await store.review(read(lines), bank()));
    expect(store.balances['canteen'], 30000);
  });

  test('paying someone and getting the same back on one day are two payments', () async {
    final both = [(1, -100, upi('RAHUL KUMAR', 1)), (1, 100, upi('RAHUL KUMAR', 2))];
    await store.saveImport(await store.review(read([both.first]), fresh));
    final imp = await store.review(read(both), bank());
    expect((imp.newCount, imp.fixes, imp.toSave.single.row.debit), (1, 0, false));
  });

  test('a line that can\'t be told never overwrites a saved one', () async {
    await store.saveImport(await store.review(read(lines), fresh));
    final imp = await store.review(read(lines, flip: true, sure: false), bank());
    expect(imp.fixes, 0);
  });

  test('swapping one line, and all of them', () async {
    final imp = await store.review(read(lines, flip: true), fresh);
    expect(imp.at(Place.moneyIn).length, 4);
    imp.turn([imp.items.last]);
    expect(imp.items.last.row.debit, isTrue);
    expect(imp.at(Place.ask), [imp.items.last]);
    imp.answer([imp.items.last], const [], about: 'Dinner');
    imp.turnAll();
    expect([for (final i in imp.items.reversed) i.row.debit], [false, true, true, true]);
    imp.turnAll();
    expect([for (final i in imp.items.reversed) i.row.debit], [true, false, false, false]);
    imp.turn([imp.items[2]]);
    await store.saveImport(imp);
    expect(left(), 1000000 - 45000 - 6000 + 15000 + 800000);

    // The same PDF, still read the wrong way: what you said stays.
    final again = await store.review(read(lines, flip: true), bank());
    expect(again.toSave, isEmpty);
    expect([for (final i in again.items.reversed) i.row.debit], [true, true, false, false]);
    // One you got wrong can still be turned.
    again.turn([again.items.last]);
    expect((again.fixes, again.newCount), (1, 0));
    again.turn([again.items.last]);
    expect(again.toSave, isEmpty);
    again.turn([again.items.last]);
    await store.saveImport(again);
    expect(store.txns.length, 4);
    expect(left(), 1000000 + 45000 - 6000 + 15000 + 800000);
  });

  test('a bank account that was taken for a card becomes one', () async {
    await store.saveImport(await store.review(read(lines, flip: true), const Account(name: 'Credit card', kind: AccountKind.card, last4: '4321')));
    final imp = await store.review(read(lines), bank());
    expect(imp.corrected?.label, 'HDFC ••4321');
    final r = await store.saveImport(imp);
    expect((bank().name, bank().kind, store.accounts.length), ('HDFC', AccountKind.bank, 1));
    expect((await store.review(read(lines), bank())).corrected, isNull);
    await r.undo();
    expect((bank().name, bank().kind), ('Credit card', AccountKind.card));
    // Not one you pay with yourself.
    await store.recordManual(amount: 5000, note: 'chai', accountId: bank().id!, at: DateTime(2026, 12, 20));
    expect((await store.review(read(lines), bank())).corrected, isNull);
  });

  // ---------- UPI apps ----------

  Statement app(List<(int, int, String)> lines) => Statement(app: true, last4: '4321', rows: [
        for (final (d, a, t) in lines) StatementRow(date: DateTime(2026, 12, d), amount: a.abs() * 100, debit: a < 0, narration: t, time: const Duration(hours: 20)),
      ]);
  String gpay(String head, int n, String account) => '$head UPI Transaction ID: ${633500000000 + n} $account';

  test('a UPI app\'s payments go to the accounts they came from', () async {
    await store.saveAccount(fresh);
    final sbi = await store.saveAccount(const Account(name: 'SBI', kind: AccountKind.bank, last4: '0917'));
    final imp = await store.review(
        app([
          (1, -450, gpay('Paid to Sharma Dhaba', 1, 'Paid by HDFC Bank 4321')),
          (2, -60, gpay('Paid to Canteen', 2, 'Paid by State Bank of India 0917')),
          (3, -70, gpay('Paid to Canteen', 3, 'Paid by ICICI Bank 5555')),
          (4, -500, gpay('Self transfer to SBI 0917', 4, 'Paid by HDFC Bank 4321')),
        ]),
        bank());
    expect([for (final a in imp.newAccounts.values) a.label], ['ICICI ••5555']);
    final r = await store.saveImport(imp);
    final icici = store.accounts.firstWhere((a) => a.last4 == '5555');
    expect([for (final t in store.txns.reversed) (t.accountId, t.toAccountId, t.kind)],
        [(bank().id, null, TxnKind.payment), (sbi, null, TxnKind.payment), (icici.id, null, TxnKind.payment), (bank().id, sbi, TxnKind.transfer)]);
    await r.undo();
    expect((store.accounts.length, store.txns.length), (2, 0));
  });

  test('the bank\'s statement and the app\'s are the same payments', () async {
    await store.saveImport(await store.review(
        app([(1, -450, gpay('Paid to Sharma Dhaba', 1, 'Paid by HDFC Bank 4321 Note: dinner')), (2, -60, gpay('Paid to Canteen', 2, 'Paid by HDFC Bank 4321'))]), fresh));
    final imp = await store.review(read(lines), bank());
    expect((imp.newCount, imp.completes, imp.fixes), (2, 2, 0));
    await store.saveImport(imp);
    expect(store.txns.length, 4);
    // Both know them now.
    expect((await store.review(read(lines), bank())).toSave, isEmpty);
  });

  test('last month\'s payment is not mistaken for this month\'s', () async {
    await store.saveImport(await store.review(read([(1, -60, 'POS 416021XXXXXX4321 CANTEEN')]), fresh));
    final imp = await store.review(read([(2, -60, 'POS 416021XXXXXX4321 CANTEEN')]), bank());
    expect(imp.newCount, 1);
  });
}
