import 'dart:math';

import 'directions.dart';
import 'money.dart';
import 'narration.dart';

/// One word on a page of a statement, with where it sits. [top] grows
/// downwards.
class Word {
  const Word(this.text, {this.page = 1, required this.left, required this.right, required this.top, required this.bottom});
  final String text;
  final int page;
  final double left, right, top, bottom;
  double get middle => (top + bottom) / 2;
  double get center => (left + right) / 2;
}

/// One line of money in or out, as the bank printed it.
class StatementRow {
  const StatementRow({required this.date, required this.amount, required this.debit, required this.narration, this.reference, this.balance, this.time, this.checked, this.sure = true});
  final DateTime date;
  final Duration? time; // card statements often print it
  final Paise amount;
  final bool debit;
  final String narration;
  final String? reference; // from the reference column
  final Paise? balance; // after this line

  /// Whether the balance before it, the amount and the balance after it add up.
  /// Null when there's nothing to check it against.
  final bool? checked;

  /// False when nothing on the page says whether it was money in or out, or
  /// when it says both.
  final bool sure;

  StatementRow turned() => StatementRow(date: date, amount: amount, debit: !debit, narration: narration, reference: reference, balance: balance, time: time, checked: checked);

  DateTime get at => time == null ? date : date.add(time!);
}

class Statement {
  const Statement({this.bank, this.last4, this.card = false, this.rows = const [], this.closingSeen = false, this.unread = 0, this.app = false, this.totalsSeen = false});
  final String? bank;
  final String? last4;
  final bool card;
  final List<StatementRow> rows; // oldest first

  /// The last balance is also the closing balance the bank prints.
  final bool closingSeen;

  /// Lines that start like a payment but whose amount couldn't be read.
  final int unread;

  /// From a UPI app rather than a bank. It can cover several accounts.
  final bool app;

  /// What went out and what came in are both printed as totals.
  final bool totalsSeen;

  int get unsure => rows.where((r) => !r.sure).length;
  int get wrong => rows.where((r) => r.checked == false).length;

  /// Every line follows from the one before it, so nothing is missing between
  /// the first and the last, and no amount was misread.
  bool get addsUp => !card && unread == 0 && unsure == 0 && rows.length > 1 && rows.skip(1).every((r) => r.checked == true) && rows.first.checked != false;
}

/// Reads the payments out of a statement's words. It goes by what the lines
/// look like (a date on the left, amounts on the right) rather than by one
/// bank's template. See [workOutDirections] for how it tells money in from out.
Statement readStatement(List<Word> words) {
  final lines = _lines([for (final w in words) _plainSigns(w)]);
  final s = _read(lines, const _Rules());
  if (s.rows.length > 2) return s;
  // UPI apps can leave out the year and the decimals.
  final loose = _read(lines, _Rules(until: _period(lines), loose: true));
  return loose.rows.length > s.rows.length ? loose : s;
}

/// PDFs print a minus in several ways.
Word _plainSigns(Word w) {
  final t = w.text.replaceFirst(RegExp(r'^[\u2010-\u2015\u2212](?=$|[\d₹`RI])'), '-');
  return t == w.text ? w : Word(t, page: w.page, left: w.left, right: w.right, top: w.top, bottom: w.bottom);
}

/// How strictly a line has to look like a payment.
class _Rules {
  const _Rules({this.until, this.loose = false});
  final DateTime? until; // the statement's last day, for dates without a year
  final bool loose;

  DateTime? inYear(int day, int month) {
    final u = until;
    if (u == null || month < 1 || day < 1) return null;
    final d = DateTime(u.year, month, day);
    return d.day != day ? null : (d.isAfter(u) ? DateTime(u.year - 1, month, day) : d);
  }
}

/// The last date with a year that's printed anywhere: "1 DEC'26 - 31 DEC'26".
DateTime? _period(List<_Line> lines) {
  final named = RegExp(r"(\d{1,2})(?:st|nd|rd|th)?[ \-/]*([A-Za-z]{3,9})[ ,\-/]*'?(20\d{2}|\d{2})(?!\d|:)"), numeric = RegExp(r'(\d{1,2})[/\-.](\d{1,2})[/\-.](20\d{2})');
  DateTime? last;
  for (final l in lines) {
    for (final r in [named, numeric]) {
      for (final m in r.allMatches(l.text)) {
        if (r == named && !_months.containsKey(m[2]!.toLowerCase().substring(0, 3))) continue;
        final d = _date(m[1]!, m[2]!, m[3]!);
        if (d != null && (last == null || d.isAfter(last))) last = d;
      }
    }
  }
  return last;
}

Statement _read(List<_Line> lines, _Rules rules) {
  final heads = <int, _Head>{}; // by page
  for (var i = 0; i < lines.length; i++) {
    if (!heads.containsKey(lines[i].page)) {
      if (_Head.at(lines, i, rules) case final h?) heads[lines[i].page] = h;
    }
  }

  // Lines that start with a date. The payments' dates share a column; other
  // dates, such as the statement's own, don't.
  final starts = <int, _Start>{};
  for (var i = 0; i < lines.length; i++) {
    if (_Start.of(lines, i, rules) case final s?) starts[i] = s;
  }
  // Some print the amount a line lower than the date.
  if (starts.length > 1 && starts.values.every((s) => s.money.isEmpty)) {
    for (final e in starts.entries) {
      for (var j = e.key + 1; j < min(e.key + 4, lines.length) && !starts.containsKey(j) && lines[j].page == lines[e.key].page; j++) {
        final money = _Money.all(lines[j].words, 0, loose: rules.loose);
        if (money.isEmpty) continue;
        e.value.money.addAll(money);
        break;
      }
    }
  }
  final withMoney = [for (final s in starts.values) if (s.money.isNotEmpty) s.dateLeft];
  if (withMoney.isEmpty) return Statement(bank: _bank(lines), last4: _last4(lines));
  final column = _mostCommon(withMoney);
  starts.removeWhere((i, s) => (s.dateLeft - column).abs() > 8 || (heads[lines[i].page]?.below(lines[i]) == false));
  final rows = [for (final e in starts.entries) (line: e.key, s: e.value)];

  final paid = [for (final r in rows) if (r.s.money.isNotEmpty) r.s];
  if (paid.isEmpty) return Statement(bank: _bank(lines), last4: _last4(lines));
  final head = heads.values.where((h) => h.balance != null).firstOrNull ?? heads.values.firstOrNull;
  final typeLeft = _typeColumn(paid);
  final two = [for (final s in paid) if (s.money.length == 2) s.money];
  final zeros = two.isNotEmpty && two.every((m) => (m[0].value == 0) != (m[1].value == 0)); // "0.00" in the empty column
  final balances = head?.balance != null || (!zeros && paid.where((s) => s.money.length > 1).length * 2 > paid.length);
  final app = paid.where((s) => _appText.hasMatch(s.words.map((w) => w.text).join(' '))).length * 2 > paid.length;
  final textLeft = _mostCommon([for (final s in paid) if (s.words.isNotEmpty) s.words.first.left]);
  final moneyLeft = paid.map((s) => s.money.first.word.left).reduce(min);
  final textRight = [
    moneyLeft,
    ?typeLeft,
    for (final s in paid) ?s.refWord?.left,
    if (!app) ?_nextColumn([for (final s in paid) s.words], textLeft),
  ].reduce(min);

  // Which lines of text belong to which payment.
  bool isText(_Line l) =>
      l.words.isNotEmpty && l.words.first.left >= textLeft - 4 && l.words.first.left < textRight && !_foot.hasMatch(l.text) && l.money.isEmpty;
  final first = rows.first.line;
  final above = [
    for (var i = first - 1; i >= 0 && lines[i].page == lines[first].page; i--)
      if (heads[lines[i].page]?.below(lines[i]) == true && isText(lines[i])) i,
  ];
  final centred = above.isNotEmpty; // the date sits halfway down its text
  final more = <int, List<int>>{for (final r in rows) r.line: [r.line]};
  int? current;
  _Line? last;
  final times = <int, Duration>{}; // printed under the date
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    if (more.containsKey(i)) {
      current = i;
      last = l;
      continue;
    }
    if (current != null && !centred && l.words.first.left < textLeft - 4 && l.page == lines[current].page && l.top - (last?.bottom ?? l.top) < l.height * 2.2) {
      if (_clockAt(l.words, 0) case final c? when !times.containsKey(current)) {
        times[current] = c.time;
        more[current]!.add(i);
        last = l;
        continue;
      }
    }
    if (!isText(l)) {
      // A year or the like under the date is part of the row; anything else ends it.
      if (l.words.first.left < textLeft - 4 && !_bareYear.hasMatch(l.words.first.text)) current = centred ? current : null;
      if (_bareYear.hasMatch(l.words.first.text) && l.words.length > 1 && current != null && !centred) {
        more[current]!.add(i);
        last = l;
      }
      continue;
    }
    if (centred) {
      final near = [for (final r in rows) if (lines[r.line].page == l.page) r.line]
        ..sort((a, b) => (lines[a].middle - l.middle).abs().compareTo((lines[b].middle - l.middle).abs()));
      if (near.isNotEmpty && (lines[near.first].middle - l.middle).abs() < l.height * 8) more[near.first]!.add(i);
      continue;
    }
    if (current == null || last == null) continue;
    final next = l.page != last.page;
    if (next ? heads[l.page]?.below(l) != true : l.top - last.bottom > l.height * 2.2) {
      if (!next) current = null;
      continue;
    }
    more[current]!.add(i);
    last = l;
  }

  final columnRight = [
    for (final e in more.entries)
      for (final i in e.value) ..._textOf(lines[i], starts[i], textLeft, textRight).map((w) => w.right),
  ].fold<double>(0, max);

  var unread = 0;
  final read = <_Row>[];
  final opening = <Paise>{}, closing = <Paise>{};
  _summaries(lines, opening, closing);
  final balanceFirst = balances && _balanceFirst(paid);
  final balanceRight = _mostCommon([for (final s in paid) if (s.money.length > 1) (balanceFirst ? s.money.first : s.money.last).word.right]);
  for (final r in rows) {
    final pieces = [for (final i in more[r.line]!..sort()) _textOf(lines[i], starts[i], textLeft, textRight)];
    final text = app ? _besideEachOther(pieces) : _join([for (final p in pieces) if (p.isNotEmpty) p], columnRight);
    final money = r.s.money;
    if (_opening.hasMatch(text) && money.length <= 1 + (balances ? 1 : 0)) {
      opening.addAll(money.map((m) => m.signed));
      continue;
    }
    if (_closing.hasMatch(text)) {
      closing.addAll(money.map((m) => m.signed));
      continue;
    }
    // Some banks print the balance only once a day.
    final alone = balances && money.length == 1 && (money.single.word.right - balanceRight).abs() > 4;
    final balance = !balances || alone || money.isEmpty ? null : (balanceFirst ? money.first : money.last);
    final amounts = money.where((m) => m != balance && m.value > 0).toList();
    if (amounts.length != 1) {
      if (text.isNotEmpty) unread++;
      continue;
    }
    read.add(_Row(r.s, text, amounts.single, balance, r.s.time ?? times[r.line]));
  }

  final intro = lines.sublist(0, first).map((l) => l.text).join('\n').toLowerCase();
  final owes = RegExp(r'credit card|card statement|pay ?later|outstanding|amount due').hasMatch(intro) && !RegExp(r'savings|current account|\ba/c type').hasMatch(intro);
  final way = workOutDirections([
    for (final r in read)
      Clue(
          amount: r.amount.value,
          left: r.amount.word.left,
          right: r.amount.word.right,
          mark: r.amount.mark,
          said: r.s.said,
          text: r.text,
          balance: r.balance?.value,
          balanceMark: r.balance?.mark,
          date: r.time == null ? r.s.date : r.s.date.add(r.time!)),
  ], titles: head?.titles ?? const [], owes: owes, opening: opening);
  final out = <StatementRow>[
    for (final (i, r) in read.indexed)
      StatementRow(
          date: r.s.date,
          time: r.time,
          amount: r.amount.value,
          debit: way.out[i] ?? true,
          sure: way.sure[i],
          narration: r.text,
          reference: r.s.refWord == null || r.s.refWord!.text == '-' ? null : r.s.refWord!.text,
          balance: way.balances[i],
          checked: way.checked[i]),
  ];
  if (way.newestFirst) out.setAll(0, out.reversed.toList());

  // Totals printed outside the table.
  final used = {for (final e in more.values) ...e};
  final printed = {for (final (i, l) in lines.indexed) if (!used.contains(i)) for (final p in _allMoney(l)) p.abs()};
  final spent = out.where((r) => r.debit).fold<int>(0, (a, r) => a + r.amount), got = out.where((r) => !r.debit).fold<int>(0, (a, r) => a + r.amount);
  final outside = [for (final (i, l) in lines.indexed) if (!used.contains(i)) l.text].join('\n').toLowerCase();
  return Statement(
    bank: app ? _bankOf(out, _paidFrom(out)) : _bank(lines.sublist(0, first)) ?? _bank(lines),
    last4: app ? _paidFrom(out) : _last4(lines.sublist(0, first)) ?? _last4(lines),
    // With a running balance, that says what kind of account it is.
    card: !app && (balances ? way.owing : owes || outside.contains('credit card statement')),
    rows: out,
    closingSeen: out.isNotEmpty && out.last.balance != null && closing.contains(out.last.balance),
    unread: unread,
    app: app,
    totalsSeen: out.length > 1 && unread == 0 && (spent == 0 || printed.contains(spent)) && (got == 0 || printed.contains(got)),
  );
}

/// How UPI apps start the text of a payment.
final _appText = appStart;

/// The account most of an app's payments were made from.
String? _paidFrom(List<StatementRow> rows) {
  final n = <String, int>{};
  for (final r in rows) {
    if (readNarration(r.narration).account case final a? when a.length == 4) n[a] = (n[a] ?? 0) + 1;
  }
  return n.isEmpty ? null : n.entries.reduce((a, b) => b.value > a.value ? b : a).key;
}

String? _bankOf(List<StatementRow> rows, String? last4) {
  if (last4 == null) return null;
  for (final r in rows) {
    final n = readNarration(r.narration);
    if (n.account == last4) return bankNamed(n.accountText ?? '');
  }
  return null;
}

/// A column that says "DEBIT" or "CR" on most lines, before the amount or at
/// the start of the text. Takes it out of the texts and returns where it is.
double? _typeColumn(List<_Start> rows) {
  final type = RegExp(r'^\(?(dr|cr|debit|credit)(?:ed)?\)?\.?$', caseSensitive: false);
  for (final end in [true, false]) {
    final has = [for (final s in rows) if (s.words.length > 1 && type.hasMatch((end ? s.words.last : s.words.first).text)) s];
    if (has.length < 2 && rows.length > 1 || has.length * 10 < rows.length * 7) continue;
    double? left;
    for (final s in has) {
      final w = end ? s.words.removeLast() : s.words.removeAt(0);
      s.said = type.firstMatch(w.text)![1]!.toLowerCase().startsWith('d');
      if (end) left = min(left ?? w.left, w.left);
    }
    return left;
  }
  return null;
}

/// Whether the first amount on each line is the balance: only then does it
/// follow from line to line.
bool _balanceFirst(List<_Start> rows) {
  final two = [for (final s in rows) if (s.money.length > 1) s.money];
  int fits(bool first) {
    var up = 0, down = 0;
    for (var i = 1; i < two.length; i++) {
      Paise b(List<_Money> m) => (first ? m.first : m.last).signed;
      bool has(List<_Money> m, int d) => m.any((x) => x != (first ? m.first : m.last) && x.value == d);
      final d = (b(two[i]) - b(two[i - 1])).abs();
      if (d > 0 && has(two[i], d)) up++;
      if (d > 0 && has(two[i - 1], d)) down++;
    }
    return max(up, down);
  }

  final yes = fits(true);
  return yes > 1 && yes > fits(false);
}

// ---------- lines ----------

class _Line {
  _Line(this.words)
      : top = words.map((w) => w.top).reduce(min),
        bottom = words.map((w) => w.bottom).reduce(max);
  final List<Word> words; // left to right
  final double top, bottom;
  int get page => words.first.page;
  double get middle => (top + bottom) / 2;
  double get height => max(bottom - top, 4);
  late final String text = words.map((w) => w.text).join(' ');
  late final List<_Money> money = _Money.all(words, 0);
}

List<_Line> _lines(List<Word> words) {
  final pages = <int, List<Word>>{};
  for (final w in words) {
    if (w.text.trim().isNotEmpty) pages.putIfAbsent(w.page, () => []).add(w);
  }
  final out = <_Line>[];
  for (final p in pages.keys.toList()..sort()) {
    final list = pages[p]!..sort((a, b) => a.middle.compareTo(b.middle));
    var line = <Word>[];
    double top = 0, bottom = 0;
    for (final w in list) {
      // "pm" sits lower than the "07:33" before it, but shares most of its height.
      final shared = min(bottom, w.bottom) - max(top, w.top);
      if (line.isNotEmpty && (w.middle < bottom - (bottom - top) * .25 || shared > min(bottom - top, w.bottom - w.top) * .5)) {
        line.add(w);
        // A tall word, such as a logo, mustn't swallow the lines around it.
        if (w.bottom - w.top < (bottom - top) * 1.6) (top, bottom) = (min(top, w.top), max(bottom, w.bottom));
        continue;
      }
      if (line.isNotEmpty) out.add(_Line(line..sort((a, b) => a.left.compareTo(b.left))));
      line = [w];
      (top, bottom) = (w.top, w.bottom);
    }
    if (line.isNotEmpty) out.add(_Line(line..sort((a, b) => a.left.compareTo(b.left))));
  }
  return out;
}

double _mostCommon(List<double> xs) {
  if (xs.isEmpty) return 0;
  var best = xs.first, n = 0;
  for (final x in xs) {
    final c = xs.where((y) => (y - x).abs() <= 4).length;
    if (c > n) (best, n) = (x, c);
  }
  return best;
}

// ---------- the table's header ----------

/// Where the amount columns are, from the words above them.
class _Head {
  _Head(this.page, this.bottom, this.titles);
  final int page;
  final double bottom;
  final List<Title> titles;
  Title? get balance => titles.where((t) => t.kind == TitleKind.balance).firstOrNull;

  bool below(_Line l) => l.page == page && l.top >= bottom - 1;

  static _Head? at(List<_Line> lines, int i, _Rules rules) {
    // The titles can take up to three lines ("Withdrawal / Amt.").
    final l = lines[i];
    if (!l.words.any((w) => _titleDate.hasMatch(w.text.toLowerCase()))) return null;
    final near = [l, for (var j = i + 1; j < min(i + 3, lines.length); j++) if (lines[j].page == l.page && lines[j].top - l.bottom < l.height * 2.5 && lines[j].money.isEmpty && _Start.of(lines, j, rules) == null) lines[j]];
    bool has(RegExp r) => near.any((n) => n.words.any((w) => r.hasMatch(w.text.toLowerCase())));
    if (!has(_titleText)) return null;
    // Only the lines that hold titles count, not a first row's text.
    final rows = [l, for (final n in near.skip(1)) if (n.words.every((w) => _title.hasMatch(w.text))) n];
    final titles = _titles(rows);
    if (titles.isEmpty && !has(RegExp(r'^amount'))) return null;
    return _Head(l.page, rows.last.bottom, titles);
  }

  static List<Title> _titles(List<_Line> rows) {
    final groups = <({Set<TitleKind> kinds, double left, double right})>[];
    for (final l in rows) {
      var kinds = <TitleKind>{};
      double left = 0, right = double.negativeInfinity;
      var joined = false; // by a slash: "Debit / Credit" is one column
      void end() {
        if (right.isFinite) groups.add((kinds: kinds, left: left, right: right));
        (kinds, right, joined) = ({}, double.negativeInfinity, false);
      }

      for (final (i, w) in l.words.indexed) {
        final t = w.text.toLowerCase(), before = i == 0 ? '' : l.words[i - 1].text.toLowerCase();
        final kind = {
          if (_titleOut.hasMatch(t) || (t == 'out' && _moneyWord.hasMatch(before))) TitleKind.out,
          if (_titleIn.hasMatch(t) || (t == 'in' && _moneyWord.hasMatch(before))) TitleKind.into,
          if (_titleBalance.hasMatch(t)) TitleKind.balance,
        };
        final other = kind.isNotEmpty && kinds.isNotEmpty && kinds.intersection(kind).isEmpty && !joined;
        if (w.left - right > l.height * .8 || other) end();
        if (!right.isFinite) left = w.left;
        right = max(right, w.right);
        kinds.addAll(kind);
        joined = RegExp(r'^[/&|]$|/$').hasMatch(t);
      }
      end();
    }
    final out = <Title>[];
    for (final g in groups) {
      if (g.kinds.length != 1 || out.any((t) => t.kind == g.kinds.single)) continue;
      // With what's printed above or below it in the same column.
      final same = [for (final o in groups) if (o.kinds.isEmpty && o.left < g.right && o.right > g.left && o.right - o.left < 120) o];
      out.add((kind: g.kinds.single, left: [g.left, for (final o in same) o.left].reduce(min), right: [g.right, for (final o in same) o.right].reduce(max)));
    }
    return out;
  }
}

final _titleDate = RegExp(r'date|^txn$');
final _titleText = RegExp(r'narration|description|particular|detail|remark|transaction|reference');
final _titleOut = RegExp(r'withdraw|debit|^\(?dr\.?\)?$|dr[/|]cr|cr[/|]dr|^spent$');
final _titleIn = RegExp(r'deposit|credit|^\(?cr\.?\)?$|dr[/|]cr|cr[/|]dr|^received$');
final _titleBalance = RegExp(r'balance|outstanding');
final _moneyWord = RegExp(r'^(?:money|paid)$');
final _title = RegExp(r'date|txn|transaction|narration|description|particular|detail|remark|ref|chq|cheque|no\.?$|number|withdraw|debit|deposit|credit|balance|amt|amount|value|^dt|time|reward|^pi$|^\(?(inr|rs\.?|₹|`|dr|cr|dr/cr)\)?$|^[/&|()]$|mode|branch|code|closing|init|money|paid|^in$|^out$|type|outstanding|spent|received|account|notes?|tags?|^s(r|l)?$', caseSensitive: false);

// ---------- a payment's first line ----------

const _months = {'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6, 'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12};
final _numericDate = RegExp(r'^(\d{1,2})[/\-.](\d{1,2})[/\-.](\d{4}|\d{2})[|,]?$');
final _namedDate = RegExp(r'^(\d{1,2})[/\-]([A-Za-z]{3,9})[/\-](\d{4}|\d{2})[|,]?$');
final _bareYear = RegExp(r'^20\d{2}[|,]?$');
final _clock = RegExp(r'^\|?(\d{1,2}):(\d{2})(?::(\d{2}))?(am|pm)?$', caseSensitive: false);
final _half = RegExp(r'^([ap])\.?m\.?$', caseSensitive: false);

/// The time at [i] in [w], and how many words it takes.
({Duration time, int used})? _clockAt(List<Word> w, int i) {
  final m = i < w.length ? _clock.firstMatch(w[i].text) : null;
  if (m == null) return null;
  final after = m[4] == null && i + 1 < w.length ? _half.firstMatch(w[i + 1].text) : null;
  final next = after == null ? null : after[1];
  final half = (m[4] ?? next)?.toLowerCase();
  var h = int.parse(m[1]!);
  if (half != null) h = h % 12 + (half.startsWith('p') ? 12 : 0);
  if (h > 23 || int.parse(m[2]!) > 59) return null;
  return (time: Duration(hours: h, minutes: int.parse(m[2]!), seconds: int.tryParse(m[3] ?? '') ?? 0), used: next == null ? 1 : 2);
}

DateTime? _date(String d, String m, String y) {
  final day = int.parse(d), month = int.tryParse(m) ?? _months[m.toLowerCase().substring(0, 3)] ?? 0;
  final year = y.length == 2 ? 2000 + int.parse(y) : int.parse(y);
  if (month < 1 || month > 12 || day < 1 || day > 31 || year < 2000 || year > 2100) return null;
  final t = DateTime(year, month, day);
  return t.day == day ? t : null;
}

/// The date at [i] in [w], and how many words it takes.
({DateTime date, int used})? _dateAt(List<Word> w, int i, [_Line? below, _Rules rules = const _Rules()]) {
  if (i < 0 || i >= w.length) return null;
  for (final r in [_numericDate, _namedDate]) {
    if (r.firstMatch(w[i].text) case final m?) {
      final d = _date(m[1]!, m[2]!, m[3]!);
      return d == null ? null : (date: d, used: 1);
    }
  }
  // "Dec 24, 2026"
  if (i + 2 < w.length && _isMonth(w[i].text) && RegExp(r'^\d{1,2},?$').hasMatch(w[i + 1].text) && _bareYear.hasMatch(w[i + 2].text)) {
    final d = _date(w[i + 1].text.replaceAll(',', ''), w[i].text, w[i + 2].text.substring(0, 4));
    return d == null ? null : (date: d, used: 3);
  }
  if (i + 1 >= w.length || !RegExp(r'^\d{1,2}$').hasMatch(w[i].text)) return null;
  // "24 Dec'26"
  if (RegExp(r"^([A-Za-z]{3,9})'(\d{2})$").firstMatch(w[i + 1].text) case final m? when _isMonth(m[1]!)) {
    final d = _date(w[i].text, m[1]!, m[2]!);
    return d == null ? null : (date: d, used: 2);
  }
  if (!RegExp(r'^[A-Za-z]{3,9},?$').hasMatch(w[i + 1].text)) return null;
  final month = w[i + 1].text.replaceAll(',', '');
  if (!_months.containsKey(month.toLowerCase().substring(0, 3))) return null;
  // "10 Dec 10 Dec" is two dates, not the year 2010.
  final again = i + 3 < w.length && w[i + 2].text.length < 4 && _months.containsKey(w[i + 3].text.toLowerCase());
  if (!again && i + 2 < w.length && RegExp(r'^(\d{4}|\d{2})[|,]?$').hasMatch(w[i + 2].text)) {
    final d = _date(w[i].text, month, w[i + 2].text.replaceAll(RegExp(r'[|,]'), ''));
    return d == null ? null : (date: d, used: 3);
  }
  // SBI prints "1 Dec" with "2026" under it.
  final year = below?.words.where((y) => _bareYear.hasMatch(y.text) && y.left < w[i + 1].right && y.right > w[i].left - 2).firstOrNull;
  if (year == null) {
    final d = _isMonth(month) ? rules.inYear(int.parse(w[i].text), _months[month.toLowerCase().substring(0, 3)]!) : null;
    return d == null ? null : (date: d, used: 2);
  }
  final d = _date(w[i].text, month, year.text.substring(0, 4));
  return d == null ? null : (date: d, used: 2);
}

bool _isMonth(String t) => RegExp(r'^(?:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\.?$', caseSensitive: false).hasMatch(t);

final _refWord = RegExp(r'^(?:[A-Z]{0,6}\d{8,}|-)$');

class _Start {
  _Start(this.date, this.dateLeft, this.time, this.words, this.refWord, this.money);
  final DateTime date;
  final double dateLeft;
  final Duration? time;
  final List<Word> words; // what it says, between the dates and the amounts
  final Word? refWord;
  final List<_Money> money;
  bool? said; // a debit or credit column

  static _Start? of(List<_Line> lines, int i, _Rules rules) {
    final w = lines[i].words;
    final below = i + 1 < lines.length && lines[i + 1].page == lines[i].page ? lines[i + 1] : null;
    var at = 0;
    var d = _dateAt(w, 0, below, rules);
    if (d == null && w.length > 1 && RegExp(r'^\d{1,4}$').hasMatch(w[0].text)) d = _dateAt(w, at = 1, below, rules); // a line number first
    if (d == null) return null;
    final left = w[at].left;
    var from = at + d.used;
    if (from < w.length && w[from].text == '|') from++;
    Duration? time;
    if (from < w.length) {
      if (_clockAt(w, from) case final c?) {
        time = c.time;
        from += c.used;
      } else if (_dateAt(w, from, below) case final v?) {
        from += v.used; // the value date
      }
    }
    final money = _Money.all(w, from, loose: rules.loose);
    var to = money.isEmpty ? w.length : money.first.start;
    // Before the amounts: the value date, and before that a reference column.
    if (to - 1 >= from && _dateAt(w, to - 1) != null) {
      to--;
    } else if (to - 3 >= from && _dateAt(w, to - 3)?.used == 3) {
      to -= 3;
    }
    Word? ref;
    if (to - 1 > from && _refWord.hasMatch(w[to - 1].text) && w[to - 1].left - w[to - 2].right > lines[i].height * .8) ref = w[--to];
    return _Start(d.date, left, time, [...w.sublist(from, max(from, to))], ref, money);
  }
}

// ---------- amounts ----------

class _Money {
  _Money(this.word, this.start, this.value, this.mark);
  final Word word;
  final int start; // index of its first word, counting a sign or ₹ before it
  final Paise value;
  final String? mark; // 'cr', 'dr', '+' or '-'

  /// As an opening or closing balance: below zero when overdrawn.
  Paise get signed => mark == 'dr' || mark == '-' ? -value : value;

  static final _form = RegExp(r'^([+\-]?)(?:₹|`|Rs\.?|INR)?([+\-]?)((?:\d[\d,]*)?\d\.\d{2})(-?)(?:\(?(cr|dr|c|d)\)?)?$', caseSensitive: false);
  /// UPI apps leave out ".00", so then it takes a ₹ to be an amount.
  static final _whole = RegExp(r'^([+\-]?)(₹|`|Rs\.?|INR)?([+\-]?)(\d[\d,]*(?:\.\d{1,2})?)$', caseSensitive: false);
  static final _currency = RegExp(r'^[+\-]?(?:₹|`|Rs\.?|INR)$', caseSensitive: false);
  static final _before = RegExp(r'^(?:[+\-]?(?:₹|`|Rs\.?|INR)|C|[+\-])$', caseSensitive: false);
  static final _after = RegExp(r'^\(?(cr|dr|c|d)\)?\.?$', caseSensitive: false);

  /// The amounts at the end of a line. Those inside the text don't count.
  static List<_Money> all(List<Word> w, int from, {bool loose = false}) {
    final out = <_Money>[];
    bool close(int i) => _gap(w, i + 1) < .9;
    for (var i = from; i < w.length; i++) {
      final m = _form.firstMatch(w[i].text), bare = m == null ? _whole.firstMatch(w[i].text) : null;
      if (m == null) {
        final rupees = bare != null && (bare[2] != null || (i > from && _currency.hasMatch(w[i - 1].text) && close(i - 1)));
        if (bare == null || !(rupees || (loose && i == w.length - 1 && i > from))) continue;
      }
      final value = parseRupees(m?[3] ?? bare![4]!);
      if (value == null) continue;
      var start = i;
      String? sign = [m?[1], m?[2], m?[4], bare?[1], bare?[3]].where((s) => s != null && s.isNotEmpty).firstOrNull;
      // Card statements print "+ ₹ 500.00", where the ₹ can come out as a C.
      while (start - 1 >= from && _before.hasMatch(w[start - 1].text) && close(start - 1) && out.every((o) => o.word != w[start - 1])) {
        if (RegExp(r'^[+\-]').firstMatch(w[start - 1].text) case final s?) sign ??= s[0];
        start--;
      }
      String? mark = m?[5];
      if (mark == null && i + 1 < w.length) mark = _after.firstMatch(w[i + 1].text)?[1];
      mark = switch (mark?.toLowerCase()) { 'cr' || 'c' => 'cr', 'dr' || 'd' => 'dr', _ => sign };
      out.add(_Money(w[i], start, value, mark));
    }
    // "PAID 20.00 TO X" in the text: only keep the ones with no text after them.
    var keep = out.length;
    var next = w.length;
    for (var k = out.length - 1; k >= 0; k--) {
      final end = w.indexOf(out[k].word) + 1;
      final between = [for (var i = end; i < next; i++) w[i].text].where((t) => !_after.hasMatch(t) && !_filler.hasMatch(t));
      if (between.isNotEmpty) break;
      keep = k;
      next = out[k].start;
    }
    return out.sublist(keep);
  }

  static final _filler = RegExp(r'^(?:[-–|•●l]|₹|0|\d{1,2}/\d{1,2}/\d{2,4})$');
}

class _Row {
  _Row(this.s, this.text, this.amount, this.balance, this.time);
  final _Start s;
  final String text;
  final _Money amount;
  final _Money? balance;
  final Duration? time;
}

// ---------- the text ----------

final _foot = RegExp(
    r'^\*|^page\b|page no|statement ?summary|closing ?balance|opening ?balance|brought forward|computer.generated|system.generated|registered ?office|bank ?limited|gstin|^total|contents of this statement|end of statement|does not require|^note:? this|^powered by|^for any quer|^contact us|^self transfer payments',
    caseSensitive: false);
final _opening = RegExp(r'opening ?bal|brought ?f(orwar|w)?d|^b/f\b', caseSensitive: false);
final _closing = RegExp(r'closing ?bal|carried ?f(orwar|w)?d|^c/f\b', caseSensitive: false);

List<Word> _textOf(_Line l, _Start? s, double left, double right) =>
    s != null ? [for (final w in s.words) if (w.left < right - 1) w] : [for (final w in l.words) if (w.left >= left - 4 && w.left < right - 1) w];

/// The space before word [i], in letter heights. A dash has hardly any height of
/// its own, so its neighbour counts too.
double _gap(List<Word> w, int i) => (w[i].left - w[i - 1].right) / max(w[i].bottom - w[i].top, w[i - 1].bottom - w[i - 1].top);

/// Where another column starts to the right of the text: most rows have a word
/// starting there, mostly with a wide gap before it, and none runs across it.
double? _nextColumn(List<List<Word>> rows, double textLeft) {
  final full = [for (final r in rows) if (r.length > 1) r];
  if (full.length < 2) return null;
  final candidates = <double>{for (final r in full) for (final w in r.skip(1)) w.left}.toList()..sort();
  for (final x in candidates) {
    if (x < textLeft + 20) continue;
    final gaps = <double>[
      for (final r in full)
        for (var i = 1; i < r.length; i++)
          if ((r[i].left - x).abs() < 1.5) _gap(r, i),
    ]..sort();
    if (gaps.length * 2 <= rows.length || gaps[gaps.length ~/ 2] < 1) continue;
    if (rows.any((r) => r.any((w) => w.left < x - 1.5 && w.right > x + 1.5))) continue;
    return x;
  }
  return null;
}

/// Puts a text that was wrapped over several lines back together. When a line
/// runs to the edge of its column, the word was cut and goes on below it.
String _join(List<List<Word>> pieces, double edge) {
  final b = StringBuffer();
  var glue = true;
  for (final p in pieces) {
    final text = p.map((w) => w.text).join(' ');
    if (!glue && !RegExp(r'^[/\-@*]').hasMatch(text)) b.write(' ');
    b.write(text);
    final char = (p.last.right - p.first.left) / text.length;
    glue = RegExp(r'[/\-@*]$').hasMatch(text) || p.last.right > edge - char * 1.2;
  }
  return b.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// An app's text. Its lines are complete, and it can have notes and the account
/// in columns of their own: those come after it, with a bar in between.
String _besideEachOther(List<List<Word>> pieces) {
  final columns = <double, List<String>>{};
  for (final line in pieces) {
    var from = 0;
    for (var i = 1; i <= line.length; i++) {
      if (i < line.length && _gap(line, i) < 1.5) continue;
      final left = line[from].left;
      final at = columns.keys.where((x) => (x - left).abs() < 8).firstOrNull ?? left;
      (columns[at] ??= []).add(line.sublist(from, i).map((w) => w.text).join(' '));
      from = i;
    }
  }
  return [for (final x in columns.keys.toList()..sort()) columns[x]!.join(' ')].join(' | ').replaceAll(RegExp(r'\s+'), ' ').trim();
}

// ---------- the rest of the page ----------

/// Amounts printed as the opening or closing balance, next to those words or
/// in the row under them.
void _summaries(List<_Line> lines, Set<Paise> opening, Set<Paise> closing) {
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i], o = _opening.hasMatch(l.text), c = _closing.hasMatch(l.text);
    if (!o && !c) continue;
    final all = _allMoney(l);
    final from = all.isNotEmpty ? all : [for (var j = i + 1; j < min(i + 4, lines.length); j++) ..._allMoney(lines[j])].take(8);
    if (o) opening.addAll(from);
    if (c) closing.addAll(from);
  }
}

Iterable<Paise> _allMoney(_Line l) => [
      for (final (i, w) in l.words.indexed)
        if (_Money._form.firstMatch(w.text) case final m?) ...[
          if (parseRupees(m[3]!) case final v?)
            (m[5] ?? (i + 1 < l.words.length ? l.words[i + 1].text : '')).toLowerCase().startsWith('d') || m[1] == '-' ? -v : v,
        ] else if (_Money._whole.firstMatch(w.text) case final m? when m[2] != null || (i > 0 && _Money._currency.hasMatch(l.words[i - 1].text)))
          ?parseRupees(m[4]!),
    ];

const _banks = {
  'SBI Card': r'sbi ?card',
  'HDFC': r'hdfc',
  'SBI': r'state bank of india|\bsbi\b|onlinesbi',
  'ICICI': r'icici',
  'Axis': r'axis ?bank',
  'Kotak': r'kotak',
  'IDFC FIRST': r'idfc',
  'Yes Bank': r'yes ?bank',
  'IndusInd': r'indusind',
  'PNB': r'punjab national',
  'Bank of Baroda': r'bank of baroda|bobcard',
  'Canara': r'canara',
  'Union Bank': r'union bank',
  'Federal': r'federal bank',
  'AU': r'au small finance',
};

/// The bank named in [text], if there is one.
String? bankNamed(String text) {
  final t = text.toLowerCase();
  return [for (final e in _banks.entries) if (RegExp(e.value).hasMatch(t)) e.key].firstOrNull;
}

String? _bank(List<_Line> lines) {
  // Other banks' names appear in the payments themselves.
  final text = lines.where((l) => l.money.isEmpty && !l.text.contains(RegExp(r'UPI|IMPS|NEFT'))).map((l) => l.text.toLowerCase()).join('\n');
  int? at;
  String? found;
  for (final e in _banks.entries) {
    final i = text.indexOf(RegExp(e.value));
    if (i >= 0 && (at == null || i < at)) (at, found) = (i, e.key);
  }
  return found;
}

String? _last4(List<_Line> lines) {
  final labelled = RegExp(r'(?:account|a/c|acct|card)\s*(?:no|number|num)?\s*\.?\s*[:\-]?\s*([0-9Xx*][0-9Xx* ]{5,24})', caseSensitive: false);
  final masked = RegExp(r'(?:^|\s)(?:[Xx*]{2,}|\d{4,6}[Xx*]{2,})(\d{4,5})(?:\s|$)');
  for (final r in [labelled, masked]) {
    for (final l in lines) {
      for (final m in r.allMatches(l.text)) {
        final digits = m[1]!.replaceAll(RegExp(r'\D'), '');
        if (digits.length >= 4) return digits.substring(digits.length - 4);
      }
    }
  }
  return null;
}
