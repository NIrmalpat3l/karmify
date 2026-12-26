import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/categories.dart';
import '../core/ledger.dart';
import '../core/money.dart';
import '../core/note_parser.dart';
import '../platform/upi.dart';
import 'db.dart';
import 'models.dart';

/// App state. Everything is small enough to keep in memory; the database is
/// the source of truth and is reloaded after every change.
///
/// Karmify never reads SMS. Payments come from the UPI app's reply when you
/// pay through Karmify, or from what you record yourself.
class Store extends ChangeNotifier {
  Store._(this._db);
  final AppDb _db;

  List<Txn> txns = const [];
  List<Person> peopleList = const [];
  List<Entry> entries = const [];
  List<Account> accounts = const [];
  int? lastAccountId; // account used for the last payment

  /// Payments handed to a UPI app that nobody has confirmed yet, newest first.
  List<PendingPayment> waiting = const [];
  String? lastUpiApp; // package name of the app used last time

  static Future<Store> open() async {
    final s = Store._(await AppDb.open());
    await s._reload();
    return s;
  }

  // ---------- derived ----------

  Map<String, Person> get people => {for (final p in peopleList) p.key: p};

  Person person(String key) => people[key] ?? Person(key, displayName(key), color: key.hashCode.abs());

  /// Positive: they owe you. Negative: you owe them.
  Map<String, Paise> get balances {
    final b = <String, Paise>{for (final p in peopleList) p.key: 0};
    for (final e in entries) {
      b[e.person] = (b[e.person] ?? 0) + e.amount;
    }
    return b;
  }

  Paise get owedToMe => balances.values.where((v) => v > 0).fold(0, (a, v) => a + v);
  Paise get iOwe => -balances.values.where((v) => v < 0).fold(0, (a, v) => a + v);

  /// Payments that still need a note.
  List<Txn> get untagged => txns.where((t) => t.isPayment && t.isDebit && !t.tagged).toList();

  // ---------- accounts ----------

  List<Account> get activeAccounts => accounts.where((a) => !a.archived).toList();

  Account? account(int? id) {
    if (id == null) return null;
    for (final a in accounts) {
      if (a.id == id) return a;
    }
    return null;
  }

  /// The account whose saved last 4 digits are [last4].
  Account? accountEnding(String? last4) {
    if (last4 == null) return null;
    for (final a in activeAccounts) {
      if (a.last4 == last4) return a;
    }
    return null;
  }

  Map<int, Paise> get accountBalance => accountBalances(accounts, txns);

  /// Everything you have, minus what's due on credit cards.
  Paise get netWorth => activeAccounts.fold(0, (sum, a) => sum + (accountBalance[a.id] ?? 0));

  List<Txn> txnsFor(int accountId) => txns.where((t) => t.accountId == accountId || t.toAccountId == accountId).toList();

  /// The account a new payment should start from: the last one used, or the
  /// first one you have.
  int? get defaultAccountId {
    final active = activeAccounts;
    if (active.isEmpty) return null;
    return active.any((a) => a.id == lastAccountId) ? lastAccountId : active.first.id;
  }

  Future<int> saveAccount(Account a) async {
    final id = await _db.saveAccount(a);
    await _reload();
    return id;
  }

  /// Accounts with transactions are archived (hidden, history kept); empty
  /// ones are removed.
  Future<bool> removeAccount(Account a) async {
    final used = txns.any((t) => t.accountId == a.id || t.toAccountId == a.id);
    if (used) {
      await _db.saveAccount(Account(id: a.id, name: a.name, kind: a.kind, last4: a.last4, opening: a.opening, color: a.color, archived: true));
    } else {
      await _db.deleteAccount(a.id!);
    }
    if (lastAccountId == a.id) await _setLastAccount(null);
    await _reload();
    return used;
  }

  Future<void> restoreAccount(Account a) async {
    await _db.saveAccount(Account(id: a.id, name: a.name, kind: a.kind, last4: a.last4, opening: a.opening, color: a.color));
    await _reload();
  }

  Future<void> _setLastAccount(int? id) async {
    lastAccountId = id;
    await _db.setMeta('last_account', id?.toString());
  }

  Future<Txn> transfer({required int from, required int to, required Paise amount, String? note, DateTime? at}) async {
    final t = Txn(
      at: at ?? DateTime.now(),
      amount: amount,
      isDebit: true,
      source: 'manual',
      kind: TxnKind.transfer,
      accountId: from,
      toAccountId: to,
      note: note == null || note.trim().isEmpty ? null : note.trim(),
    );
    final id = await _db.insertTxn(t);
    await _reload();
    return Txn.fromRow(t.toRow()..['id'] = id);
  }

  Future<Txn> addIncome({required int accountId, required Paise amount, String? from, String? note, DateTime? at}) async {
    final t = Txn(
      at: at ?? DateTime.now(),
      amount: amount,
      isDebit: false,
      source: 'manual',
      kind: TxnKind.income,
      accountId: accountId,
      counterparty: from == null || from.trim().isEmpty ? null : from.trim(),
      note: note == null || note.trim().isEmpty ? null : note.trim(),
    );
    final id = await _db.insertTxn(t);
    await _reload();
    return Txn.fromRow(t.toRow()..['id'] = id);
  }

  Future<void> moveToAccount(Txn t, int? accountId) async {
    await _db.updateTxn(t.withAccount(accountId));
    if (accountId != null) await _setLastAccount(accountId);
    await _reload();
  }

  Future<void> deleteTxn(Txn t) async {
    await _db.deleteTxn(t.id!);
    await _reload();
  }

  /// What you spent per category in a month, largest first. With [mine],
  /// only your own share of split payments counts.
  List<({SpendCategory category, Paise amount, int count})> categorySpend(DateTime month, {bool mine = true}) {
    final sum = <SpendCategory, Paise>{}, n = <SpendCategory, int>{};
    for (final t in txns) {
      if (!t.isPayment || !t.isDebit || t.at.year != month.year || t.at.month != month.month) continue;
      final c = t.category ?? SpendCategory.other;
      final v = mine ? (t.tagged ? t.myShare : t.amount) : t.amount;
      if (v <= 0) continue;
      sum[c] = (sum[c] ?? 0) + v;
      n[c] = (n[c] ?? 0) + 1;
    }
    return [for (final e in sum.entries) (category: e.key, amount: e.value, count: n[e.key]!)]
      ..sort((a, b) => b.amount.compareTo(a.amount));
  }

  ({Paise spent, Paise mine, Paise fronted}) monthStats(DateTime month) {
    var spent = 0, mine = 0;
    for (final t in txns) {
      if (!t.isPayment || !t.isDebit || t.at.year != month.year || t.at.month != month.month) continue;
      spent += t.amount;
      mine += t.tagged ? t.myShare : t.amount;
    }
    return (spent: spent, mine: mine, fronted: spent - mine);
  }

  List<Entry> entriesFor(String key) => entries.where((e) => e.person == key).toList();

  // ---------- loading ----------

  Future<void> _reload() async {
    txns = await _db.txns();
    peopleList = await _db.people();
    entries = await _db.entries();
    accounts = await _db.accounts();
    lastAccountId = int.tryParse(await _db.meta('last_account') ?? '');
    waiting = PendingPayment.decodeList(await _db.meta('pending'));
    lastUpiApp = await _db.meta('last_upi_app');
    notifyListeners();
  }

  Future<void> _ensurePeople(Iterable<String> keys) async {
    var n = peopleList.length;
    final existing = people;
    for (final k in keys) {
      if (k == meKey || existing.containsKey(k)) continue;
      await _db.upsertPerson(Person(k, displayName(k), color: n++));
    }
  }

  // ---------- splitting ----------

  /// Attaches a note ("dinner ### me rahul amit") to a payment and writes the
  /// resulting shares. Re-tagging replaces the old split.
  Future<Txn> tag(Txn t, String note, {SpendCategory? category}) async {
    final parsed = parseNote(note, t.amount);
    await _ensurePeople(parsed.shares.map((s) => s.person));
    final updated = t.copyWith(
      note: note.trim(),
      myShare: parsed.myShare,
      category: category ?? t.category ?? guessCategory(description: parsed.description, payee: t.counterparty, vpa: t.vpa),
    );
    await _db.updateTxn(updated);
    await _db.replaceSplits(t.id!, [
      for (final s in parsed.shares)
        if (s.person != meKey)
          Entry(person: s.person, amount: s.paise, txnId: t.id, kind: 'split', at: t.at, memo: parsed.description),
    ]);
    await _reload();
    return updated;
  }

  /// Records a payment: one confirmed by a UPI app, or one you made
  /// elsewhere (cash, another app).
  Future<Txn> recordManual({
    required Paise amount,
    required String note,
    String? payee,
    String? vpa,
    String? via,
    DateTime? at,
    String source = 'manual',
    String? reference,
    int? accountId,
    SpendCategory? category,
  }) async {
    if (accountId != null) await _setLastAccount(accountId);
    final t = Txn(
      at: at ?? DateTime.now(),
      amount: amount,
      isDebit: true,
      source: source,
      counterparty: payee,
      vpa: vpa,
      via: via,
      reference: reference,
      accountId: accountId,
    );
    final id = await _db.insertTxn(t);
    return tag(Txn.fromRow(t.toRow()..['id'] = id), note, category: category);
  }

  // ---------- paying through a UPI app ----------

  /// Saves the note, opens [app] to pay, and reads its reply.
  /// - success: the split is saved right away
  /// - cancelled / failed: nothing is saved
  /// - no clear reply: kept as pending; Home asks whether it went through
  Future<({UpiStatus status, Txn? txn, PendingPayment payment})> startUpiPayment({
    required Paise amount,
    required String note,
    required String payee,
    required String vpa,
    UpiApp? app,
    int? accountId,
    SpendCategory? category,
    String? qrRaw,
  }) async {
    final p = PendingPayment(amount, note, payee, vpa, DateTime.now(), via: app?.label, accountId: accountId, category: category);
    await _wait(p);
    if (app != null) {
      await _db.setMeta('last_upi_app', app.package);
      lastUpiApp = app.package;
    }

    final uri = Upi.payUri(vpa: vpa, name: payee, amount: amount, note: parseNote(note, amount).description, qrRaw: qrRaw);
    // Shopping-style payments usually return on their own, with a result worth
    // waiting for, so step in later.
    await Upi.remind('Paid ${inr(amount)} to $payee?', 'Tap to save it in Karmify', app, settle: const Duration(seconds: 8));
    final r = await Upi.payWith(app, uri);
    switch (r.status) {
      case UpiStatus.success:
        await dropPending(p);
        final t = await recordManual(
          amount: amount,
          note: note,
          payee: payee,
          vpa: vpa,
          via: app?.label ?? 'UPI',
          at: p.startedAt,
          source: 'app',
          reference: r.reference,
          accountId: accountId,
          category: category,
        );
        return (status: r.status, txn: t, payment: p);
      case UpiStatus.cancelled:
      case UpiStatus.failure:
        await dropPending(p);
        return (status: r.status, txn: null, payment: p);
      case UpiStatus.submitted:
      case UpiStatus.unknown:
        return (status: r.status, txn: null, payment: p);
    }
  }

  /// The user says a pending payment went through. Null if it was already
  /// answered, so a double tap can't save it twice.
  Future<Txn?> confirmPending(PendingPayment p) async {
    if (!waiting.any((w) => w.startedAt == p.startedAt)) return null;
    await dropPending(p);
    return recordManual(amount: p.amount, note: p.note, payee: p.payee, vpa: p.vpa, via: p.via ?? 'UPI', at: p.startedAt, accountId: p.accountId, category: p.category);
  }

  /// Fallback when a UPI app refuses a payment started from Karmify: copy the
  /// UPI ID, open [app] so the user pays inside it, and keep the payment
  /// waiting so Home asks whether it went through. Apps that take a QR
  /// picture get one, and open with the payment filled in.
  Future<({bool opened, bool filled, PendingPayment payment})> payInsideApp({
    required Paise amount,
    required String note,
    required String payee,
    required String vpa,
    required UpiApp app,
    int? accountId,
    SpendCategory? category,
    String? qrRaw,
  }) async {
    final p = PendingPayment(amount, note, payee, vpa, DateTime.now(), via: app.label, accountId: accountId, category: category);
    await _wait(p);
    await Upi.remind('Paid ${inr(amount)} to $payee?', 'Tap to save it in Karmify', app);
    await _db.setMeta('last_upi_app', app.package);
    lastUpiApp = app.package;
    await Clipboard.setData(ClipboardData(text: vpa));
    if (Upi.canSendQr(app, amount)) {
      final uri = Upi.payUri(vpa: vpa, name: payee, amount: amount, note: parseNote(note, amount).description, qrRaw: qrRaw);
      if (await Upi.sendQr(app, uri)) return (opened: true, filled: true, payment: p);
    }
    return (opened: await Upi.open(app), filled: false, payment: p);
  }

  Future<void> _wait(PendingPayment p) => _saveWaiting([p, ...waiting]);

  Future<void> dropPending(PendingPayment p) =>
      _saveWaiting([for (final w in waiting) if (w.startedAt != p.startedAt) w]);

  Future<void> _saveWaiting(List<PendingPayment> all) async {
    waiting = all;
    notifyListeners();
    await _db.setMeta('pending', all.isEmpty ? null : PendingPayment.encodeList(all));
  }

  // ---------- people ----------

  /// Clears what [key] owes (or what you owe them). With [accountId], the
  /// money is also recorded in that account: received into it if they owed
  /// you, paid from it if you owed them.
  Future<void> settle(String key, {int? accountId}) async {
    final bal = balances[key] ?? 0;
    if (bal == 0) return;
    final now = DateTime.now();
    int? txnId;
    if (accountId != null) {
      final name = person(key).name;
      final t = bal > 0
          ? Txn(at: now, amount: bal, isDebit: false, source: 'manual', kind: TxnKind.income, accountId: accountId, counterparty: name, note: 'Settled up')
          // Paying back what they covered for you: it was your own spending.
          : Txn(at: now, amount: -bal, isDebit: true, source: 'manual', accountId: accountId, counterparty: name, note: 'Paid back $name', myShare: -bal);
      txnId = await _db.insertTxn(t);
    }
    await _db.addEntry(Entry(person: key, amount: -bal, kind: 'settle', at: now, txnId: txnId, memo: 'Marked settled'));
    await _reload();
  }

  /// Someone else paid for you: you now owe them [amount].
  Future<void> theyPaid(String key, Paise amount, String memo) async {
    await _ensurePeople([key]);
    await _db.addEntry(Entry(person: key, amount: -amount, kind: 'they_paid', at: DateTime.now(), memo: memo));
    await _reload();
  }

  Future<void> savePerson(Person p) async {
    await _db.upsertPerson(p);
    await _reload();
  }

  // ---------- demo + reset ----------

  Future<void> loadSample() async {
    final now = DateTime.now();
    await _db.upsertPerson(const Person('rahul', 'Rahul', vpa: 'rahul.k@okicici', color: 0));
    await _db.upsertPerson(const Person('amit', 'Amit', vpa: 'amit99@ybl', color: 1));
    await _db.upsertPerson(const Person('priya', 'Priya', vpa: 'priya.s@okaxis', color: 2));
    await _db.upsertPerson(const Person('karan', 'Karan', vpa: 'karan@paytm', color: 3));
    peopleList = await _db.people();
    final bank = await _db.saveAccount(const Account(name: 'HDFC Savings', kind: AccountKind.bank, last4: '4321', opening: 1850000, color: 0));
    final sbi = await _db.saveAccount(const Account(name: 'SBI', kind: AccountKind.bank, last4: '0917', opening: 420000, color: 3));
    final cash = await _db.saveAccount(const Account(name: 'Cash', kind: AccountKind.cash, opening: 120000, color: 5));
    accounts = await _db.accounts();
    await addIncome(accountId: sbi, amount: 500000, from: 'Home', note: 'Monthly allowance', at: now.subtract(const Duration(days: 6)));
    await transfer(from: bank, to: cash, amount: 200000, note: 'ATM', at: now.subtract(const Duration(days: 5)));
    await recordManual(amount: 160000, note: 'Pizza, Friday night ### me rahul amit karan', payee: 'Pizza Point', via: 'PayZapp', accountId: bank, at: now.subtract(const Duration(days: 4)));
    await recordManual(amount: 112000, note: 'D-Mart groceries ### rahul:400 amit:300', payee: 'DMart', via: 'GPay', accountId: sbi, at: now.subtract(const Duration(days: 2)));
    await recordManual(amount: 18000, note: 'Maggi run ### me rahul karan', payee: 'Hostel canteen', via: 'Cash', accountId: cash, at: now.subtract(const Duration(hours: 2)));
    await theyPaid('priya', 31000, 'Auto to station');
    await _reload();
  }

  Future<void> wipe() async {
    await _db.wipe();
    await _reload();
  }
}
