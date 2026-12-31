import 'dart:math';

import 'money.dart';

/// Everything a statement's line says about which way its money went.
class Clue {
  const Clue({required this.amount, required this.left, required this.right, this.mark, this.said, required this.text, this.balance, this.balanceMark, required this.date});
  final Paise amount;
  final double left, right; // where the amount is printed
  final String? mark; // next to the amount: 'cr', 'dr', '+' or '-'
  final bool? said; // a column that says debit (true) or credit (false)
  final String text;
  final Paise? balance; // without its sign
  final String? balanceMark;
  final DateTime date;
}

enum TitleKind { out, into, balance }

/// The title of a column of amounts.
typedef Title = ({TitleKind kind, double left, double right});

/// Which way each line went, and whether that's certain.
class Directions {
  const Directions(this.newestFirst, this.out, this.sure, this.checked, this.balances, {this.owing = false});
  final bool newestFirst;
  final List<bool?> out; // null: nothing on the page says
  final List<bool> sure;

  /// The balance before, the amount and the balance after add up. Null when
  /// there's nothing to check against.
  final List<bool?> checked;
  final List<Paise?> balances; // with their signs
  final bool owing; // the balance is what you owe: it goes up when you spend
}

/// Works out money in and money out from all the clues together. Banks and apps
/// each show it differently: two columns, a sign, "Cr" after some amounts, a
/// debit/credit column, or only in the words. So nothing is taken for granted:
/// the clues that prove themselves on this statement explain the others.
///
/// [owes] is for cards and pay-later accounts, where spending may raise the
/// balance.
Directions workOutDirections(List<Clue> rows, {List<Title> titles = const [], bool owes = false, Set<Paise> opening = const {}}) {
  final n = rows.length;
  if (n == 0) return const Directions(false, [], [], [], []);

  // ---------- the running balance ----------
  // Its "Cr" or "Dr" can belong to the balance (overdrawn, or a card that's
  // paid too much) or be a column that says which way the payment went. Only
  // one of them adds up.
  List<Paise?> balances(String? below) => [
        for (final r in rows) r.balance == null ? null : (r.balanceMark == '-' || (below != null && r.balanceMark == below) ? -r.balance! : r.balance!),
      ];
  int fits(List<Paise?> b, bool newestFirst) {
    var k = 0;
    for (var i = 1; i < n; i++) {
      final (before, now) = newestFirst ? (i, i - 1) : (i - 1, i);
      if (b[before] != null && b[now] != null && (b[now]! - b[before]!).abs() == rows[now].amount) k++;
    }
    return k;
  }

  final byDate = rows.first.date.isAfter(rows.last.date);
  final tries = [
    for (final below in ['dr', 'cr', null])
      for (final newest in [byDate, !byDate])
        if (balances(below) case final b) (letters: below != null, balance: b, newest: newest, fits: fits(b, newest)),
  ];
  final best = tries.reduce((a, b) => b.fits > a.fits ? b : a);
  final newestFirst = best.fits == 0 ? byDate : best.newest;
  final balance = best.balance;
  final order = [for (var i = 0; i < n; i++) newestFirst ? n - 1 - i : i]; // oldest first

  // ---------- what each line says by itself ----------
  final said = <bool?>[
    for (final r in rows)
      r.said ??
          switch (r.mark) { 'dr' => true, 'cr' => false, _ => null } ??
          (best.letters ? null : switch (r.balanceMark) { 'dr' => true, 'cr' => false, _ => null }),
  ];
  // The same word on every line is part of the amount, not an answer.
  if (n > 2 && rows.every((r) => r.mark == null && r.said == null) && said.toSet().length == 1) said.fillRange(0, n, null);
  final words = [for (final r in rows) directionInWords(r.text)];

  // ---------- following the balance ----------
  final change = List<Paise?>.filled(n, null);
  final checked = List<bool?>.filled(n, null);
  for (var k = 1; k < n; k++) {
    final i = order[k], before = order[k - 1];
    if (balance[i] == null || balance[before] == null) continue;
    final d = balance[i]! - balance[before]!;
    checked[i] = d.abs() == rows[i].amount;
    if (checked[i]!) change[i] = d;
  }
  final first = order.first;
  if (balance[first] case final b?) {
    final up = opening.contains(b - rows[first].amount), down = opening.contains(b + rows[first].amount);
    if (up != down) {
      checked[first] = true;
      change[first] = up ? rows[first].amount : -rows[first].amount;
    }
  }

  // Where the titles say each column is.
  final columns = _columns(rows);
  final titled = _byTitle(rows, columns, titles);

  // On a card the balance is what you owe, so it goes up when you spend. The
  // other clues tell which kind it is.
  var normal = 0, owing = 0;
  for (var i = 0; i < n; i++) {
    final c = change[i];
    if (c == null || c == 0) continue;
    final out = said[i] ?? titled[columns[i]];
    final weight = out == null ? 1 : 3;
    final says = out ?? words[i];
    if (says == null) continue;
    (c < 0) == says ? normal += weight : owing += weight;
  }
  final turned = normal == owing ? owes : owing > normal;
  final chain = [for (final c in change) c == null || c == 0 ? null : (c < 0) != turned];
  // Without anything to confirm it, a balance could be either kind.
  final proven = normal != owing || !(owes || rows.every((r) => r.balanceMark == 'dr'));

  // ---------- the columns ----------
  final column = <int, bool>{};
  for (final c in columns.toSet()) {
    var out = 0, into = 0;
    for (var i = 0; i < n; i++) {
      if (columns[i] != c) continue;
      final says = said[i] ?? chain[i];
      if (says != null) says ? out++ : into++;
    }
    if (out + into > 0 && min(out, into) * 8 <= max(out, into)) {
      column[c] = out > into;
    } else if (out + into == 0 && titled[c] != null) {
      column[c] = titled[c]!;
    }
  }
  final split = titles.where((t) => t.kind != TitleKind.balance).length == 2 || column.values.toSet().length == 2;
  if (!split) column.clear(); // one column for both

  // ---------- signs ----------
  final signs = _signs(rows, [for (var i = 0; i < n; i++) said[i] ?? chain[i] ?? column[columns[i]] ?? words[i]], words, owes);

  final out = <bool?>[], sure = <bool>[];
  for (var i = 0; i < n; i++) {
    final strong = [said[i], if (proven) chain[i], column[columns[i]]].nonNulls.toList();
    final answer = said[i] ?? chain[i] ?? column[columns[i]] ?? signs[i] ?? words[i];
    out.add(answer);
    sure.add(answer != null && (strong.isEmpty ? signs[i] != null || words[i] != null : strong.every((s) => s == answer)));
  }
  return Directions(newestFirst, out, sure, checked, balance, owing: turned);
}

/// Which way a payment went, if its text says so.
bool? directionInWords(String text) {
  final t = text.trim();
  if (_outWords.hasMatch(t)) return true;
  if (_inWords.hasMatch(t)) return false;
  return null;
}

final _outWords = RegExp(
    r'^(?:paid|money sent|sent|payment|self transfer|transfer(?:red)?) to\b|^added to|/DR/|^WDL|^TO (?:TRANSFER|DEBIT|CASH)|^ATW|^NWD|^EAW|^POS\b|\bCASH WDL|\bPURCHASE\b',
    caseSensitive: false);
final _inWords = RegExp(
    r'^(?:money )?received from\b|^(?:refund|cashback)\b|/CR/|^DEP\b|^BY (?:TRANSFER|CASH|CLEARING)|REFUND|REVERSAL|PAYMENT RECEIVED|\bCASHBACK\b|\b(?:NEFT|IMPS|RTGS) CR\b|\bINTEREST ?PAID|\bINT\.? ?PD\b|\bSALARY\b',
    caseSensitive: false);

/// Puts the amounts in columns: two that share any width are in the same one.
/// Returns a number for each line.
List<int> _columns(List<Clue> rows) {
  final by = [for (var i = 0; i < rows.length; i++) i]..sort((a, b) => rows[a].left.compareTo(rows[b].left));
  final out = List.filled(rows.length, 0);
  var column = 0;
  var right = double.negativeInfinity;
  for (final i in by) {
    if (rows[i].left > right && right.isFinite) column++;
    right = rows[i].left > right ? rows[i].right : max(right, rows[i].right);
    out[i] = column;
  }
  return out;
}

/// Which column is money out and which is money in, going by the titles above
/// them. Titles and amounts can be lined up on the left, on the right or in the
/// middle, or the title on the left and the amounts on the right; the way that
/// fits the whole table best is used. A column it can't tell is left out.
Map<int, bool> _byTitle(List<Clue> rows, List<int> columns, List<Title> titles) {
  final both = [for (final t in titles) if (t.kind != TitleKind.balance) t];
  if (both.length != 2 || both[0].kind == both[1].kind) return const {};
  final sorted = [...titles]..sort((a, b) => a.left.compareTo(b.left));
  final ids = columns.toSet().toList()..sort();
  if (ids.length > 2) return const {};
  final spans = {
    for (final c in ids)
      c: (
        left: [for (var i = 0; i < rows.length; i++) if (columns[i] == c) rows[i].left].reduce(min),
        right: [for (var i = 0; i < rows.length; i++) if (columns[i] == c) rows[i].right].reduce(max),
      ),
  };

  double off(({double left, double right}) s, Title t, int way) {
    final next = sorted.where((x) => x.left > t.left + 1).firstOrNull;
    return switch (way) {
      0 => (s.left - t.left).abs(),
      1 => (s.right - t.right).abs(),
      2 => ((s.left + s.right) / 2 - (t.left + t.right) / 2).abs(),
      _ => 4 + max(0, t.left - s.left) + (next == null ? 0 : max(0, s.right - next.left)),
    };
  }

  double cost(List<Title> as) => [
        for (var way = 0; way < 4; way++)
          [for (final (k, c) in ids.indexed) off(spans[c]!, as[k], way)].fold<double>(0, (a, b) => a + b),
      ].reduce(min);

  final options = ids.length == 2
      ? [
          [both[0], both[1]],
          [both[1], both[0]],
        ]
      : [
          [both[0]],
          [both[1]],
        ];
  final costs = [for (final o in options) cost(o)];
  if ((costs[0] - costs[1]).abs() < 8) return const {}; // could be either
  final pick = options[costs[0] < costs[1] ? 0 : 1];
  return {for (final (k, c) in ids.indexed) c: pick[k].kind == TitleKind.out};
}

/// What + and - mean here, and what an amount without any mark means next to
/// ones that have it. Card statements often mark only what comes in, some with
/// "Cr", some with a plus and some with a minus.
List<bool?> _signs(List<Clue> rows, List<bool?> known, List<bool?> words, bool owes) {
  bool? vote(bool Function(Clue) which) {
    var out = 0, into = 0;
    for (var i = 0; i < rows.length; i++) {
      if (which(rows[i]) && known[i] != null) known[i]! ? out++ : into++;
    }
    return out == into ? null : out > into;
  }

  final plus = rows.where((r) => r.mark == '+').length, minus = rows.where((r) => r.mark == '-').length;
  final letters = {for (final r in rows) if (r.mark == 'cr' || r.mark == 'dr') r.mark!};
  final bare = rows.where((r) => r.mark == null).length;
  if (plus + minus == 0 && letters.isEmpty) return [for (final w in words) w ?? (owes ? true : null)];
  // A minus is money out, except on a card where most lines have no sign.
  final minusOut = plus > 0 ? true : vote((r) => r.mark == '-') ?? !(owes && bare > minus);
  final markedOut = {if (plus > 0) false, if (minus > 0) minusOut, for (final l in letters) l == 'dr'};
  final bareOut = markedOut.length == 1 ? !markedOut.single : vote((r) => r.mark == null);
  return [
    for (final r in rows) switch (r.mark) { '+' => false, '-' => minusOut, 'dr' => true, 'cr' => false, _ => bareOut },
  ];
}
