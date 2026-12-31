import 'dart:math';

import 'money.dart';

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
  const StatementRow({required this.date, required this.amount, required this.debit, required this.narration, this.reference, this.balance, this.time, this.checked});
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

  DateTime get at => time == null ? date : date.add(time!);
}

class Statement {
  const Statement({this.bank, this.last4, this.card = false, this.rows = const [], this.closingSeen = false, this.unread = 0});
  final String? bank;
  final String? last4;
  final bool card;
  final List<StatementRow> rows; // oldest first

  /// The last balance is also the closing balance the bank prints.
  final bool closingSeen;

  /// Lines that start like a payment but whose amount couldn't be read.
  final int unread;

  int get wrong => rows.where((r) => r.checked == false).length;

  /// Every line follows from the one before it, so nothing is missing between
  /// the first and the last, and no amount was misread.
  bool get addsUp => !card && unread == 0 && rows.length > 1 && rows.skip(1).every((r) => r.checked == true) && rows.first.checked != false;
}

/// Reads the payments out of a statement's words. It goes by what the lines
/// look like (a date on the left, amounts on the right) rather than by one
/// bank's template, and uses the running balance to tell money in from out.
Statement readStatement(List<Word> words) {
  final lines = _lines(words);
  final heads = <int, _Head>{}; // by page
  for (var i = 0; i < lines.length; i++) {
    if (!heads.containsKey(lines[i].page)) {
      if (_Head.at(lines, i) case final h?) heads[lines[i].page] = h;
    }
  }

  // Lines that start with a date. The payments' dates share a column; other
  // dates, such as the statement's own, don't.
  final starts = <int, _Start>{};
  for (var i = 0; i < lines.length; i++) {
    if (_Start.of(lines, i) case final s?) starts[i] = s;
  }
  final withMoney = [for (final s in starts.values) if (s.money.isNotEmpty) s.dateLeft];
  if (withMoney.isEmpty) return Statement(bank: _bank(lines), last4: _last4(lines));
  final column = _mostCommon(withMoney);
  starts.removeWhere((i, s) => (s.dateLeft - column).abs() > 8 || (heads[lines[i].page]?.below(lines[i]) == false));
  final rows = [for (final e in starts.entries) (line: e.key, s: e.value)];

  final paid = [for (final r in rows) if (r.s.money.isNotEmpty) r.s];
  if (paid.isEmpty) return Statement(bank: _bank(lines), last4: _last4(lines));
  final head = heads.values.where((h) => h.balance != null).firstOrNull ?? heads.values.firstOrNull;
  final balances = paid.where((s) => s.money.length > 1).length * 2 > paid.length || head?.balance != null;
  final textLeft = _mostCommon([for (final s in paid) if (s.words.isNotEmpty) s.words.first.left]);
  final moneyLeft = paid.map((s) => s.money.first.word.left).reduce(min);
  final textRight = [
    moneyLeft,
    for (final s in paid) ?s.refWord?.left,
    ?_nextColumn([for (final s in paid) s.words], textLeft),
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
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    if (more.containsKey(i)) {
      current = i;
      last = l;
      continue;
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
  for (final r in rows) {
    final pieces = [for (final i in more[r.line]!..sort()) _textOf(lines[i], starts[i], textLeft, textRight)];
    final text = _join([for (final p in pieces) if (p.isNotEmpty) p], columnRight);
    final money = r.s.money;
    if (_opening.hasMatch(text) && money.length <= 1 + (balances ? 1 : 0)) {
      opening.addAll(money.map((m) => m.signed));
      continue;
    }
    if (_closing.hasMatch(text)) {
      closing.addAll(money.map((m) => m.signed));
      continue;
    }
    final amounts = (balances && money.length > 1 ? money.sublist(0, money.length - 1) : money).where((m) => m.value > 0).toList();
    if (amounts.length != 1 || (balances && money.length < 2)) {
      if (text.isNotEmpty) unread++;
      continue;
    }
    read.add(_Row(r.s, text, amounts.single, balances ? money.last.signed : null));
  }

  final out = <StatementRow>[];
  if (balances) {
    // Some banks print the newest first.
    int fits(bool up) {
      var n = 0;
      for (var i = 1; i < read.length; i++) {
        final (a, b) = up ? (read[i - 1], read[i]) : (read[i], read[i - 1]);
        if ((b.balance! - a.balance!).abs() == b.amount.value) n++;
      }
      return n;
    }

    final up = fits(true), down = fits(false);
    final list = up > down || (up == down && !(read.isNotEmpty && read.first.s.date.isAfter(read.last.s.date))) ? read : read.reversed.toList();
    for (var i = 0; i < list.length; i++) {
      final r = list[i];
      bool? debit, checked;
      if (i > 0) {
        final change = r.balance! - list[i - 1].balance!;
        checked = change.abs() == r.amount.value;
        if (checked) debit = change < 0;
      } else if (opening.contains(r.balance! + r.amount.value) != opening.contains(r.balance! - r.amount.value)) {
        checked = true;
        debit = opening.contains(r.balance! + r.amount.value);
      }
      out.add(r.row(debit ?? r.looksDebit(head) ?? true, checked));
    }
  } else {
    for (final r in read) {
      out.add(r.row(r.looksDebit(head) ?? true, null));
    }
    if (out.isNotEmpty && out.first.date.isAfter(out.last.date)) out.setAll(0, out.reversed.toList());
  }
  final all = lines.map((l) => l.text).join('\n').toLowerCase();
  return Statement(
    bank: _bank(lines.sublist(0, first)) ?? _bank(lines),
    last4: _last4(lines.sublist(0, first)) ?? _last4(lines),
    card: !balances || (head?.balance == null && all.contains('credit card statement')),
    rows: out,
    closingSeen: out.isNotEmpty && out.last.balance != null && closing.contains(out.last.balance),
    unread: unread,
  );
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
      if (line.isNotEmpty && w.middle < bottom - (bottom - top) * .25) {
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
  _Head(this.page, this.bottom, this.debit, this.credit, this.balance, this.rewards);
  final int page;
  final double bottom;
  final double? debit, credit, balance;
  final bool rewards;

  bool below(_Line l) => l.page == page && l.top >= bottom - 1;

  static _Head? at(List<_Line> lines, int i) {
    // The titles can take up to three lines ("Withdrawal / Amt.").
    final l = lines[i];
    final near = [l, for (var j = i + 1; j < min(i + 3, lines.length); j++) if (lines[j].page == l.page && lines[j].top - l.bottom < l.height * 2.5 && lines[j].money.isEmpty && _Start.of(lines, j) == null) lines[j]];
    final words = [for (final n in near) ...n.words];
    double? x(RegExp r) => words.where((w) => r.hasMatch(w.text.toLowerCase())).firstOrNull?.center;
    if (!l.words.any((w) => _titleDate.hasMatch(w.text.toLowerCase()))) return null;
    if (x(_titleText) == null) return null;
    final debit = x(_titleDebit), credit = x(_titleCredit), balance = x(_titleBalance);
    if (balance == null && debit == null && x(RegExp(r'^amount')) == null) return null;
    // Only the lines that hold titles count, not a first row's text.
    var bottom = l.bottom;
    for (final n in near.skip(1)) {
      if (n.words.every((w) => _title.hasMatch(w.text.toLowerCase()))) bottom = n.bottom;
    }
    return _Head(l.page, bottom, debit, credit, balance, x(RegExp('reward')) != null);
  }
}

final _titleDate = RegExp(r'date|^txn$');
final _titleText = RegExp(r'narration|description|particular|detail|remark|transaction|reference');
final _titleDebit = RegExp(r'withdraw|debit|^dr\.?$');
final _titleCredit = RegExp(r'deposit|credit|^cr\.?$');
final _titleBalance = RegExp(r'balance');
final _title = RegExp(r'date|txn|transaction|narration|description|particular|detail|remark|ref|chq|cheque|no\.?$|number|withdraw|debit|deposit|credit|balance|amt|amount|value|^dt|time|reward|^pi$|^\(?(inr|rs\.?|₹|`|dr|cr|dr/cr)\)?$|^[/&|()]$|mode|branch|code|closing|init|^s(r|l)?$', caseSensitive: false);

// ---------- a payment's first line ----------

const _months = {'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6, 'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12};
final _numericDate = RegExp(r'^(\d{1,2})[/\-.](\d{1,2})[/\-.](\d{4}|\d{2})[|,]?$');
final _namedDate = RegExp(r'^(\d{1,2})[/\-]([A-Za-z]{3,9})[/\-](\d{4}|\d{2})[|,]?$');
final _bareYear = RegExp(r'^20\d{2}[|,]?$');
final _clock = RegExp(r'^\|?(\d{1,2}):(\d{2})(?::(\d{2}))?$');

DateTime? _date(String d, String m, String y) {
  final day = int.parse(d), month = int.tryParse(m) ?? _months[m.toLowerCase().substring(0, 3)] ?? 0;
  final year = y.length == 2 ? 2000 + int.parse(y) : int.parse(y);
  if (month < 1 || month > 12 || day < 1 || day > 31 || year < 2000 || year > 2100) return null;
  final t = DateTime(year, month, day);
  return t.day == day ? t : null;
}

/// The date at [i] in [w], and how many words it takes.
({DateTime date, int used})? _dateAt(List<Word> w, int i, [_Line? below]) {
  for (final r in [_numericDate, _namedDate]) {
    if (r.firstMatch(w[i].text) case final m?) {
      final d = _date(m[1]!, m[2]!, m[3]!);
      return d == null ? null : (date: d, used: 1);
    }
  }
  if (i < 0 || i + 1 >= w.length || !RegExp(r'^\d{1,2}$').hasMatch(w[i].text) || !RegExp(r'^[A-Za-z]{3,9},?$').hasMatch(w[i + 1].text)) return null;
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
  if (year == null) return null;
  final d = _date(w[i].text, month, year.text.substring(0, 4));
  return d == null ? null : (date: d, used: 2);
}

final _refWord = RegExp(r'^(?:[A-Z]{0,6}\d{8,}|-)$');

class _Start {
  _Start(this.date, this.dateLeft, this.time, this.words, this.refWord, this.money);
  final DateTime date;
  final double dateLeft;
  final Duration? time;
  final List<Word> words; // what it says, between the dates and the amounts
  final Word? refWord;
  final List<_Money> money;

  static _Start? of(List<_Line> lines, int i) {
    final w = lines[i].words;
    final below = i + 1 < lines.length && lines[i + 1].page == lines[i].page ? lines[i + 1] : null;
    var at = 0;
    var d = _dateAt(w, 0, below);
    if (d == null && w.length > 1 && RegExp(r'^\d{1,4}$').hasMatch(w[0].text)) d = _dateAt(w, at = 1, below); // a line number first
    if (d == null) return null;
    final left = w[at].left;
    var from = at + d.used;
    if (from < w.length && w[from].text == '|') from++;
    Duration? time;
    if (from < w.length) {
      if (_clock.firstMatch(w[from].text) case final m? when int.parse(m[1]!) < 24 && int.parse(m[2]!) < 60) {
        time = Duration(hours: int.parse(m[1]!), minutes: int.parse(m[2]!), seconds: int.tryParse(m[3] ?? '') ?? 0);
        from++;
      } else if (_dateAt(w, from, below) case final v?) {
        from += v.used; // the value date
      }
    }
    final money = _Money.all(w, from);
    var to = money.isEmpty ? w.length : money.first.start;
    // Before the amounts: the value date, and before that a reference column.
    if (to - 1 >= from && _dateAt(w, to - 1) != null) {
      to--;
    } else if (to - 3 >= from && _dateAt(w, to - 3)?.used == 3) {
      to -= 3;
    }
    Word? ref;
    if (to - 1 > from && _refWord.hasMatch(w[to - 1].text) && w[to - 1].left - w[to - 2].right > lines[i].height * .8) ref = w[--to];
    return _Start(d.date, left, time, w.sublist(from, max(from, to)), ref, money);
  }
}

// ---------- amounts ----------

class _Money {
  _Money(this.word, this.start, this.value, this.mark);
  final Word word;
  final int start; // index of its first word, counting a sign or ₹ before it
  final Paise value;
  final String? mark; // 'cr', 'dr', '+' or '-'

  /// As a balance: below zero when overdrawn.
  Paise get signed => mark == 'dr' || mark == '-' ? -value : value;

  static final _form = RegExp(r'^([+\-]?)(?:₹|`|Rs\.?|INR)?([+\-]?)((?:\d[\d,]*)?\d\.\d{2})(-?)(?:\(?(cr|dr|c|d)\)?)?$', caseSensitive: false);
  static final _before = RegExp(r'^(?:₹|`|Rs\.?|INR|C|[+\-])$');
  static final _after = RegExp(r'^\(?(cr|dr|c|d)\)?\.?$', caseSensitive: false);

  /// The amounts at the end of a line. Those inside the text don't count.
  static List<_Money> all(List<Word> w, int from) {
    final out = <_Money>[];
    for (var i = from; i < w.length; i++) {
      final m = _form.firstMatch(w[i].text);
      if (m == null) continue;
      final value = parseRupees(m[3]!);
      if (value == null) continue;
      var start = i;
      String? sign = [m[1], m[2], m[4]].where((s) => s != null && s.isNotEmpty).firstOrNull;
      // Card statements print "+ ₹ 500.00", where the ₹ can come out as a C.
      while (start - 1 >= from && _before.hasMatch(w[start - 1].text) && out.every((o) => o.word != w[start - 1])) {
        if (w[start - 1].text == '+' || w[start - 1].text == '-') sign ??= w[start - 1].text;
        start--;
      }
      String? mark = m[5];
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
  _Row(this.s, this.text, this.amount, this.balance);
  final _Start s;
  final String text;
  final _Money amount;
  final Paise? balance;

  /// Money out, going by a Dr or Cr, the column it's in, or the text.
  bool? looksDebit(_Head? head) {
    switch (amount.mark) {
      case 'cr' || '+':
        return false;
      case 'dr' || '-':
        return true;
    }
    final d = head?.debit, c = head?.credit, x = amount.word.center;
    if (d != null && c != null) return (x - d).abs() < (x - c).abs();
    final t = text.toUpperCase();
    if (RegExp(r'/DR/|^WDL|^TO |^ATW|^POS').hasMatch(t)) return true;
    if (RegExp(r'/CR/|^DEP|^BY |REFUND|REVERSAL|PAYMENT RECEIVED|CASHBACK').hasMatch(t)) return false;
    return null;
  }

  StatementRow row(bool debit, bool? checked) => StatementRow(
      date: s.date, time: s.time, amount: amount.value, debit: debit, narration: text, balance: balance, checked: checked,
      reference: s.refWord == null || s.refWord!.text == '-' ? null : s.refWord!.text);
}

// ---------- the text ----------

final _foot = RegExp(
    r'^\*|^page\b|page no|statement ?summary|closing ?balance|opening ?balance|brought forward|computer.generated|system.generated|registered ?office|bank ?limited|gstin|^total|contents of this statement|end of statement|does not require',
    caseSensitive: false);
final _opening = RegExp(r'opening ?bal|brought ?f(orwar|w)?d|^b/f\b', caseSensitive: false);
final _closing = RegExp(r'closing ?bal|carried ?f(orwar|w)?d|^c/f\b', caseSensitive: false);

List<Word> _textOf(_Line l, _Start? s, double left, double right) =>
    s != null ? [for (final w in s.words) if (w.left < right - 1) w] : [for (final w in l.words) if (w.left >= left - 4 && w.left < right - 1) w];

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
          if ((r[i].left - x).abs() < 1.5) (r[i].left - r[i - 1].right) / (r[i].bottom - r[i].top),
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
        if (_Money._form.firstMatch(w.text) case final m?)
          if (parseRupees(m[3]!) case final v?)
            (m[5] ?? (i + 1 < l.words.length ? l.words[i + 1].text : '')).toLowerCase().startsWith('d') || m[1] == '-' ? -v : v,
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
