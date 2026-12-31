import 'package:flutter/foundation.dart';

import '../core/categories.dart';
import '../core/guess.dart';
import '../core/money.dart';
import '../core/narration.dart';
import '../core/note_parser.dart';
import '../core/statement.dart';
import 'models.dart';

/// Where a line of the statement is shown for review.
enum Place {
  ask, // who was this for?
  filled, // sorted for you
  moneyIn,
  known, // already in Karmify
}

/// One line of the statement and what will be saved for it.
class ImportItem {
  ImportItem(this.row, this.text, this.key);
  final StatementRow row;
  final Narration text;

  /// Tells this line apart from every other one in the account.
  final String key;

  /// The payment in Karmify that this is. It gets completed, not added again.
  Txn? match;
  bool imported = false; // by an earlier import

  TxnKind kind = TxnKind.payment;
  String? person; // money that settles what's between you and this person
  int? other; // the other account of a transfer
  List<String> people = const []; // empty: just you
  String about = '';
  SpendCategory category = SpendCategory.other;

  Guess? guess; // until you answer
  String? why; // why it's filled in
  bool sorted = false; // by you or for you
  bool byYou = false;
  PastPayment? _learned;
  bool skip = false;

  String get payee => text.payee ?? text.vpa ?? (row.debit ? 'Payment' : 'Money in');
  bool get isNew => match == null && !imported;

  Place get place => imported || (match != null && (!match!.isPayment || match!.tagged || !row.debit))
      ? Place.known
      : !row.debit
          ? Place.moneyIn
          : sorted
              ? Place.filled
              : Place.ask;

  String get note => noteFromDraft(about, people, const {});
}

/// A statement being reviewed. Holds every answer until you save.
class StatementImport extends ChangeNotifier {
  StatementImport({
    required this.statement,
    required this.account,
    required List<Txn> txns,
    required List<Person> people,
    required this.accounts,
    required Map<String, Paise> balances,
    required Map<String, int> imported,
  })  : _balances = balances,
        guesser = Guesser(pastPayments(txns), [for (final p in people) (key: p.key, name: p.name, vpa: p.vpa)]) {
    _read(txns, imported);
  }

  final Statement statement;

  /// The account the statement is for. Without an id it will be added.
  final Account account;
  final List<Account> accounts;
  final Map<String, Paise> _balances;
  final Guesser guesser;
  late final List<ImportItem> items; // newest first

  static List<PastPayment> pastPayments(Iterable<Txn> txns) => [
        for (final t in txns)
          if (t.isPayment && t.isDebit && t.tagged && (t.counterparty != null || t.vpa != null)) _past(t),
      ];

  static PastPayment _past(Txn t) {
    final d = draftFromNote(t.note!);
    return PastPayment(at: t.at, amount: t.amount, payee: t.counterparty, vpa: t.vpa, about: d.description, people: d.people, category: t.category ?? SpendCategory.other);
  }

  // ---------- working it out ----------

  void _read(List<Txn> txns, Map<String, int> imported) {
    final seen = <String, int>{};
    final all = <ImportItem>[];
    for (final r in statement.rows) {
      final n = readNarration(r.narration, reference: r.reference, card: statement.card);
      final base = '${r.date.year}-${r.date.month}-${r.date.day}|${r.debit ? '-' : '+'}${r.amount}|'
          '${r.balance != null ? 'b${r.balance}' : '${r.time?.inMinutes ?? ''}${r.narration.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '')}'}';
      final again = seen[base] = (seen[base] ?? 0) + 1;
      all.add(ImportItem(r, n, again == 1 ? base : '$base|$again'));
    }
    final taken = <int>{...imported.values};
    for (final i in all) {
      if (account.id != null && imported.containsKey('${account.id}|${i.key}')) i.imported = true;
    }
    // Certain matches first, so a guess can't take a payment that belongs to
    // another line.
    for (final exact in [true, false]) {
      for (final i in all) {
        if (i.imported || i.match != null) continue;
        final t = exact ? _sameReference(i, txns, taken) : _looksLike(i, txns, taken);
        if (t == null) continue;
        i.match = t;
        taken.add(t.id!);
      }
    }
    for (final i in all) {
      if (i.place != Place.known) _sort(i);
    }
    items = all.reversed.toList();
  }

  bool _here(int? id) => id == null || id == account.id;

  static final _upiNumber = RegExp(r'^\d{12}$');

  Txn? _sameReference(ImportItem i, List<Txn> txns, Set<int> taken) {
    final ref = i.text.reference;
    if (ref == null || !_upiNumber.hasMatch(ref)) return null;
    for (final t in txns) {
      if (t.reference != ref || t.amount != i.row.amount) continue;
      if (t.isTransfer) {
        if (_here(i.row.debit ? t.accountId : t.toAccountId)) return t;
      } else if (t.isDebit == i.row.debit) {
        if (!taken.contains(t.id)) return t;
      } else if (account.id != t.accountId && t.accountId != null && parseNote(t.note ?? '', t.amount).owedToMe == 0) {
        return t; // the other end, in another account of yours
      }
    }
    return null;
  }

  Txn? _looksLike(ImportItem i, List<Txn> txns, Set<int> taken) {
    final r = i.row, ref = i.text.reference;
    final slow = i.text.channel != Channel.upi; // cards and cheques take days to show up
    Txn? best;
    var least = 1 << 30;
    for (final t in txns) {
      if (t.amount != r.amount || (taken.contains(t.id) && !t.isTransfer)) continue;
      final fits = t.isTransfer ? (r.debit ? t.accountId == account.id : t.toAccountId == account.id) && account.id != null : t.isDebit == r.debit && _here(t.accountId);
      if (!fits) continue;
      // Two different UPI numbers are two payments.
      if (t.reference != null && ref != null && _upiNumber.hasMatch(t.reference!) && _upiNumber.hasMatch(ref) && !t.isTransfer) continue;
      final days = r.date.difference(DateTime(t.at.year, t.at.month, t.at.day)).inHours / 24;
      if (days < -1.2 || days > (slow ? 4.2 : 1.2)) continue;
      if (t.isTransfer && taken.contains(t.id) && t.source != 'statement') continue;
      final same = samePayee(t.counterparty, t.vpa, i.text.payee, i.text.vpa) > .5;
      final off = (days.abs() * 10).round() - (same ? 5 : 0);
      if (off < least) (best, least) = (t, off);
    }
    return best;
  }

  /// Decides what a new line is, as far as that's clear.
  void _sort(ImportItem i) {
    final r = i.row, n = i.text;
    final friend = n.channel == Channel.upi || n.channel == Channel.transfer ? guesser.personNamed(n.payee, n.vpa) : null;
    if (!r.debit) {
      i.kind = TxnKind.income;
      i.sorted = true;
      if (statement.card && n.channel == Channel.cardBill) {
        i.skip = true;
        i.why = 'Your bank statement records this one';
      } else if (friend != null && (friend.sure || (_balances[friend.key] ?? 0) > 0)) {
        i.person = friend.key;
      }
      return;
    }
    i.category = guessCategory(description: n.note, payee: n.payee, vpa: n.vpa);
    void done(String why, {SpendCategory? category}) {
      i.why = why;
      i.sorted = true;
      if (category != null) i.category = category;
    }

    if (i.match == null) {
      final cash = _only(AccountKind.cash), card = _only(AccountKind.card);
      switch (n.channel) {
        case Channel.cash when cash != null:
          i.kind = TxnKind.transfer;
          i.other = cash.id;
          return done('Moved to ${cash.name}');
        case Channel.cash:
          i.about = 'Cash';
          return done('Cash you took out');
        case Channel.cardBill when card != null && !statement.card:
          i.kind = TxnKind.transfer;
          i.other = card.id;
          return done('Paid off ${card.name}');
        case Channel.cardBill:
          i.about = 'Credit card bill';
          return done('Credit card bill', category: SpendCategory.bills);
        case Channel.charge || Channel.interest:
          i.about = 'Bank charge';
          return done('Bank charge', category: SpendCategory.bills);
        default:
      }
    }
    if (friend != null && friend.sure && (_balances[friend.key] ?? 0) <= -r.amount) {
      i.person = friend.key;
      return done('You owed them');
    }
    _guess(i, friend: friend?.key);
  }

  void _guess(ImportItem i, {String? friend}) {
    final n = i.text;
    var g = guesser.guess(at: i.row.at, amount: i.row.amount, payee: n.payee, vpa: n.vpa, note: n.note);
    friend ??= n.channel == Channel.upi || n.channel == Channel.transfer ? guesser.personNamed(n.payee, n.vpa)?.key : null;
    // "dinner rahul" sent to Rahul is money for him, not a split with him.
    final to = (n.payee ?? '').toLowerCase().split(' ').first;
    if (g != null && g.from == GuessFrom.note && (g.people.contains(friend) || g.fresh.contains(to))) g = null;
    if (g == null && friend != null) {
      g = Guess(people: [friend], about: guesser.namesIn(n.note).about, category: i.category, sure: .5, why: 'You sent it to them', from: GuessFrom.payee);
    }
    if (g == null && i.guess?.from == GuessFrom.model) return; // keep what the model said
    i.guess = g;
    if (g != null || i.about.isEmpty) i.about = g?.about ?? guesser.namesIn(n.note).about;
    if (g != null) i.category = g.category;
    if (g != null && g.fills) {
      i.people = g.people;
      i.why = g.why;
      i.sorted = true;
    }
  }

  Account? _only(AccountKind kind) {
    final all = [for (final a in accounts) if (!a.archived && a.kind == kind && a.id != account.id) a];
    return all.length == 1 ? all.single : null;
  }

  // ---------- for the screen ----------

  List<ImportItem> at(Place p) => [for (final i in items) if (i.place == p) i];

  /// Payments to ask about, together per payee: those with a suggestion first,
  /// then the newest.
  List<List<ImportItem>> get questions => _questions ??= _group();
  List<List<ImportItem>>? _questions;

  @override
  void notifyListeners() {
    _questions = null;
    super.notifyListeners();
  }

  List<List<ImportItem>> _group() {
    final out = <List<ImportItem>>[];
    for (final i in at(Place.ask)) {
      final g = _apart.contains(i) ? null : out.where((g) => !_apart.contains(g.first) && _together(g.first, i)).firstOrNull;
      g == null ? out.add([i]) : g.add(i);
    }
    return [for (final g in out) if (g.first.guess != null) g, for (final g in out) if (g.first.guess == null) g];
  }

  final _apart = <ImportItem>{};
  static bool _together(ImportItem a, ImportItem b) =>
      samePayee(a.text.payee, a.text.vpa, b.text.payee, b.text.vpa) >= .9 && (a.text.note ?? '').toLowerCase() == (b.text.note ?? '').toLowerCase();

  /// Ask about each payment of a group on its own.
  void split(List<ImportItem> group) {
    _apart.addAll(group);
    notifyListeners();
  }

  int get suggested => questions.where((q) => q.first.guess != null).length;
  List<ImportItem> get toSave => [for (final i in items) if (!i.skip && !i.imported) i];
  int get newCount => [for (final i in toSave) if (i.match == null) i].length;
  int get completes => [for (final i in toSave) if (i.match != null) i].length;
  int get unsorted => [for (final i in at(Place.ask)) if (!i.skip) i].length;

  // ---------- your answers ----------

  /// Your answer for [group]. Others like it get it as their suggestion.
  void answer(List<ImportItem> group, List<String> people, {String? about, SpendCategory? category}) {
    for (final i in group) {
      i
        ..kind = TxnKind.payment
        ..person = null
        ..other = null
        ..people = people
        ..about = about ?? (i.guess != null && listEquals(i.guess!.people, people) ? i.guess!.about : i.about)
        ..category = category ?? i.category
        ..why = null
        ..skip = false
        ..sorted = true
        ..byYou = true;
      if (i._learned case final old?) guesser.forget(old); // you changed your mind
      final now = i._learned = PastPayment(at: i.row.at, amount: i.row.amount, payee: i.text.payee, vpa: i.text.vpa, about: i.about, people: people, category: i.category);
      guesser.learn(now);
    }
    for (final i in at(Place.ask)) {
      _guess(i);
    }
    notifyListeners();
  }

  /// This money settles what's between you and [person]; null: it doesn't.
  void settleWith(List<ImportItem> group, String? person) {
    for (final i in group) {
      i
        ..person = person
        ..skip = false
        ..why = null
        ..sorted = true
        ..byYou = true;
      if (i.row.debit) i.kind = TxnKind.payment;
    }
    notifyListeners();
  }

  /// Someone you added while sorting.
  void addPerson(Person p) {
    if (!guesser.people.any((k) => k.key == p.key)) guesser.people.add((key: p.key, name: p.name, vpa: p.vpa));
  }

  /// Accepts the suggestions as they're shown now. Each answer can bring up new
  /// ones for the rest, and nobody has seen those yet.
  void acceptSuggestions() {
    for (final (q, g) in [for (final q in questions) (q, q.first.guess)]) {
      if (g != null) answer(q, g.people, about: g.about, category: g.category);
    }
  }

  void justMe(Iterable<List<ImportItem>> groups) {
    for (final g in groups.toList()) {
      answer(g, const []);
    }
  }

  void toggleSkip(ImportItem i) {
    i.skip = !i.skip;
    notifyListeners();
  }

  /// The AI model's answer for the payments of [group].
  void modelSays(List<ImportItem> group, {List<String>? people, String? about, SpendCategory? category}) {
    for (final i in group) {
      if (i.place != Place.ask || i.guess != null) continue;
      if (about != null && i.about.isEmpty) i.about = about;
      if (category != null && i.category == SpendCategory.other) i.category = category;
      if (people != null) {
        i.guess = Guess(people: people, about: i.about, category: i.category, sure: .5, why: 'AI guess', from: GuessFrom.model);
      }
    }
    notifyListeners();
  }
}
