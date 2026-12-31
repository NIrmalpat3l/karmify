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
  StatementRow row;
  final Narration text;

  /// Tells this line apart from every other one in the account.
  final String key;

  /// Where it was paid from, when that isn't the account the statement is for:
  /// a UPI app's statement can cover several. The last digits if it's new.
  int? home;
  String? newHome;

  /// The payment in Karmify that this is. It gets completed, not added again.
  Txn? match;

  /// Saved by an earlier import, but the wrong way round. It gets replaced.
  Txn? wrong;
  bool turned = false; // by you: the statement was read the other way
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
  bool get isNew => match == null && wrong == null && !imported;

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
        _txns = txns,
        _imported = imported,
        guesser = Guesser(pastPayments(txns), [for (final p in people) (key: p.key, name: p.name, vpa: p.vpa)]) {
    _read();
  }
  final List<Txn> _txns;
  final Map<String, int> _imported;

  final Statement statement;

  /// The account the statement is for. Without an id it will be added.
  final Account account;
  final List<Account> accounts;
  final Map<String, Paise> _balances;
  final Guesser guesser;

  /// Accounts a UPI app's statement mentions that aren't in Karmify yet, by
  /// their last 4 digits.
  final newAccounts = <String, Account>{};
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

  void _read() {
    final seen = <String, int>{};
    final all = <ImportItem>[];
    for (final r in statement.rows) {
      final n = readNarration(r.narration, reference: r.reference, card: statement.card);
      final base = '${r.date.year}-${r.date.month}-${r.date.day}|${r.debit ? '-' : '+'}${r.amount}|'
          '${r.balance != null ? 'b${r.balance}' : '${r.time?.inMinutes ?? ''}${_plain(r.narration)}'}';
      final again = seen[base] = (seen[base] ?? 0) + 1;
      final i = ImportItem(r, n, again == 1 ? base : '$base|$again');
      if (statement.app) _findHome(i);
      all.add(i);
    }
    items = all.reversed.toList();
    _match(first: true);
    for (final i in all) {
      if (i.place != Place.known) _sort(i);
    }
  }

  static String _plain(String? t) => (t ?? '').toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  void _findHome(ImportItem i) {
    final digits = i.text.account;
    if (digits == null) return;
    final ends = [for (final a in accounts) if (!a.archived && (a.last4 ?? '').isNotEmpty && a.last4!.endsWith(digits)) a];
    if (ends.length == 1) {
      if (ends.single.id != account.id) i.home = ends.single.id;
    } else if (ends.isEmpty && digits.length == 4 && digits != statement.last4 && digits != account.last4) {
      i.newHome = digits;
      final card = RegExp('credit card', caseSensitive: false).hasMatch(i.text.accountText ?? '');
      newAccounts.putIfAbsent(
          digits, () => Account(name: bankNamed(i.text.accountText ?? '') ?? (card ? 'Credit card' : 'Bank'), kind: card ? AccountKind.card : AccountKind.bank, last4: digits, color: accounts.length + 1 + newAccounts.length));
    }
  }

  /// A bank account that was added as a credit card, because its statement has
  /// no running balance. This is what it should be.
  Account? get corrected {
    final a = account;
    if (fixes == 0 || a.id == null || a.kind != AccountKind.card || statement.card || statement.app) return null;
    if (_txns.any((t) => (t.accountId == a.id || t.toAccountId == a.id) && t.source != 'statement')) return null; // you use it as a card
    return Account(
        id: a.id, name: RegExp('card', caseSensitive: false).hasMatch(a.name) ? statement.bank ?? 'Bank' : a.name, kind: AccountKind.bank, last4: a.last4, opening: a.opening, color: a.color, archived: a.archived);
  }

  int? _homeOf(ImportItem i) => i.newHome != null ? null : i.home ?? account.id;

  /// Finds each line's payment among the ones already in Karmify.
  void _match({bool first = false}) {
    final all = items.reversed.toList(); // oldest first
    final byId = {for (final t in _txns) t.id: t};
    final here = <String>{};
    for (final i in all) {
      i
        ..match = null
        ..wrong = null
        ..imported = false;
      if (_homeOf(i) == null) continue;
      final key = '${_homeOf(i)}|${i.key}';
      here.add(key);
      if (!_imported.containsKey(key)) continue;
      final t = byId[_imported[key]];
      if (t == null || t.isTransfer || t.isDebit == i.row.debit) {
        i.imported = true;
      } else if (first) {
        // You turned it around when you saved it.
        i
          ..row = i.row.turned()
          ..turned = true
          ..imported = true;
      } else if (canTurn(i)) {
        i.wrong = t;
      } else {
        i.imported = true;
      }
    }
    final taken = {for (final e in _imported.entries) if (here.contains(e.key)) e.value};
    // Saved from another statement, or from this one when it was read another
    // way. They need more than the amount to be the same payment.
    final before = {..._imported.values}..removeAll(taken);
    // Certain matches first, so a guess can't take a payment that belongs to
    // another line.
    for (final find in [_sameReference, _looksLike]) {
      for (final i in all) {
        if (i.imported || i.match != null || i.wrong != null) continue;
        final t = find(i, taken, before);
        if (t == null) continue;
        i.match = t;
        taken.add(t.id!);
      }
    }
    for (final i in all) {
      if (i.imported || i.match != null || i.wrong != null || !i.row.sure) continue;
      final t = _wrongWayRound(i, taken, before);
      if (t == null) continue;
      i.wrong = t;
      taken.add(t.id!);
    }
  }

  /// Whether a line that's already here can still be turned around: only if an
  /// import made it.
  bool canTurn(ImportItem i) {
    final id = _imported['${_homeOf(i)}|${i.key}'];
    if (id == null && i.match == null) return true;
    final t = id == null ? i.match : _txns.where((t) => t.id == id).firstOrNull;
    return t != null && t.source == 'statement' && !t.isTransfer;
  }

  static final _upiNumber = RegExp(r'^\d{12}$');

  static bool _otherNumber(Txn t, ImportItem i) {
    final a = t.reference, b = i.text.reference;
    return a != null && b != null && a != b && _upiNumber.hasMatch(a) && _upiNumber.hasMatch(b);
  }

  /// Whether it's the same line, going by its text.
  static bool _sameLine(Txn t, ImportItem i) {
    if (_otherNumber(t, i)) return false;
    if (t.reference != null && t.reference == i.text.reference) return true;
    final a = _plain(t.narration), b = _plain(i.row.narration);
    if (a.length > 5 && b.length > 5 && (a.contains(b) || b.contains(a))) return true;
    return samePayee(t.counterparty, t.vpa, i.text.payee, i.text.vpa) > .5;
  }

  static bool _sameDay(Txn t, ImportItem i) => t.at.year == i.row.date.year && t.at.month == i.row.date.month && t.at.day == i.row.date.day;

  Txn? _wrongWayRound(ImportItem i, Set<int> taken, Set<int> before) => [
        for (final t in _txns)
          if (before.contains(t.id) &&
              !taken.contains(t.id) &&
              t.source == 'statement' &&
              !t.isTransfer &&
              t.isDebit != i.row.debit &&
              t.amount == i.row.amount &&
              t.accountId == _homeOf(i) &&
              _sameDay(t, i) &&
              _sameLine(t, i))
            t,
      ].firstOrNull;

  Txn? _sameReference(ImportItem i, Set<int> taken, Set<int> before) {
    final ref = i.text.reference, home = _homeOf(i);
    if (ref == null || !_upiNumber.hasMatch(ref)) return null;
    for (final t in _txns) {
      if (t.reference != ref || t.amount != i.row.amount) continue;
      if (t.isTransfer) {
        final side = i.row.debit ? t.accountId : t.toAccountId;
        if (side == null || side == home) return t;
      } else if (t.isDebit == i.row.debit) {
        if (!taken.contains(t.id)) return t;
      } else if (home != t.accountId && t.accountId != null && parseNote(t.note ?? '', t.amount).owedToMe == 0) {
        return t; // the other end, in another account of yours
      }
    }
    return null;
  }

  Txn? _looksLike(ImportItem i, Set<int> taken, Set<int> before) {
    final r = i.row, home = _homeOf(i);
    final slow = i.text.channel != Channel.upi; // cards and cheques take days to show up
    Txn? best;
    var least = 1 << 30;
    for (final t in _txns) {
      if (t.amount != r.amount || (taken.contains(t.id) && !t.isTransfer)) continue;
      final fits = t.isTransfer ? home != null && (r.debit ? t.accountId : t.toAccountId) == home : t.isDebit == r.debit && (t.accountId == null || t.accountId == home);
      if (!fits) continue;
      // Two different UPI numbers are two payments.
      if (!t.isTransfer && _otherNumber(t, i)) continue;
      if (!t.isTransfer && before.contains(t.id) && !(_sameDay(t, i) && _sameLine(t, i))) continue;
      final days = r.date.difference(DateTime(t.at.year, t.at.month, t.at.day)).inHours / 24;
      if (days < -1.2 || days > (slow ? 4.2 : 1.2)) continue;
      if (t.isTransfer && (taken.contains(t.id) || before.contains(t.id)) && t.source != 'statement') continue;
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

    if (n.own) {
      final to = accounts.where((a) => !a.archived && a.id != _homeOf(i) && (a.last4 ?? '').isNotEmpty && RegExp('\\b${a.last4}\\b').hasMatch(n.payee ?? '')).firstOrNull;
      if (to != null && i.match == null) {
        i.kind = TxnKind.transfer;
        i.other = to.id;
        return done('Moved to ${to.name}');
      }
      i.about = 'Moved to another account';
      return;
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
  int get newCount => [for (final i in toSave) if (i.isNew) i].length;
  int get fixes => [for (final i in toSave) if (i.wrong != null) i].length;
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

  /// It was money in instead of money out, or the other way round.
  void turn(Iterable<ImportItem> which) {
    final all = which.toList();
    for (final i in all) {
      if (i._learned case final old?) guesser.forget(old);
      i
        ..row = i.row.turned()
        ..turned = !i.turned
        ..kind = TxnKind.payment
        ..person = null
        ..other = null
        ..people = const []
        ..about = ''
        ..category = SpendCategory.other
        ..guess = null
        ..why = null
        ..sorted = false
        ..byYou = false
        .._learned = null
        ..skip = false;
    }
    final was = {for (final i in items) i: (i.match, i.wrong, i.imported)};
    _match();
    for (final i in items) {
      if (i.place != Place.known && (all.contains(i) || was[i] != (i.match, i.wrong, i.imported)) && !i.byYou) _sort(i);
    }
    notifyListeners();
  }

  /// Swaps money in and money out on the whole statement.
  void turnAll() => turn([for (final i in items) if (canTurn(i)) i]);
  bool get anyTurned => items.any((i) => i.turned);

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
