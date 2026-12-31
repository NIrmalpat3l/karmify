import 'money.dart';

/// One line of text read from a receipt, with where it sat on the screen.
class ReceiptLine {
  const ReceiptLine(this.text, {this.top = 0, this.left = 0, this.height = 0});
  final String text;
  final double top;
  final double left;
  final double height;
}

enum ReceiptStatus { paid, failed, processing, received, unknown }

/// What a UPI app's receipt says. Anything it doesn't say is null.
class Receipt {
  const Receipt({
    this.status = ReceiptStatus.unknown,
    this.amount,
    this.amountSure = false,
    this.payee,
    this.vpa,
    this.reference,
    this.at,
    this.timed = true,
    this.last4,
  });
  final ReceiptStatus status;
  final Paise? amount;

  /// False when the ₹ sign wasn't recognised. Text recognition can read ₹ as a
  /// digit ("₹50" as "750"), so the user is asked to check the amount.
  final bool amountSure;
  final String? payee;
  final String? vpa;
  final String? reference; // 12-digit UPI reference (UTR)
  final DateTime? at;

  /// False when the receipt showed only a date, so the time in [at] is a guess.
  final bool timed;
  final String? last4; // account it was paid from

  bool get isEmpty => amount == null && reference == null;

  /// Whether this could be a payment of [expected]. An unsure amount also
  /// matches when only the misread ₹ in front differs.
  bool matchesAmount(Paise expected) {
    final a = amount;
    if (a == null) return false;
    if (a == expected) return true;
    return !amountSure && _dropFirstDigit(a) == expected;
  }
}

/// 750.00 -> 50.00; null when nothing sensible is left.
Paise? _dropFirstDigit(Paise p) {
  final s = '$p';
  if (s.length < 4) return null;
  final rest = s.substring(1);
  return rest.startsWith('0') ? null : int.parse(rest);
}

final _money = RegExp(r'(?:₹|\bRs\.?|\bINR)\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)(?![0-9])', caseSensitive: false);
final _bare = RegExp(r'^[^\w\s]?\s*[A-Za-z]?\s*([0-9][0-9,]{0,9}(?:\.[0-9]{1,2})?)$');
final _notTheAmount = RegExp(r'cashback|reward|\bwin\b|\bwon\b|balance|offer|coupon|\bsave\b|\boff\b|refund|limit', caseSensitive: false);

final _failed = RegExp(r'\b(failed|failure|declined|unsuccessful|not completed)\b', caseSensitive: false);
final _processing = RegExp(r'\b(pending|processing|in progress)\b', caseSensitive: false);
final _success = RegExp(r'\b(successful|successfully|success|completed)\b', caseSensitive: false);
final _incoming = RegExp(r'^(received from|you received|money received|received|credited to)\b', caseSensitive: false);
final _outgoing = RegExp(r'^(paid to|sent to|payment to|transferred to|you sent|you paid|paid|debited from)\b', caseSensitive: false);

final _payeeLabel = RegExp(r'^(?:paid to|sent to|payment to|transferred to|to)\b\s*[:\-]?\s*(.*)$', caseSensitive: false);
final _payerLabel = RegExp(r'^(?:from|debited from|paid from|paid by|paid using|payment method|sent by)\b', caseSensitive: false);

// Not followed by ".x", so support@paytm.com is not taken for a UPI ID.
final _vpa = RegExp(r'[\w.\-]{2,}@[a-zA-Z]\w*(?!\w|\.\w)');

final _refLabel = RegExp(r'\b(upi|utr|rrn|ref|reference|transaction id|txn)\b', caseSensitive: false);
final _twelve = RegExp(r'(?<!\d)\d{12}(?!\d)');

final _masked = RegExp(r'(?:[xX*•·.]{2,}|\ba/c(?:\s*no\.?)?)[\s\-]*(\d{4})(?!\d)', caseSensitive: false);
final _bankLast4 = RegExp(
  r'\b(?:sbi|hdfc|icici|axis|kotak|pnb|bob|canara|union|idfc|indusind|yes|idbi|federal|indian|bank)\b[^\d]*(\d{4})\)?$',
  caseSensitive: false,
);

/// Reads a UPI app's receipt, from a shared screenshot or shared text.
///
/// Every app lays its receipt out differently, so this looks for the things
/// they share: the biggest rupee amount, the status nearest to it, a "to"
/// label or the name above the UPI ID, and a 12-digit reference.
Receipt parseReceipt(List<ReceiptLine> input, {required DateTime now}) {
  final lines = [
    for (final l in input)
      if (l.text.trim().isNotEmpty) ReceiptLine(l.text.trim(), top: l.top, left: l.left, height: l.height),
  ]..sort((a, b) => a.top != b.top ? a.top.compareTo(b.top) : a.left.compareTo(b.left));

  final money = _readAmount(lines);
  final party = _readParty(lines);
  final date = _readDate(lines, now);
  return Receipt(
    status: _readStatus(lines, money?.line.top ?? 0),
    amount: money?.amount,
    amountSure: money?.sure ?? false,
    payee: party.name,
    vpa: party.vpa,
    reference: _readReference(lines),
    at: date?.at,
    timed: date?.timed ?? true,
    last4: _readLast4(lines),
  );
}

Paise? _paise(String digits) {
  final v = double.tryParse(digits.replaceAll(',', ''));
  if (v == null || v <= 0 || v >= 10000000) return null;
  return (v * 100).round();
}

({Paise amount, bool sure, ReceiptLine line})? _readAmount(List<ReceiptLine> lines) {
  ({Paise amount, bool sure, ReceiptLine line})? marked, bare;
  for (final l in lines) {
    if (_notTheAmount.hasMatch(l.text)) continue;
    final m = _money.firstMatch(l.text);
    if (m != null) {
      final p = _paise(m[1]!);
      if (p != null && (marked == null || l.height > marked.line.height)) marked = (amount: p, sure: true, line: l);
      continue;
    }
    final b = l.height > 0 ? _bare.firstMatch(l.text) : null;
    if (b != null) {
      final p = _paise(b[1]!);
      if (p != null && (bare == null || l.height > bare.line.height)) bare = (amount: p, sure: false, line: l);
    }
  }
  if (marked == null || bare == null) return marked ?? bare;
  // The headline amount is the biggest text. A much bigger number without a
  // ₹ beats a small one with it (an older payment lower on the same screen).
  if (bare.line.height < marked.line.height * 1.4) return marked;
  if (_dropFirstDigit(bare.amount) == marked.amount) return (amount: marked.amount, sure: false, line: bare.line);
  return bare;
}

ReceiptStatus _readStatus(List<ReceiptLine> lines, double amountTop) {
  // Whole sentences ("if the payment failed...") don't count, only labels.
  final labels = lines.where((l) => l.text.split(RegExp(r'\s+')).length <= 6);
  T? nearest<T>(T? Function(String) read) {
    T? best;
    var dist = double.infinity;
    for (final l in labels) {
      final v = read(l.text);
      final d = (l.top - amountTop).abs();
      if (v != null && d < dist) (best, dist) = (v, d);
    }
    return best;
  }

  final outcome = nearest((t) => _failed.hasMatch(t)
      ? ReceiptStatus.failed
      : _processing.hasMatch(t)
          ? ReceiptStatus.processing
          : _success.hasMatch(t)
              ? ReceiptStatus.paid
              : null);
  if (outcome == ReceiptStatus.failed || outcome == ReceiptStatus.processing) return outcome!;
  final incoming = nearest((t) => _incoming.hasMatch(t) ? true : (_outgoing.hasMatch(t) ? false : null));
  if (incoming == true) return ReceiptStatus.received;
  return outcome ?? (incoming == false ? ReceiptStatus.paid : ReceiptStatus.unknown);
}

bool _looksLikeName(String s) =>
    RegExp(r'[A-Za-z]{2}').hasMatch(s) &&
    !s.contains('@') &&
    !_money.hasMatch(s) &&
    !RegExp(r'\d{4}').hasMatch(s) &&
    s.split(RegExp(r'\s+')).length <= 6 &&
    !_failed.hasMatch(s) &&
    !_processing.hasMatch(s) &&
    !_success.hasMatch(s) &&
    !_payerLabel.hasMatch(s);

({String? name, String? vpa}) _readParty(List<ReceiptLine> lines) {
  String? labelled, aboveId, vpa;
  var payer = false; // inside the "from" part, which is about you
  for (final (i, l) in lines.indexed) {
    final to = _payeeLabel.firstMatch(l.text);
    if (to != null) {
      payer = false;
      if (labelled == null) {
        final rest = to[1]!.trim();
        final next = i + 1 < lines.length ? lines[i + 1].text : '';
        if (rest.isNotEmpty) {
          if (_looksLikeName(rest)) labelled = rest;
        } else if (_looksLikeName(next)) {
          labelled = next;
        }
      }
    } else if (_payerLabel.hasMatch(l.text)) {
      payer = true;
    }
    if (payer || !l.text.contains('@')) continue;
    vpa ??= _vpa.firstMatch(l.text)?[0];
    // Long IDs are cut short ("name-4@..."), but the name still sits above.
    if (aboveId == null && i > 0 && _looksLikeName(lines[i - 1].text)) aboveId = lines[i - 1].text;
  }
  return (name: labelled ?? aboveId, vpa: vpa);
}

String? _readReference(List<ReceiptLine> lines) {
  String? any;
  for (final (i, l) in lines.indexed) {
    if (l.text.contains('+')) continue; // a phone number
    final joined = RegExp(r'^[\d\s]+$').hasMatch(l.text) ? l.text.replaceAll(RegExp(r'\s'), '') : l.text;
    final m = _twelve.firstMatch(joined)?[0];
    if (m == null) continue;
    if (_refLabel.hasMatch(l.text) || (i > 0 && _refLabel.hasMatch(lines[i - 1].text))) return m;
    any ??= m;
  }
  return any;
}

String? _readLast4(List<ReceiptLine> lines) {
  String? any;
  var payer = false;
  for (final l in lines) {
    if (_payeeLabel.hasMatch(l.text)) payer = false;
    if (_payerLabel.hasMatch(l.text)) payer = true;
    final m = (_masked.firstMatch(l.text) ?? _bankLast4.firstMatch(l.text))?[1];
    if (m == null) continue;
    if (payer) return m;
    any ??= m;
  }
  return any;
}

const _months = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];
final _m = _months.join('|');
final _dayMonth = RegExp("\\b(\\d{1,2})(?:st|nd|rd|th)?[\\s\\-]+($_m)[a-z]*\\.?,?(?:[\\s\\-]*'?(\\d{4}|\\d{2})(?![\\d:]))?", caseSensitive: false);
final _monthDay = RegExp('\\b($_m)[a-z]*\\.?\\s+(\\d{1,2})(?:st|nd|rd|th)?(?![\\d:])(?:,?\\s*(\\d{4}))?', caseSensitive: false);
final _numeric = RegExp(r'\b(\d{1,2})[/\-](\d{1,2})[/\-](\d{4})\b');
final _time = RegExp(r'\b(\d{1,2}):(\d{2})(?::\d{2})?\s*([ap])?\.?m?\b', caseSensitive: false);

({DateTime at, bool timed})? _readDate(List<ReceiptLine> lines, DateTime now) {
  for (final (i, l) in lines.indexed) {
    int? d, mo, y;
    if (_numeric.firstMatch(l.text) case final m?) {
      (d, mo, y) = (int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
    } else if (_dayMonth.firstMatch(l.text) case final m?) {
      (d, mo, y) = (int.parse(m[1]!), _months.indexOf(m[2]!.toLowerCase()) + 1, int.tryParse(m[3] ?? ''));
    } else if (_monthDay.firstMatch(l.text) case final m?) {
      (d, mo, y) = (int.parse(m[2]!), _months.indexOf(m[1]!.toLowerCase()) + 1, int.tryParse(m[3] ?? ''));
    }
    if (d == null || mo == null || mo < 1 || mo > 12 || d < 1 || d > 31) continue;
    if (y != null && y < 100) y += 2000;

    var h = 12, min = 0, timed = false;
    final next = i + 1 < lines.length ? lines[i + 1].text : '';
    final t = _time.firstMatch(l.text) ?? (next.length <= 9 ? _time.firstMatch(next) : null);
    if (t != null) {
      h = int.parse(t[1]!);
      min = int.parse(t[2]!);
      final ap = t[3]?.toLowerCase();
      if (ap == 'p' && h < 12) h += 12;
      if (ap == 'a' && h == 12) h = 0;
      timed = h <= 23 && min <= 59;
      if (!timed) (h, min) = (12, 0);
    }
    var at = DateTime(y ?? now.year, mo, d, h, min);
    // No year on the receipt: a date ahead of today was last year.
    if (y == null && at.isAfter(now.add(const Duration(days: 1)))) at = DateTime(now.year - 1, mo, d, h, min);
    return (at: at.isAfter(now) ? now : at, timed: timed);
  }
  return null;
}
