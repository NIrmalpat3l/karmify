import 'dart:convert';

import 'package:flutter/foundation.dart';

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
  PendingPayment? pending;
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
  List<Txn> get untagged => txns.where((t) => t.isDebit && !t.tagged).toList();

  ({Paise spent, Paise mine, Paise fronted}) monthStats(DateTime month) {
    var spent = 0, mine = 0;
    for (final t in txns) {
      if (!t.isDebit || t.at.year != month.year || t.at.month != month.month) continue;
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
    final pj = await _db.meta('pending');
    pending = pj == null ? null : PendingPayment.fromJson(jsonDecode(pj) as Map<String, dynamic>);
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
  Future<Txn> tag(Txn t, String note) async {
    final parsed = parseNote(note, t.amount);
    await _ensurePeople(parsed.shares.map((s) => s.person));
    final updated = t.copyWith(note: note.trim(), myShare: parsed.myShare);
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
  }) async {
    final t = Txn(
      at: at ?? DateTime.now(),
      amount: amount,
      isDebit: true,
      source: source,
      counterparty: payee,
      vpa: vpa,
      via: via,
      reference: reference,
    );
    final id = await _db.insertTxn(t);
    return tag(Txn.fromRow(t.toRow()..['id'] = id), note);
  }

  // ---------- paying through a UPI app ----------

  /// Saves the note, opens [app] to pay, and reads its reply.
  /// - success: the split is saved right away
  /// - cancelled / failed: nothing is saved
  /// - no clear reply: kept as pending; Home asks whether it went through
  Future<({UpiStatus status, Txn? txn})> startUpiPayment({
    required Paise amount,
    required String note,
    required String payee,
    required String vpa,
    UpiApp? app,
  }) async {
    final p = PendingPayment(amount, note, payee, vpa, DateTime.now(), via: app?.label);
    await _db.setMeta('pending', jsonEncode(p.toJson()));
    if (app != null) {
      await _db.setMeta('last_upi_app', app.package);
      lastUpiApp = app.package;
    }
    pending = p;
    notifyListeners();

    final ref = 'KMF${DateTime.now().millisecondsSinceEpoch}';
    final uri = Upi.payUri(vpa: vpa, name: payee, amount: amount, note: parseNote(note, amount).description, ref: ref);
    final r = await Upi.payWith(app, uri);
    switch (r.status) {
      case UpiStatus.success:
        await _db.setMeta('pending', null);
        final t = await recordManual(
          amount: amount,
          note: note,
          payee: payee,
          vpa: vpa,
          via: app?.label ?? 'UPI',
          at: p.startedAt,
          source: 'app',
          reference: r.reference,
        );
        return (status: r.status, txn: t);
      case UpiStatus.cancelled:
      case UpiStatus.failure:
        await dropPending();
        return (status: r.status, txn: null);
      case UpiStatus.submitted:
      case UpiStatus.unknown:
        return (status: r.status, txn: null);
    }
  }

  /// The user says a pending payment went through.
  Future<Txn?> confirmPending() async {
    final p = pending;
    if (p == null) return null;
    await _db.setMeta('pending', null);
    return recordManual(amount: p.amount, note: p.note, payee: p.payee, vpa: p.vpa, via: p.via ?? 'UPI', at: p.startedAt);
  }

  Future<void> dropPending() async {
    await _db.setMeta('pending', null);
    pending = null;
    notifyListeners();
  }

  // ---------- people ----------

  Future<void> settle(String key) async {
    final bal = balances[key] ?? 0;
    if (bal == 0) return;
    await _db.addEntry(Entry(person: key, amount: -bal, kind: 'settle', at: DateTime.now(), memo: 'Marked settled'));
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
    await recordManual(amount: 160000, note: 'Pizza, Friday night ### me rahul amit karan', payee: 'Pizza Point', via: 'PayZapp', at: now.subtract(const Duration(days: 4)));
    await recordManual(amount: 112000, note: 'D-Mart groceries ### rahul:400 amit:300', payee: 'DMart', via: 'GPay', at: now.subtract(const Duration(days: 2)));
    await recordManual(amount: 18000, note: 'Maggi run ### me rahul karan', payee: 'Hostel canteen', via: 'PhonePe', at: now.subtract(const Duration(hours: 2)));
    await theyPaid('priya', 31000, 'Auto to station');
    await _reload();
  }

  Future<void> wipe() async {
    await _db.wipe();
    await _reload();
  }
}
