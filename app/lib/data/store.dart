import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/services.dart';
import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;

import '../core/categories.dart';
import '../core/guess.dart';
import '../core/ledger.dart';
import '../core/money.dart';
import '../core/narration.dart';
import '../core/note_parser.dart';
import '../core/statement.dart';
import '../platform/upi.dart';
import 'db.dart';
import 'models.dart';
import 'statement_import.dart';

/// How handing a payment to a UPI app went. [status] is the app's own reply,
/// null when it doesn't give one; [txn] is set once it's saved.
typedef Handoff = ({bool opened, bool filled, UpiStatus? status, Txn? txn});

/// What an import did. [undo] puts everything back as it was.
typedef Imported = ({int added, int completed, int fixed, int unsorted, Account account, bool balanced, Future<void> Function() undo});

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
  int _waitingEdits = 0;

  /// A shared receipt is being read. It says more than the PIN, so wait for it.
  bool receiptComing = false;

  /// UPI IDs you said belong to a shop, though their QR doesn't say so.
  Set<String> shops = const {};
  String? lastUpiApp; // package name of the app used last time

  /// Light, dark, or whatever the phone uses.
  final appearance = ValueNotifier(ThemeMode.system);

  Future<void> setAppearance(ThemeMode mode) async {
    await _db.setMeta('appearance', mode == ThemeMode.system ? null : mode.name);
    appearance.value = mode;
  }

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

  /// The account that already has most of [s]'s lines from an earlier import,
  /// for statements that don't print an account number.
  Account? accountWith(Statement s) {
    final saved = <String, Set<int>>{};
    String key(DateTime d, Paise amount, String text) => '${d.year}-${d.month}-${d.day}|$amount|$text';
    for (final t in txns) {
      if (t.narration != null && t.accountId != null) (saved[key(t.at, t.amount, t.narration!)] ??= {}).add(t.accountId!);
    }
    final n = <int, int>{};
    for (final r in s.rows) {
      for (final a in saved[key(r.date, r.amount, r.narration)] ?? const <int>{}) {
        n[a] = (n[a] ?? 0) + 1;
      }
    }
    if (n.isEmpty) return null;
    final most = n.entries.reduce((a, b) => b.value > a.value ? b : a);
    return most.value * 2 < s.rows.length ? null : activeAccounts.where((a) => a.id == most.key).firstOrNull;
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

  /// Picks up what the other Karmify window saved: paying for another app opens
  /// one of its own.
  Future<void> refresh() => _reload();

  Future<void> _reload() async {
    final edits = _waitingEdits;
    txns = await _db.txns();
    peopleList = await _db.people();
    entries = await _db.entries();
    accounts = await _db.accounts();
    lastAccountId = int.tryParse(await _db.meta('last_account') ?? '');
    shops = {...?(jsonDecode(await _db.meta('shops') ?? '[]') as List?)?.cast<String>()};
    final saved = PendingPayment.decodeList(await _db.meta('pending'));
    // Unless it changed meanwhile: what was read is old then.
    if (edits == _waitingEdits) waiting = saved;
    lastUpiApp = await _db.meta('last_upi_app');
    appearance.value = ThemeMode.values.asNameMap()[await _db.meta('appearance')] ?? ThemeMode.system;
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

  /// [t] with its note, your share and a category, and the splits that go with
  /// it once it has an id.
  (Txn, List<Entry> Function(int id)) _split(Txn t, String note, SpendCategory? category) {
    final parsed = parseNote(note, t.amount);
    final done = t.copyWith(
      note: note.trim(),
      myShare: parsed.myShare,
      category: category ?? t.category ?? guessCategory(description: parsed.description, payee: t.counterparty, vpa: t.vpa),
    );
    return (
      done,
      (id) => [
            for (final s in parsed.shares)
              if (s.person != meKey)
                Entry(person: s.person, amount: s.paise, txnId: id, kind: 'split', at: t.at, memo: parsed.description),
          ],
    );
  }

  /// Attaches a note ("dinner ### me rahul amit") to a payment and writes the
  /// resulting shares, replacing the old split. Null if the payment is gone.
  Future<Txn?> _tag(Txn t, String note, {SpendCategory? category}) async {
    final (updated, splits) = _split(t, note, category);
    final entries = splits(t.id!);
    await _ensurePeople(entries.map((e) => e.person));
    final there = await _db.retag(updated, entries);
    await _reload();
    return there ? updated : null;
  }

  Future<Txn> _insert(Txn t, String note, {SpendCategory? category}) async {
    final (done, splits) = _split(t, note, category);
    await _ensurePeople(splits(0).map((e) => e.person));
    final id = await _db.insertPayment(done, splits);
    await _reload();
    return Txn.fromRow(done.toRow()..['id'] = id);
  }

  /// Changes the split, category and account of a saved payment. Whether it's
  /// confirmed stays as it is now, not as it was when you opened it. Null if
  /// it was removed meanwhile.
  Future<Txn?> edit(Txn t, String note, {int? accountId, SpendCategory? category}) async {
    await _reload();
    final now = txns.where((x) => x.id == t.id).firstOrNull;
    return now == null ? null : _tag(now.withAccount(accountId), note, category: category);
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
    return _insert(t, note, category: category);
  }

  // ---------- paying through a UPI app ----------

  /// Opens [app] with the payment filled in and acts on its reply.
  /// - success: the split is saved right away
  /// - failed: nothing is saved
  /// - no reply: saved if the phone saw you enter your PIN, or else kept
  ///   waiting until you say whether it went through
  /// - an unclear one, such as "submitted": always kept waiting
  ///
  /// [request] is another app's payment link, passed on as it is. The answer
  /// goes back to that app, so Karmify doesn't bring itself to the front.
  Future<Handoff> startUpiPayment(PendingPayment p, {required UpiApp app, String? qrRaw, String? request}) async {
    final uri = request ?? _payUri(p, qrRaw);
    p = p.copyWith(link: uri);
    await _wait(p);
    await _used(app);
    // Shopping-style payments usually return on their own, with a result worth
    // waiting for, so step in later.
    if (request == null) {
      await Upi.remind('Paid ${inr(p.amount)} to ${p.payee}?', 'Tap to save it in Karmify', app,
          amount: Upi.hasAmount(uri) ? null : p.amount, settle: const Duration(seconds: 9));
    }
    final r = await Upi.payWith(app, uri, id: p.startedAt.millisecondsSinceEpoch);
    if (r.notOpened) {
      await Clipboard.setData(ClipboardData(text: p.vpa));
      return (opened: false, filled: false, status: null, txn: null);
    }
    return (opened: true, filled: true, status: r.status, txn: await _answered(p, r));
  }

  /// Acts on the UPI app's reply to [p]. Returns the payment if it's saved.
  Future<Txn?> _answered(PendingPayment p, UpiResult r) async {
    switch (r.status) {
      case UpiStatus.success:
        final t = await _record(p, source: 'app', reference: r.reference);
        if (t != null) return t;
        // Saved in the meantime, from the PIN or by you: now it's certain.
        final saved = await _savedFrom(p, any: true) ?? _byReference(r.reference) ?? savedLike(p);
        if (saved != null) return confirm(saved, reference: r.reference);
        // You had said it failed, before it was paid after all.
        return recordManual(
            amount: p.amount, note: p.note, payee: p.payee, vpa: p.vpa, via: p.via ?? 'UPI', at: _ms(p.startedAt),
            source: 'app', reference: r.reference, accountId: p.accountId, category: p.category);
      case UpiStatus.failure:
      case UpiStatus.cancelled:
        await dropPending(p);
        // So the next payment there goes the way that does work.
        if (r.status == UpiStatus.failure && isShop(p.vpa)) await setShop(p.vpa, false);
        return null;
      case UpiStatus.unknown when !r.answered:
        // A receipt that's being read says more than the PIN does.
        return receiptComing ? null : settleByPin(p);
      case UpiStatus.submitted: // the bank is still deciding
      case UpiStatus.unknown:
        await askAbout(p);
        return null;
    }
  }

  /// Replies that arrived after Android had closed Karmify.
  Future<void> readLateReplies() async {
    final replies = await Upi.lateReplies();
    if (replies.isNotEmpty) await _reload();
    for (final (id, link, r) in replies) {
      final p = waiting.where((w) => w.startedAt.millisecondsSinceEpoch == id).firstOrNull;
      if (p != null) {
        await _answered(p, r);
        continue;
      }
      // Saved meanwhile, most likely from the PIN, or you said it failed.
      final t = txns.where((t) => t.isPayment && t.at.millisecondsSinceEpoch == id).firstOrNull;
      switch (r.status) {
        case UpiStatus.success when t != null:
          await confirm(t, reference: r.reference);
        case UpiStatus.success when _byReference(r.reference) == null:
          if (parseUpiQr(link) case UpiQr(:final amount?, :final name, :final vpa)) {
            await recordManual(amount: amount, note: '', payee: name, vpa: vpa, via: 'UPI',
                at: DateTime.fromMillisecondsSinceEpoch(id), source: 'app', reference: r.reference);
          }
        case UpiStatus.failure || UpiStatus.cancelled when t != null && t.byPin:
          await deleteTxn(t);
        default:
      }
    }
  }

  Txn? _byReference(String? ref) => ref == null ? null : txns.where((t) => t.isPayment && t.reference == ref).firstOrNull;

  /// What [p] was saved as, if it was: from the PIN, or in [any] way.
  Future<Txn?> _savedFrom(PendingPayment p, {bool any = false}) async {
    await _reload(); // maybe by the other window
    return txns.where((t) => (any || t.byPin) && t.isPayment && t.amount == p.amount && t.at.isAtSameMomentAs(_ms(p.startedAt))).firstOrNull;
  }

  static DateTime _ms(DateTime d) => DateTime.fromMillisecondsSinceEpoch(d.millisecondsSinceEpoch);

  /// The user says a pending payment went through. Null if it was already
  /// answered, so a double tap can't save it twice.
  Future<Txn?> confirmPending(PendingPayment p) => _record(p, source: 'manual');

  /// The app said it failed, or you did, but the money went out after all.
  /// Returns the one you have if its receipt already saved it.
  Future<Txn> recordAnyway(PendingPayment p) async {
    await _reload();
    if (savedLike(p) case final t?) return t;
    return recordManual(
        amount: p.amount, note: p.note, payee: p.payee, vpa: p.vpa, via: p.via ?? 'UPI', at: p.startedAt,
        accountId: p.accountId, category: p.category);
  }

  /// A saved payment that looks like [p]: same amount and payee, about then.
  Txn? savedLike(PendingPayment p) => txns
      .where((t) =>
          t.isPayment && t.amount == p.amount && (t.vpa == p.vpa || t.counterparty == p.payee) &&
          t.at.difference(p.startedAt).inMinutes.abs() <= 30 && !t.at.isBefore(p.startedAt.subtract(const Duration(minutes: 2))))
      .firstOrNull;

  /// Saves a waiting payment if the phone's screen history shows you entered
  /// your PIN for it. Apps don't report the result of most payments, and this
  /// is the most Karmify can see. Null if it can't tell, or shouldn't.
  Future<Txn?> settleByPin(PendingPayment p) async {
    final now = waiting.where((w) => w.isSame(p)).firstOrNull;
    if (now == null || now.ask || now.app == null || !await Upi.pinEntered(now.app!, now.startedAt)) return null;
    return _record(now, source: 'pin');
  }

  /// The same for every payment still waiting, for when Karmify was closed
  /// while you paid. Returns the ones it saved, newest first.
  Future<List<Txn>> settleWaiting() async => [
        for (final p in [...waiting])
          if (DateTime.now().difference(p.startedAt).inHours < 24) ?await settleByPin(p),
      ];

  /// From now on only you decide whether [p] went through.
  Future<void> askAbout(PendingPayment p) =>
      _editWaiting((all) => [for (final w in all) w.isSame(p) ? w.copyWith(ask: true) : w]);

  /// Saves waiting payment [p] and takes it off the list. Null if someone else
  /// already did: a double tap, its receipt, or the other window.
  ///
  /// [receipt] has the details read from its receipt, which count for more.
  Future<Txn?> _record(PendingPayment p, {required String source, String? reference, Txn? receipt, String? note, int? Function()? account, SpendCategory? category}) async {
    if (!isWaiting(p)) return null;
    // Off the list at once, so a second tap finds nothing.
    waiting = [for (final w in waiting) if (!w.isSame(p)) w];
    final mine = ++_waitingEdits;
    notifyListeners();
    final accountId = account == null ? p.accountId : account();
    final (t, splits) = _split(
        (receipt ??
                Txn(at: _ms(p.startedAt), amount: p.amount, isDebit: true, source: source, counterparty: p.payee,
                    vpa: p.vpa, via: p.via ?? 'UPI', reference: reference))
            .withAccount(accountId),
        note ?? p.note,
        category ?? p.category);
    try {
      await _ensurePeople(splits(0).map((e) => e.person));
      final done = await _db.settle((now) {
        final all = PendingPayment.decodeList(now);
        final left = [for (final w in all) if (!w.isSame(p)) w];
        if (left.length == all.length) return null;
        return (left: left.isEmpty ? null : PendingPayment.encodeList(left));
      }, t, splits);
      if (done == null) return null;
      if (mine == _waitingEdits) waiting = PendingPayment.decodeList(done.waiting);
      if (accountId != null) await _setLastAccount(accountId);
      return Txn.fromRow(t.toRow()..['id'] = done.id);
    } finally {
      await _reload(); // if it couldn't be saved, it's waiting again
    }
  }

  /// Saves a payment read from a receipt. [pending] is the one started here
  /// that it belongs to; if that was saved from the PIN meanwhile, the receipt
  /// completes it instead of adding a second one.
  Future<Txn> saveReceipt(Txn receipt, String note, {PendingPayment? pending, SpendCategory? category}) async {
    if (pending != null) {
      final t = await _record(pending, source: 'receipt', receipt: receipt, note: note, account: () => receipt.accountId, category: category);
      if (t != null) return t;
    }
    if (receipt.accountId case final id?) await _setLastAccount(id);
    await _reload();
    // The same receipt may have been shared twice.
    final saved = _byReference(receipt.reference) ??
        txns.where((t) =>
            t.source == 'receipt' && t.reference == null && receipt.reference == null && t.amount == receipt.amount &&
            t.at.isAtSameMomentAs(receipt.at) && t.counterparty == receipt.counterparty).firstOrNull ??
        (pending == null ? null : await _savedFrom(pending, any: true));
    final t = saved == null ? null : await _tag(Txn.fromRow(receipt.toRow()..['id'] = saved.id), note, category: category);
    return t ?? await _insert(receipt, note, category: category);
  }

  /// You've looked at a payment saved from your PIN, and left it as it is.
  Future<void> seen(Txn t) async {
    final now = txns.where((x) => x.id == t.id).firstOrNull;
    if (now == null || !now.unsure) return;
    await _db.updateTxn(now.seen());
    await _reload();
  }

  /// [t] did go through, says the app or its receipt. Returns it as saved now.
  Future<Txn> confirm(Txn t, {String source = 'app', String? reference}) async {
    // It may have been edited since [t] was read.
    final now = txns.where((x) => x.id == t.id).firstOrNull ?? t;
    if (!now.byPin && (now.reference != null || reference == null)) return now;
    final sure = now.confirmed(now.byPin ? source : now.source, reference: reference);
    await _db.updateTxn(sure);
    await _reload();
    return sure;
  }

  /// Remembers whether [vpa] is a shop, for QRs that don't say.
  Future<void> setShop(String vpa, bool shop) async {
    final id = vpa.trim().toLowerCase();
    shops = shop ? {...shops, id} : ({...shops}..remove(id));
    notifyListeners();
    await _db.setMeta('shops', jsonEncode(shops.toList()));
  }

  bool isShop(String vpa) => shops.contains(vpa.trim().toLowerCase());

  /// For payments an app won't take by link: those to people, and any it
  /// declined. Apps that read a QR picture get one and open filled in; for the
  /// rest the UPI ID is copied. Stays waiting until you say it went through.
  Future<Handoff> payInsideApp(PendingPayment p, {required UpiApp app, String? qrRaw}) async {
    await _wait(p);
    await _used(app);
    final fills = Upi.canSendQr(app, p.amount);
    final uri = _payUri(p, qrRaw);
    await Upi.remind('Paid ${inr(p.amount)} to ${p.payee}?', 'Tap to save it in Karmify', app,
        vpa: fills ? null : p.vpa, amount: fills && Upi.hasAmount(uri) ? null : p.amount);
    if (fills && await Upi.sendQr(app, uri)) return (opened: true, filled: true, status: null, txn: null);
    await Clipboard.setData(ClipboardData(text: p.vpa));
    return (opened: await Upi.open(app), filled: false, status: null, txn: null);
  }

  String _payUri(PendingPayment p, String? qrRaw) =>
      Upi.payUri(vpa: p.vpa, name: p.payee, amount: p.amount, note: parseNote(p.note, p.amount).description, qrRaw: qrRaw);

  Future<void> _used(UpiApp app) async {
    lastUpiApp = app.package;
    await _db.setMeta('last_upi_app', app.package);
  }

  bool isWaiting(PendingPayment p) => waiting.any((w) => w.isSame(p));

  Future<void> _wait(PendingPayment p) => _editWaiting((all) => [p, ...all]);

  /// [p] didn't go through, so no one owes you for it, not even if it was
  /// already saved from the PIN.
  Future<void> dropPending(PendingPayment p) async {
    if (await _take(p)) return;
    if (await _savedFrom(p) case final saved?) await deleteTxn(saved);
  }

  /// Takes [p] off the waiting list. True only for the one caller that did.
  Future<bool> _take(PendingPayment p) async {
    if (!isWaiting(p)) return false;
    var had = false;
    await _editWaiting((all) {
      final rest = [for (final w in all) if (!w.isSame(p)) w];
      had = rest.length < all.length; // the last run is on what's saved
      return rest;
    });
    return had;
  }

  Future<void> _editWaiting(List<PendingPayment> Function(List<PendingPayment>) edit) async {
    waiting = edit(waiting);
    final mine = ++_waitingEdits;
    notifyListeners();
    final saved = await _db.editMeta('pending', (now) {
      final all = edit(PendingPayment.decodeList(now));
      return all.isEmpty ? null : PendingPayment.encodeList(all);
    });
    if (mine == _waitingEdits) waiting = PendingPayment.decodeList(saved);
  }

  // ---------- statements ----------

  /// What Karmify has learned from the payments you sorted.
  Guesser get guesser => Guesser(StatementImport.pastPayments(txns), [for (final p in peopleList) (key: p.key, name: p.name, vpa: p.vpa)]);

  /// Lines up [s] with what's already here, for you to review. [account] has no
  /// id if it still has to be added.
  Future<StatementImport> review(Statement s, Account account) async {
    await _reload();
    return StatementImport(
        statement: s, account: account, txns: txns, people: peopleList, accounts: accounts, balances: balances, imported: await _db.imported());
  }

  /// Saves a reviewed statement in one step: all of it or nothing.
  Future<Imported> saveImport(StatementImport imp) async {
    final items = imp.toSave.reversed.toList(); // oldest first
    final s = imp.statement;
    final known = people.keys.toSet();
    await _ensurePeople({for (final i in items) ...[?i.person, if (i.sorted) ...i.people]});
    for (final i in items) {
      // Next time their UPI ID is enough to recognise them.
      final p = people[i.person] ?? (i.person == null ? null : (await _db.people()).where((p) => p.key == i.person).firstOrNull);
      if (p != null && p.vpa == null && i.text.vpa != null && !i.text.cut) await _db.upsertPerson(p.copyWith(vpa: i.text.vpa));
    }

    final added = <int>[], keys = <String>[], before = <Map<String, Object?>>[], entriesBefore = <Map<String, Object?>>[], keysBefore = <Map<String, Object?>>[], newAccounts = <int>[];
    var fixed = 0;
    final balanced = !s.card && s.rows.isNotEmpty && s.wrong == 0 && s.unread == 0 && s.unsure == 0 && !imp.anyTurned && s.rows.last.balance != null;
    String? anchorBefore, anchorKey;
    final id = await _db.all((tx) async {
      final account = imp.account.id ?? await tx.insert('accounts', imp.account.toRow()..remove('id'));
      if (imp.corrected case final a?) await tx.update('accounts', a.toRow()..remove('id'), where: 'id = ?', whereArgs: [account]);
      final others = <String, int>{};
      for (final digits in {for (final i in items) ?i.newHome}) {
        newAccounts.add(others[digits] = await tx.insert('accounts', imp.newAccounts[digits]!.toRow()..remove('id')));
      }
      for (final i in items) {
        final id = others[i.newHome] ?? i.home ?? account;
        final old = i.match;
        final int txn;
        if (i.wrong case final w?) {
          txn = w.id!;
          final row = (await tx.query('txns', where: 'id = ?', whereArgs: [txn])).firstOrNull;
          if (row == null) continue;
          before.add(row);
          entriesBefore.addAll(await tx.query('entries', where: 'txn_id = ?', whereArgs: [txn]));
          keysBefore.addAll(await tx.query('imported', where: 'txn_id = ?', whereArgs: [txn]));
          final (t, splits) = _fromStatement(i, id, s.bank);
          await tx.delete('entries', where: 'txn_id = ?', whereArgs: [txn]);
          await tx.delete('imported', where: 'txn_id = ?', whereArgs: [txn]);
          await tx.update('txns', t.toRow()..remove('id'), where: 'id = ?', whereArgs: [txn]);
          for (final e in splits(txn)) {
            await tx.insert('entries', e.toRow()..remove('id'));
          }
          fixed++;
        } else if (old == null) {
          final (t, splits) = _fromStatement(i, id, s.bank);
          txn = await AppDb.insertIn(tx, t, splits);
          added.add(txn);
        } else {
          txn = old.id!;
          // As it is now: another line may have changed it already.
          final row = (await tx.query('txns', where: 'id = ?', whereArgs: [txn])).firstOrNull;
          if (row == null) continue;
          before.add(row);
          entriesBefore.addAll(await tx.query('entries', where: 'txn_id = ?', whereArgs: [txn]));
          final now = Txn.fromRow(row);
          final otherEnd = !now.isTransfer && now.isDebit != i.row.debit;
          if (otherEnd) {
            // The same money in two accounts of yours: you moved it.
            await tx.update('txns', {
              'kind': TxnKind.transfer.name,
              'debit': 1,
              'account_id': i.row.debit ? id : now.accountId,
              'to_account_id': i.row.debit ? now.accountId : id,
              'note': null,
              'my_share': 0,
              'category': null,
            }, where: 'id = ?', whereArgs: [txn]);
            await tx.delete('entries', where: 'txn_id = ?', whereArgs: [txn]);
          } else if (!now.isTransfer) {
            var t = now.withStatement(accountId: id, counterparty: i.text.payee, vpa: i.text.cut ? null : i.text.vpa,
                reference: i.text.reference, narration: i.row.narration, bank: s.bank);
            if (!now.tagged && now.isPayment && i.sorted) {
              final (sorted, splits) = _sorted(t, i);
              t = sorted;
              for (final e in splits(txn)) {
                await tx.insert('entries', e.toRow()..remove('id'));
              }
            }
            await tx.update('txns', t.toRow()..remove('id'), where: 'id = ?', whereArgs: [txn]);
          }
        }
        keys.add('$id|${i.key}');
        await tx.insert('imported', {'key': '$id|${i.key}', 'txn_id': txn});
      }

      final id = account;
      // Next time its number is enough to recognise it.
      if (imp.account.id != null && (imp.account.last4 ?? '').isEmpty && s.last4 != null) {
        await tx.update('accounts', {'last4': s.last4}, where: 'id = ?', whereArgs: [id]);
      }

      // Start the account so that it ends on the bank's own closing balance.
      // The latest statement decides.
      if (balanced) {
        anchorKey = 'closing_$id';
        final r = await tx.query('meta', where: 'k = ?', whereArgs: [anchorKey]);
        anchorBefore = r.isEmpty ? null : r.first['v'] as String?;
        final mine = (day: s.rows.last.date, balance: s.rows.last.balance!);
        final last = anchorBefore?.split('|').map(int.parse).toList();
        final use = last != null && last[0] > mine.day.millisecondsSinceEpoch ? (day: DateTime.fromMillisecondsSinceEpoch(last[0]), balance: last[1]) : mine;
        final after = DateTime(use.day.year, use.day.month, use.day.day + 1);
        // Paid on that last day but not on the statement: it came later, so the
        // closing balance doesn't have it yet.
        final onIt = {for (final r in await tx.query('imported', columns: ['txn_id'], where: 'key LIKE ?', whereArgs: ['$id|%'])) r['txn_id']};
        final all = (await tx.query('txns', where: '(account_id = ? OR to_account_id = ?) AND at < ?', whereArgs: [id, id, after.millisecondsSinceEpoch]))
            .map(Txn.fromRow)
            .where((t) => t.at.isBefore(use.day) || onIt.contains(t.id));
        final moved = accountBalances([Account(id: id, name: '', kind: AccountKind.bank)], all)[id]!;
        await tx.update('accounts', {'opening': use.balance - moved}, where: 'id = ?', whereArgs: [id]);
        await tx.insert('meta', {'k': anchorKey, 'v': '${use.day.millisecondsSinceEpoch}|${use.balance}'}, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      return id;
    });
    await _reload();

    Future<void> undo() async {
      await _db.all((tx) async {
        for (final t in added) {
          await tx.delete('entries', where: 'txn_id = ?', whereArgs: [t]);
          await tx.delete('txns', where: 'id = ?', whereArgs: [t]);
        }
        for (final k in keys) {
          await tx.delete('imported', where: 'key = ?', whereArgs: [k]);
        }
        for (final k in keysBefore) {
          await tx.insert('imported', k, conflictAlgorithm: ConflictAlgorithm.replace);
        }
        for (final a in newAccounts) {
          await tx.delete('accounts', where: 'id = ?', whereArgs: [a]);
        }
        final put = <Object?>{};
        for (final row in before) {
          if (!put.add(row['id'])) continue; // the first one is the oldest
          await tx.delete('entries', where: 'txn_id = ?', whereArgs: [row['id']]);
          await tx.insert('txns', row, conflictAlgorithm: ConflictAlgorithm.replace);
          for (final e in entriesBefore.where((e) => e['txn_id'] == row['id'])) {
            await tx.insert('entries', e, conflictAlgorithm: ConflictAlgorithm.replace);
          }
        }
        if (anchorKey != null) {
          await tx.delete('meta', where: 'k = ?', whereArgs: [anchorKey]);
          if (anchorBefore != null) await tx.insert('meta', {'k': anchorKey, 'v': anchorBefore});
        }
        if (imp.account.id == null) {
          await tx.delete('accounts', where: 'id = ?', whereArgs: [id]);
        } else {
          await tx.update('accounts', imp.account.toRow()..remove('id'), where: 'id = ?', whereArgs: [id]);
        }
        final left = {for (final e in await tx.query('entries', columns: ['person'], distinct: true)) e['person']};
        for (final p in await tx.query('people', columns: ['key'])) {
          if (!known.contains(p['key']) && !left.contains(p['key'])) await tx.delete('people', where: 'key = ?', whereArgs: [p['key']]);
        }
      });
      await _reload();
    }

    return (
      added: added.length,
      completed: before.length - fixed,
      fixed: fixed,
      unsorted: imp.unsorted,
      account: account(id)!,
      balanced: balanced,
      undo: undo,
    );
  }

  /// A new line of the statement as a payment, income or transfer.
  (Txn, List<Entry> Function(int id)) _fromStatement(ImportItem i, int accountId, String? bank) {
    final r = i.row, n = i.text;
    final t = Txn(
      at: r.at,
      amount: r.amount,
      isDebit: r.debit,
      source: 'statement',
      bank: bank,
      kind: i.kind,
      accountId: i.kind == TxnKind.transfer && !r.debit ? i.other : accountId,
      toAccountId: i.kind != TxnKind.transfer ? null : (r.debit ? i.other : accountId),
      counterparty: n.payee,
      vpa: n.cut ? null : n.vpa,
      reference: n.reference,
      via: n.channel == Channel.upi ? 'UPI' : null,
      narration: r.narration,
      category: i.kind == TxnKind.payment ? i.category : null,
    );
    if (i.kind == TxnKind.transfer || (i.kind == TxnKind.payment && !i.sorted)) return (t, (_) => const []);
    if (i.kind == TxnKind.income && i.person == null) return (t, (_) => const []);
    return _sorted(t, i);
  }

  (Txn, List<Entry> Function(int id)) _sorted(Txn t, ImportItem i) {
    final who = i.person;
    if (who == null) return _split(t, i.note, i.category);
    final name = person(who).name;
    final done = t.isDebit ? t.copyWith(note: 'Paid back $name', myShare: t.amount, category: i.category) : t.copyWith(note: 'Paid you back');
    return (
      done,
      (id) => [
            Entry(person: who, amount: t.isDebit ? t.amount : -t.amount, txnId: id, kind: t.isDebit ? 'settle' : 'received', at: t.at,
                memo: t.isDebit ? 'You paid back' : 'Paid you back'),
          ],
    );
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
    final look = appearance.value;
    await _db.wipe();
    await setAppearance(look); // how it looks isn't your data
    await _reload();
  }
}
