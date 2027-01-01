import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:karmify/core/categories.dart';
import 'package:karmify/core/statement.dart';
import 'package:karmify/data/models.dart';
import 'package:karmify/data/statement_import.dart';
import 'package:karmify/data/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Store store;
  late Directory dir;

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    dir = await Directory.systemTemp.createTemp('karmify_import');
    await databaseFactory.setDatabasesPath(dir.path);
    store = await Store.open();
  });
  tearDown(() async => databaseFactory.deleteDatabase('${dir.path}/karmify.db'));

  /// Lines as (day, rupees with minus for money out, text), starting at 10,000.
  Statement hdfc(List<(int, int, String)> lines, {int from = 10000}) {
    var b = from * 100;
    return Statement(bank: 'HDFC', last4: '4321', rows: [
      for (final (d, a, t) in lines)
        StatementRow(date: DateTime(2026, 12, d), amount: a.abs() * 100, debit: a < 0, narration: t, balance: b += a * 100, checked: true),
    ]);
  }

  String upi(String name, int n, [String note = 'UPI', String? vpa]) => 'UPI-$name-${vpa ?? '${name.replaceAll(' ', '')}@YBL'}-YESB0YBLUPI-${633500000000 + n}-$note';
  const fresh = Account(name: 'HDFC', kind: AccountKind.bank, last4: '4321');
  Account bank() => store.accounts.firstWhere((a) => a.last4 == '4321');

  test('a first import: names in the note, a new account, the bank\'s balance', () async {
    await store.savePerson(const Person('rahul', 'Rahul'));
    final s = hdfc([(1, -450, upi('SHARMA DHABA', 1, 'DINNER RAHUL')), (2, -60, upi('CANTEEN', 2)), (5, 8000, 'NEFT CR-SBIN0004343-HOME-ME-SBIN326339123456')]);
    final imp = await store.review(s, fresh);
    expect([for (final i in imp.items) i.place], [Place.moneyIn, Place.ask, Place.filled]);

    final r = await store.saveImport(imp);
    expect((r.added, r.completed, r.unsorted, r.balanced), (3, 0, 1, true));
    expect(store.accountBalance[bank().id], 1749000);
    expect(store.balances['rahul'], 22500);
    final dinner = store.txns.firstWhere((t) => t.counterparty == 'Sharma Dhaba');
    expect((dinner.note, dinner.category, dinner.reference, dinner.hasTime), ('dinner ### me rahul', SpendCategory.food, '633500000001', false));
    expect(store.untagged.single.counterparty, 'Canteen');
  });

  test('importing it again adds nothing, and a longer one only what is new', () async {
    final lines = [(1, -450, upi('SHARMA DHABA', 1)), (2, -60, upi('CANTEEN', 2)), (2, -60, 'POS 416021XXXXXX4321 CANTEEN')];
    await store.saveImport(await store.review(hdfc(lines), fresh));
    final again = await store.review(hdfc(lines), bank());
    expect(again.toSave, isEmpty);
    expect(again.items.every((i) => i.imported), isTrue);
    final longer = await store.review(hdfc([...lines, (9, -10, upi('XEROX', 3))]), bank());
    expect(longer.newCount, 1);
    await store.saveImport(longer);
    expect(store.txns.length, 4);
    expect(store.accountBalance[bank().id], 942000);
  });

  test('payments made with Karmify are completed, not added twice', () async {
    final id = await store.saveAccount(fresh);
    final mine = await store.recordManual(amount: 45000, note: 'dinner ### me rahul', payee: 'Sharma', at: DateTime(2026, 12, 1, 23, 50), source: 'pin', accountId: id);
    await store.recordManual(amount: 6000, note: 'chai', at: DateTime(2026, 12, 2, 9), accountId: id);
    // The bank books the late one a day after.
    final imp = await store.review(hdfc([(2, -450, upi('SHARMA DHABA', 1)), (2, -60, upi('CANTEEN', 2)), (2, -60, upi('CANTEEN', 3))]), bank());
    expect((imp.completes, imp.newCount), (2, 1));
    await store.saveImport(imp);
    expect(store.txns.length, 3);
    final t = store.txns.firstWhere((t) => t.id == mine.id);
    expect((t.reference, t.byPin, t.note, t.counterparty, t.at), ('633500000001', false, 'dinner ### me rahul', 'Sharma', mine.at));
    expect(store.balances['rahul'], 22500);
  });

  test('two payments of the same amount with different UPI numbers stay two', () async {
    final id = await store.saveAccount(fresh);
    await store.recordManual(amount: 6000, note: 'chai', reference: '999900000001', at: DateTime(2026, 12, 2, 9), accountId: id);
    final imp = await store.review(hdfc([(2, -60, upi('CANTEEN', 2))]), bank());
    expect(imp.newCount, 1);
  });

  test('one answer sorts the shop, and the next statement fills it in', () async {
    final imp = await store.review(hdfc([(1, -100, upi('HOSTEL CANTEEN', 1)), (3, -80, upi('HOSTEL CANTEEN', 2)), (4, -500, upi('XYZ TRADERS', 3))]), fresh);
    final q = imp.questions;
    expect([for (final g in q) g.length], [1, 2]);
    imp.answer(q[1], ['me', 'rahul'], about: 'snacks', category: SpendCategory.food);
    await store.saveImport(imp);
    expect(store.balances['rahul'], 9000);

    // SBI cuts the name.
    final sbi = Statement(bank: 'SBI', last4: '0917', rows: [StatementRow(date: DateTime(2026, 12, 10), amount: 9000, debit: true, narration: 'UPI/DR/633500000009/HOSTEL C/YESB/hostelcant/UPI', balance: 100000)]);
    final next = await store.review(sbi, const Account(name: 'SBI', kind: AccountKind.bank, last4: '0917'));
    final i = next.items.single;
    expect((i.place, i.people.join(' '), i.about, i.why), (Place.filled, 'me rahul', 'snacks', 'Same as the last 2 times'));
  });

  test('a friend paying you back settles what they owe', () async {
    await store.savePerson(const Person('rahul', 'Rahul Kumar'));
    final imp = await store.review(hdfc([(1, -300, upi('PIZZA', 1, 'PIZZA RAHUL')), (2, 150, upi('RAHUL KUMAR', 2, 'share', 'rahul.k@okicici'))]), fresh);
    expect(imp.items.first.person, 'rahul');
    await store.saveImport(imp);
    expect(store.balances['rahul'], 0);
    expect(store.person('rahul').vpa, 'rahul.k@okicici');
    expect(store.monthStats(DateTime(2026, 12)).mine, 15000);
  });

  test('paying a friend back when you owe them', () async {
    await store.savePerson(const Person('amit', 'Amit Singh'));
    await store.theyPaid('amit', 20000, 'auto');
    final imp = await store.review(hdfc([(5, -200, upi('AMIT SINGH', 1))]), fresh);
    expect((imp.items.single.place, imp.items.single.person), (Place.filled, 'amit'));
    await store.saveImport(imp);
    expect(store.balances['amit'], 0);
  });

  test('cash, a card bill and a move between two banks are transfers', () async {
    final cash = await store.saveAccount(const Account(name: 'Cash', kind: AccountKind.cash));
    final card = await store.saveAccount(const Account(name: 'Rupay', kind: AccountKind.card, opening: -350000));
    final sbi = await store.saveAccount(const Account(name: 'SBI', kind: AccountKind.bank, last4: '0917'));
    await store.addIncome(accountId: sbi, amount: 100000, from: 'Self', at: DateTime(2026, 12, 4, 12));
    await databaseFactory.openDatabase('${dir.path}/karmify.db').then((db) => db.update('txns', {'reference': '633500000004'}));

    final s = hdfc([(1, -2000, 'ATW-416021XXXXXX4321-S1ANMU12-MUMBAI'), (2, -3500, upi('CRED CLUB', 2, 'bill', 'CRED.CLUB@AXISB')), (4, -1000, upi('ME', 4))]);
    await store.saveImport(await store.review(s, fresh));
    expect(store.txns.every((t) => t.isTransfer), isTrue);
    expect(store.txns.length, 3);
    final b = store.accountBalance;
    expect((b[cash], b[card], b[sbi], b[bank().id]), (200000, 0, 100000, 350000));

    // The card's own statement has the bill payment too.
    final c = await store.review(
        Statement(bank: 'HDFC', card: true, rows: [StatementRow(date: DateTime(2026, 12, 3), amount: 350000, debit: false, narration: 'CREDIT CARD PAYMENT')]), store.account(card)!);
    expect(c.items.single.place, Place.known);
  });

  test('undo puts everything back', () async {
    final id = await store.saveAccount(const Account(name: 'HDFC', kind: AccountKind.bank, last4: '4321', opening: 500000));
    final mine = await store.recordManual(amount: 45000, note: 'dinner ### me rahul', at: DateTime(2026, 12, 1, 20), source: 'pin', accountId: id);
    final before = (store.txns.map((t) => t.toRow().toString()).toList(), store.balances.toString(), store.accountBalance.toString());
    final imp = await store.review(hdfc([(1, -450, upi('SHARMA', 1)), (2, -90, upi('CAFE', 2, 'coffee')), (3, 50, upi('X', 3))]), bank());
    imp.answer(imp.questions.single, ['me', 'zoya']);
    final r = await store.saveImport(imp);
    expect((store.txns.length, store.people.containsKey('zoya')), (3, true));
    await r.undo();
    expect(store.txns.single.id, mine.id);
    expect((store.txns.map((t) => t.toRow().toString()).toList(), store.balances.toString(), store.accountBalance.toString()).toString(), before.toString());
    expect(store.people.containsKey('zoya'), isFalse);
    // It can be imported again.
    expect((await store.review(imp.statement, bank())).newCount, 2);
  });

  test('an older statement does not change today\'s balance', () async {
    await store.saveImport(await store.review(hdfc([(20, -100, upi('A SHOP', 1))]), fresh));
    expect(store.accountBalance[bank().id], 990000);
    await store.saveImport(await store.review(hdfc([(2, -40, upi('B SHOP', 2))], from: 20000), bank()));
    expect(store.accountBalance[bank().id], 990000);
    await store.recordManual(amount: 1000, note: 'chai', accountId: bank().id, at: DateTime(2026, 12, 25));
    expect(store.accountBalance[bank().id], 989000);
  });

  test('lines you leave out are not saved, and removed ones can come back', () async {
    final s = hdfc([(1, -100, upi('A SHOP', 1)), (2, -50, upi('B SHOP', 2))]);
    final imp = await store.review(s, fresh);
    imp.toggleSkip(imp.items.first);
    await store.saveImport(imp);
    expect(store.txns.length, 1);
    expect(store.accountBalance[bank().id], 985000, reason: 'still what the bank says');
    await store.deleteTxn(store.txns.single);
    expect((await store.review(s, bank())).newCount, 2);
  });

  test('money sent to a friend is not split with them', () async {
    await store.savePerson(const Person('rahul', 'Rahul Kumar'));
    final imp = await store.review(hdfc([(1, -300, upi('RAHUL KUMAR', 1, 'dinner rahul'))]), fresh);
    final i = imp.items.single;
    expect((i.place, i.guess?.people.join(' '), i.about), (Place.ask, 'rahul', 'dinner'));
    imp.settleWith([i], 'rahul');
    await store.saveImport(imp);
    expect(store.balances['rahul'], 30000);
    expect(store.txns.single.note, 'Paid back Rahul Kumar');
  });

  test('people from your notes are offered, added with one tap, and undone', () async {
    final s = hdfc([(1, -450, upi('SHARMA DHABA', 1, 'DINNER RAHUL AMIT')), (4, -320, upi('SHARMA DHABA', 2, 'LUNCH ME RAHUL')), (6, -960, upi('PIZZA POINT', 3, 'PIZZA ME PRIYA KARAN'))]);
    final imp = await store.review(s, fresh);
    List<ImportItem> about(String note) => imp.questions.firstWhere((q) => q.first.text.note == note);
    expect(imp.questions, hasLength(3), reason: 'nothing is filled in for people it has never seen');

    final lunch = about('LUNCH ME RAHUL');
    expect((lunch.first.guess!.people.join(' '), lunch.first.guess!.fresh.join(' '), lunch.first.about), ('me rahul', 'rahul', 'lunch'));
    imp.answer(lunch, lunch.first.guess!.people);

    // Rahul is known now, Amit isn't: still three people, still a question.
    final dinner = about('DINNER RAHUL AMIT');
    expect(dinner.first.guess!.people, ['me', 'rahul', 'amit']);
    imp.acceptSuggestions();
    expect(imp.questions, isEmpty);

    final r = await store.saveImport(imp);
    expect({for (final e in store.balances.entries) e.key: e.value}, {'rahul': 16000 + 15000, 'amit': 15000, 'priya': 32000, 'karan': 32000});
    expect(store.people['priya']!.name, 'Priya');
    await r.undo();
    expect((store.txns.length, store.people.length), (0, 0));
  });

  test('"use all" only accepts suggestions you could see', () async {
    final imp = await store.review(hdfc([(1, -450, upi('SHARMA DHABA', 1, 'DINNER RAHUL AMIT')), (4, -320, upi('SHARMA DHABA', 2, 'LUNCH ME RAHUL')), (6, -60, upi('CANTEEN', 3))]), fresh);
    expect([for (final q in imp.questions) q.first.payee], ['Sharma Dhaba', 'Canteen', 'Sharma Dhaba'], reason: 'the one with a suggestion first');
    expect(imp.suggested, 1);
    imp.acceptSuggestions();
    expect((imp.questions.first.first.text.note, imp.suggested), ('DINNER RAHUL AMIT', 1), reason: 'new, so it waits for you');
  });

  test('changing an answer changes what it learned', () async {
    final imp = await store.review(hdfc([(1, -100, upi('CAFE', 1)), (2, -100, upi('CAFE', 2))]), fresh);
    imp.split(imp.questions.single);
    final a = imp.questions.first;
    imp.answer(a, ['me', 'rahul']);
    imp.answer(a, const []);
    expect(imp.questions.single.single.guess!.people, isEmpty);
  });

  test('a payment made after the statement was downloaded still counts', () async {
    final a = await store.saveAccount(const Account(name: 'HDFC Savings', kind: AccountKind.bank));
    await store.recordManual(amount: 7000, note: 'chai', accountId: a, at: DateTime(2026, 12, 5, 21));
    final r = await store.saveImport(await store.review(hdfc([(5, -100, upi('SHOP', 1))]), store.account(a)!));
    expect(store.accountBalance[a], 990000 - 7000);
    expect(store.account(a)!.last4, '4321');
    await r.undo();
    expect(store.account(a)!.last4, isNull);
  });

  test('a long statement and a long history stay quick', () async {
    final past = [
      for (var i = 0; i < 1500; i++)
        Txn(id: i + 1, at: DateTime(2026, 6, 1).add(Duration(hours: i)), amount: 5000 + i, isDebit: true, source: 'app', counterparty: 'Shop number ${i % 300}', note: 'x ### me rahul', category: SpendCategory.food),
    ];
    final s = hdfc([for (var i = 0; i < 300; i++) (1 + i % 28, -(10 + i), upi('SHOP NUMBER ${i % 200}', i + 1))], from: 1000000);
    final t = Stopwatch()..start();
    final imp = StatementImport(statement: s, account: fresh, txns: past, people: const [Person('rahul', 'Rahul')], accounts: const [], balances: const {}, imported: const {});
    final read = t.elapsedMilliseconds;
    t.reset();
    imp.answer([imp.items.first], const []);
    imp.questions;
    debugPrint('reviewing took $read ms, an answer ${t.elapsedMilliseconds} ms');
    expect(read, lessThan(4000));
    expect(t.elapsedMilliseconds, lessThan(1500));
  });

  test('an old database gets the new parts', () async {
    await store.recordManual(amount: 1000, note: 'chai');
    final path = '${dir.path}/karmify.db';
    final db = await databaseFactory.openDatabase(path);
    await db.execute('DROP TABLE imported');
    await db.execute('ALTER TABLE txns DROP COLUMN narration');
    await db.setVersion(3);
    await db.close();
    store = await Store.open();
    expect(store.txns.single.note, 'chai');
    expect((await store.review(hdfc([(1, -1, upi('A', 1))]), fresh)).newCount, 1);
  });
}
