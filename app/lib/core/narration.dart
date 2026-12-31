/// What kind of movement a line on a statement is.
enum Channel { upi, card, transfer, cash, charge, interest, cardBill, other }

/// A bank's text for one payment, taken apart.
class Narration {
  const Narration(this.channel, {this.payee, this.vpa, this.cut = false, this.reference, this.note, this.account, this.accountText, this.own = false});
  final Channel channel;
  final String? payee;
  final String? vpa;
  final bool cut; // the name and UPI ID may be shortened, as SBI does
  final String? reference; // the 12-digit UPI or IMPS number
  final String? note; // what you typed, if it's more than the app's default
  final String? account; // the last digits of your account, in a UPI app's list
  final String? accountText; // and all it says about it: "HDFC Bank 4321"
  final bool own; // to another account of yours
}

final _rrn = RegExp(r'^\d{12}$');
final _ifsc = RegExp(r'^[A-Z]{4}0[A-Z0-9]{6}$');

/// Notes that UPI apps fill in themselves.
final _default = RegExp(
    r'^(?:na|nil|none|null|upi|upi ?intent|upi ?pay(?:ment)?|pay(?:ment|ing)?|paid|pay ?to.*|paid ?via.*|payment ?(?:from|for|to|via|fr|f|on).*|sent ?(?:using|from|via|u|us).*|collect.*|request.*|mandate.*|transfer|txn|no remarks?|oid.*|order.*|test|verified.*|bharatpe.*|[\d\W_]*)$',
    caseSensitive: false);

String? cleanNote(String? raw) {
  final t = raw?.replaceAll(RegExp(r'\s+'), ' ').replaceAll(RegExp(r'^[\s\-/]+|[\s\-/]+$'), '').trim() ?? '';
  if (t.isEmpty || _default.hasMatch(t)) return null;
  // SBI cuts notes after a few letters: "Paym" was "Payment from PhonePe".
  final low = t.toLowerCase();
  return low.length >= 3 && _defaults.any((d) => d.startsWith(low)) ? null : t;
}

const _defaults = ['payment from', 'paying', 'paid via', 'sent using', 'upi intent', 'upi payment', 'no remarks', 'collect request', 'pay to'];

/// "SHARMA DHABA" -> "Sharma Dhaba". Short words that are likely initials or
/// abbreviations stay as they are.
String tidyName(String s) {
  final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (t != t.toUpperCase()) return t;
  String word(String w) => RegExp(r'\d').hasMatch(w) || !RegExp('[AEIOUY]').hasMatch(w) || _short.contains(w) ? w : w[0] + w.substring(1).toLowerCase();
  return t.split(' ').map((w) => w.split('-').map((p) => p.isEmpty ? p : word(p)).join('-')).join(' ');
}

const _short = {'SBI', 'ICICI', 'IRCTC', 'LIC', 'IDFC', 'OYO', 'IIT', 'ATM', 'UPI'};

Narration readNarration(String text, {String? reference, bool card = false}) {
  if (appStart.hasMatch(text)) return _fromApp(text);
  // HDFC repeats the value date and reference inside the text.
  final value = RegExp(r'\s*Value\s*D(?:t|ate)\s*:?\s*\d{2}/\d{2}/\d{2,4}(?:\s*Ref\s*(\S+))?', caseSensitive: false);
  reference ??= value.firstMatch(text)?[1];
  var t = text
      .replaceAll(value, '')
      // SBI ends with the branch it was booked at.
      .replaceAll(RegExp(r'\s*\d{10,}\s+AT\s+\d{4,5}\b.*$'), '')
      .trim();
  final up = t.toUpperCase();
  final ref = _reference(reference);

  if (RegExp(r'\bUPI\s*[-/]').hasMatch(up)) {
    t = t.substring(up.indexOf(RegExp(r'\bUPI\s*[-/]')));
    final n = t.replaceFirst(RegExp(r'^UPI\s*', caseSensitive: false), '').startsWith('/') ? _slashes(t) : _dashes(t, card);
    return Narration(_isCardBill(n.payee, n.vpa) ? Channel.cardBill : Channel.upi, payee: n.payee, vpa: n.vpa, cut: RegExp(r'^UPI\s*/\s*(DR|CR)', caseSensitive: false).hasMatch(t),
        reference: n.reference ?? ref, note: n.note);
  }
  if (!card && RegExp(r'\bATM\b|^ATW|^NWD|^EAW|CASH ?W(ITH)?D|\bCASH WITHDRAWAL').hasMatch(up) && !up.contains('POS ATM')) {
    return Narration(Channel.cash, payee: 'Cash from ATM', reference: ref);
  }
  if (RegExp(r'INTEREST ?PAID|\bINT\.? ?(PD|PAID|CR)|CREDIT INTEREST|^INTEREST').hasMatch(up)) {
    return Narration(Channel.interest, payee: 'Interest', reference: ref);
  }
  if (RegExp(r'\bCHARGES?\b|\bCHRG?S?\b|\bFEES?\b|\bGST\b|\bAMB\b|ANNUAL MEMBERSHIP').hasMatch(up) && !up.startsWith('POS')) {
    final what = t.replaceFirst(RegExp(r'[\s\-]+[^\s\-]*\d.*$'), ''); // without the codes after it
    return Narration(Channel.charge, payee: tidyName(_cut(what.length < 4 ? t : what)), reference: ref);
  }
  if (RegExp(r'CREDIT ?CARD|\bCC ?(PAYMENT|BILL|PMT)|BILLDK.*CARD|CARD ?PAYMENT|PAYMENT RECEIVED|BPPY').hasMatch(up)) {
    return Narration(Channel.cardBill, payee: 'Credit card bill', reference: ref);
  }
  if (RegExp(r'^IMPS|/IMPS|\bIMPS[-/]').hasMatch(up)) {
    final parts = t.split(RegExp(r'[-/]')).map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    final number = parts.where((s) => _rrn.hasMatch(s)).firstOrNull;
    final name = parts.where((s) => RegExp(r'^[A-Za-z][A-Za-z .]{2,}$').hasMatch(s) && !RegExp(r'^(IMPS|P2A|DR|CR|[A-Z]{4}|MOB|INET)$').hasMatch(s.toUpperCase())).firstOrNull;
    return Narration(Channel.transfer, payee: tidyName(name ?? 'IMPS transfer'), reference: number ?? ref, note: parts.length > 4 ? cleanNote(parts.last) : null);
  }
  if (RegExp(r'^(?:TO TRANSFER|BY TRANSFER)?[- ]*(NEFT|RTGS|INB)\b|^ACH|^NACH|FUNDS ?TRANSFER').hasMatch(up)) {
    final parts = t.split(RegExp(r'[-/*]')).map((s) => s.trim()).where((s) => RegExp(r'^[A-Za-z][A-Za-z .&]{3,}$').hasMatch(s) && !RegExp(r'^(NEFT|RTGS|ACH|NACH|TO TRANSFER|BY TRANSFER)', caseSensitive: false).hasMatch(s));
    return Narration(Channel.transfer, payee: tidyName(parts.firstOrNull ?? 'Bank transfer'), reference: ref);
  }
  // A card at a shop: drop the terminal and card numbers in front.
  final shop = t
      .replaceFirst(RegExp(r'^(?:POS ATM PURCH|TO DEBIT THROUGH CHEQUE|OTHPG|OTHPOS|POS|PCD|ECOM|ME DC SI|DEBIT CARD)\b[\s\-/]*', caseSensitive: false), '')
      .replaceFirst(RegExp(r'^[\dXx*]{6,}[\s\-/]*'), '')
      .replaceFirst(RegExp(r'^\d{1,2}:\d{2}(:\d{2})?\s*'), '');
  return Narration(card || shop != t ? Channel.card : Channel.other, payee: tidyName(_cut(shop.isEmpty ? t : shop)), reference: ref);
}

/// How UPI apps start the text of a payment.
final appStart = RegExp(r'^(paid to|received from|money (?:sent to|received from)|sent to|self transfer to|transfer(?:red)? to|added to|cashback from|refund from)\b', caseSensitive: false);

/// Google Pay, PhonePe and Paytm label what they print: "Paid to Sharma Dhaba
/// UPI Transaction ID: 633512340001 Paid by HDFC Bank 4321".
Narration _fromApp(String t) {
  final head = appStart.firstMatch(t)!;
  final rest = t.substring(head.end);
  final label = RegExp(
      r'\||\b(?:UPI (?:transaction|txn|ref(?:erence)?)\.?(?: ?(?:id|no|number)\.?)?|(?:transaction|txn|order|ref(?:erence)?) ?(?:id|no|number)\.?|UTR(?: ?no\.?)?|UPI ID)\s*:?(?=\s|$)|\b(?:tag|note|message|remarks?)s? ?:|\b(?:paid by|paid to|debited from|credited to|received in|sent from)\b',
      caseSensitive: false);
  final marks = label.allMatches(rest).toList();
  String? of(RegExp name) {
    for (final (i, m) in marks.indexed) {
      if (!name.hasMatch(m[0]!)) continue;
      final v = rest.substring(m.end, i + 1 < marks.length ? marks[i + 1].start : rest.length).trim();
      if (v.isNotEmpty) return v;
    }
    return null;
  }

  final name = rest.substring(0, marks.isEmpty ? rest.length : marks.first.start).trim();
  final number = RegExp(r'(?<!\d)\d{12}(?!\d)');
  final byLabel = of(RegExp(r'^(?:UTR|UPI (?:t|r))', caseSensitive: false));
  final vpa = RegExp(r'[\w.\-]{2,}@[A-Za-z][\w.]+').firstMatch(of(RegExp(r'^UPI ID', caseSensitive: false)) ?? '')?[0];
  final from = of(RegExp(r'^(?:paid|debited|credited|received|sent)', caseSensitive: false)) ?? [for (final p in rest.split('|').skip(1)) if (RegExp(r'\d{2,4}\s*$').hasMatch(p) && !p.contains(':')) p].lastOrNull;
  return Narration(
    Channel.upi,
    payee: name.isEmpty ? null : tidyName(_cut(name)),
    vpa: vpa?.toLowerCase(),
    reference: number.firstMatch(byLabel ?? '')?[0] ?? number.firstMatch(rest)?[0],
    note: cleanNote(of(RegExp(r'^(?:note|message|remark)', caseSensitive: false))),
    account: RegExp(r'(\d{2,4})\s*$').firstMatch(from ?? '')?[1],
    accountText: from?.trim(),
    own: head[1]!.toLowerCase().startsWith('self'),
  );
}

String _cut(String s) => s.length > 60 ? s.substring(0, 60).trim() : s;

String? _reference(String? r) {
  if (r == null) return null;
  final t = r.replaceFirst(RegExp(r'^0+'), '');
  return t.isEmpty ? null : t;
}

bool _isCardBill(String? payee, String? vpa) {
  final p = '${payee ?? ''} ${vpa ?? ''}'.toLowerCase();
  return RegExp(r'\bcred\b|cred\.club|credit ?card|\bcc ?bill|card ?bill|billdesk.*card').hasMatch(p);
}

typedef _Upi = ({String? payee, String? vpa, String? reference, String? note});

/// HDFC: UPI-NAME-VPA-IFSC-REFERENCE-NOTE. Names and UPI IDs can hold dashes
/// themselves, and a wrapped line can leave a space anywhere.
_Upi _dashes(String t, bool card) {
  final parts = t.split('-').skip(1).toList();
  String tight(String s) => s.replaceAll(' ', '');
  final number = parts.indexWhere((p) => _rrn.hasMatch(tight(p)));
  final end = number < 0 ? parts.length : number;
  final code = parts.indexWhere((p) => _ifsc.hasMatch(tight(p).toUpperCase()));
  final at = parts.indexWhere((p) => p.contains('@'));
  final nameEnd = [if (at > 0) at, if (at < 0 && code > 0) code, end].reduce((a, b) => a < b ? a : b);
  var name = parts.sublist(0, nameEnd < 1 ? (parts.isEmpty ? 0 : 1) : nameEnd);
  var vpa = at < 0 ? null : tight(parts[at]);
  if (card && at < 0 && number < 0 && name.length > 1) name = [name.first]; // the rest is the city
  // "dmart-22@hdfcbank": too short to be a UPI ID, so the part before belongs to it.
  if (vpa != null && name.length > 1 && RegExp(r'^\d{1,4}@').hasMatch(vpa)) {
    vpa = '${tight(name.last)}-$vpa';
    name = name.sublist(0, name.length - 1);
  }
  // "paytm-81234@ptys" likewise.
  while (vpa != null && name.length > 1 && RegExp(r'^[a-z0-9.]+$', caseSensitive: false).hasMatch(tight(name.last)) && RegExp(r'\d|^(paytm|bharatpe|gpay|q)$', caseSensitive: false).hasMatch(tight(name.last))) {
    vpa = '${tight(name.last)}-$vpa';
    name = name.sublist(0, name.length - 1);
  }
  final who = name.join('-').trim();
  return (
    payee: who.isEmpty || RegExp(r'^X{4,}').hasMatch(who) ? null : tidyName(who),
    vpa: vpa?.toLowerCase(),
    reference: number < 0 ? null : tight(parts[number]),
    note: number < 0 ? null : cleanNote(parts.sublist(number + 1).join('-')),
  );
}

/// SBI: UPI/DR/REFERENCE/NAME/BANK/VPA/NOTE. Others use the same parts in
/// another order, so each part is recognised by what it looks like.
_Upi _slashes(String t) {
  final parts = t.split('/').skip(1).map((s) => s.trim()).toList();
  String? vpa, number, mark;
  final rest = <(int, String)>[];
  var numberAt = -1, vpaAt = -1;
  for (final (i, p) in parts.indexed) {
    final s = p.replaceAll(' ', '');
    if (s.isEmpty) continue;
    if (mark == null && RegExp(r'^(DR|CR|P2M|P2A|P2P)$', caseSensitive: false).hasMatch(s)) {
      mark = s;
    } else if (number == null && _rrn.hasMatch(s)) {
      (number, numberAt) = (s, i);
    } else if (vpa == null && s.contains('@')) {
      (vpa, vpaAt) = (s.toLowerCase(), i);
    } else {
      rest.add((i, p));
    }
  }
  String? name, note;
  if (mark != null && RegExp('^(DR|CR)', caseSensitive: false).hasMatch(mark)) {
    name = rest.firstOrNull?.$2;
    // After the name: the bank, then the UPI ID (cut short, often without @), then the note.
    if (rest.length > 2) {
      note = vpaAt < 0 ? (rest.length > 3 ? rest.last.$2 : null) : rest.where((r) => r.$1 > vpaAt).lastOrNull?.$2;
    }
  } else if (mark != null) {
    name = rest.firstOrNull?.$2;
    note = rest.skip(1).where((r) => !_bankName.hasMatch(r.$2)).lastOrNull?.$2;
  } else if (numberAt == 0) {
    // ICICI: UPI/REFERENCE/NOTE/VPA/BANK
    note = rest.firstOrNull?.$2;
    name = vpa?.split('@').first;
  } else {
    name = rest.firstOrNull?.$2;
    note = rest.skip(1).where((r) => !_bankName.hasMatch(r.$2)).firstOrNull?.$2;
  }
  return (payee: name == null || name.isEmpty ? null : tidyName(name), vpa: vpa, reference: number, note: cleanNote(note));
}

final _bankName = RegExp(r'bank|^(sbin|hdfc|icic|utib|yesb|kkbk|punb|barb|airp|idfb|indb|ubin|cnrb|fdrl)$', caseSensitive: false);
