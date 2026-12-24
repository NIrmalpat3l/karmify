import 'money.dart';

enum Direction { debit, credit }

/// A bank transaction read from one SMS.
class BankSms {
  final Direction direction;
  final Paise amount;
  final String bank; // e.g. "HDFC"
  final String? account; // last digits, e.g. "4421"
  final String? vpa; // counterparty UPI ID
  final String? counterparty; // counterparty name when the SMS has one
  final String? reference; // UPI / IMPS reference number
  const BankSms({
    required this.direction,
    required this.amount,
    required this.bank,
    this.account,
    this.vpa,
    this.counterparty,
    this.reference,
  });

  @override
  String toString() =>
      'BankSms($direction ${inr(amount)} $bank ••$account vpa=$vpa to=$counterparty ref=$reference)';
}

/// Sender IDs look like "VM-HDFCBK", "AD-SBIUPI-S", "JD-ICICIT".
const _banks = <String, String>{
  'HDFC': 'HDFC',
  'SBI': 'SBI',
  'ICICI': 'ICICI',
  'AXIS': 'Axis',
  'KOTAK': 'Kotak',
  'KOTAKB': 'Kotak',
  'PNB': 'PNB',
  'BOB': 'Bank of Baroda',
  'BARODA': 'Bank of Baroda',
  'CANARA': 'Canara',
  'CANBNK': 'Canara',
  'UNION': 'Union Bank',
  'UBOI': 'Union Bank',
  'IDFC': 'IDFC First',
  'INDUS': 'IndusInd',
  'YES': 'Yes Bank',
  'YESBNK': 'Yes Bank',
  'FEDERAL': 'Federal',
  'FEDBNK': 'Federal',
  'PAYTM': 'Paytm Payments Bank',
  'AIRTEL': 'Airtel Payments Bank',
  'JUPITER': 'Federal (Jupiter)',
};

final _amount = RegExp(r'(?:rs\.?|inr|₹)\s*([\d,]+(?:\.\d{1,2})?)', caseSensitive: false);
/// SBI and some others write "debited by 240.0" with no currency marker.
final _amountAfterVerb = RegExp(
    r'(?:debited|credited|sent|paid)\s*(?:by|for|with|of)?\s*([\d,]+(?:\.\d{1,2})?)\b',
    caseSensitive: false);
final _debit = RegExp(
    r'\b(debited|debit|sent|paid|spent|withdrawn|transferred|dr\.?)\b|\btrf to\b',
    caseSensitive: false);
final _credit = RegExp(r'\b(credited|credit|received|deposited|cr\.?)\b', caseSensitive: false);
final _account = RegExp(
    r'\b(?:a/c|acct|account|ac|card)\s*(?:no\.?)?\s*(?:ending\s*(?:with)?\s*)?[x*•.\s]*(\d{3,6})',
    caseSensitive: false);
final _vpa = RegExp(r'\b([a-z0-9.\-_]{2,}@[a-z][a-z0-9]{1,})\b', caseSensitive: false);
final _ref = RegExp(
    r'(?:upi\s*ref(?:erence)?(?:\s*no)?|ref(?:erence)?\s*(?:no|num(?:ber)?)?|rrn|txn\s*id|utr)[\s:.#-]*([0-9]{9,16})',
    caseSensitive: false);
final _toName = RegExp(
    r'\b(?:to|trf to|paid to)\s+(?!a/c|ac\b|your\b)([A-Za-z][A-Za-z .&]{1,40}?)\s*(?:\bon\b|\bref|\bvia\b|\bupi\b|\.|,|\(|$)',
    caseSensitive: false);
final _fromName = RegExp(
    r'\bfrom\s+(?!a/c|ac\b|your\b|hdfc|sbi|icici|axis|kotak)([A-Za-z][A-Za-z .&]{1,40}?)\s*(?:\bon\b|\bref|\bvia\b|\bupi\b|\.|,|\(|$)',
    caseSensitive: false);

/// Words that mean the SMS is not a completed transaction.
final _ignore = RegExp(
    r'\b(otp|one time password|will be debited|due on|due date|request(?:ed)? (?:money|for)|collect request|is due|minimum amount|emi of|offer|cashback upto|apply now|pre-approved|declined|failed|reversed? to be)\b',
    caseSensitive: false);

String? bankFromSender(String sender) {
  final s = sender.toUpperCase().replaceAll(RegExp(r'[^A-Z]'), '');
  // Strip the 2-letter operator prefix ("VM", "AD", "JD"...) when present.
  final candidates = [s, if (s.length > 2) s.substring(2)];
  for (final c in candidates) {
    for (final e in _banks.entries) {
      if (c.startsWith(e.key)) return e.value;
    }
  }
  return null;
}

/// Returns null when the SMS is not a completed bank debit/credit.
BankSms? parseBankSms(String sender, String body) {
  final bank = bankFromSender(sender);
  if (bank == null) return null;
  if (_ignore.hasMatch(body)) return null;

  final amt = _amount.firstMatch(body) ?? _amountAfterVerb.firstMatch(body);
  if (amt == null) return null;
  final amount = parseRupees(amt.group(1)!);
  if (amount == null || amount == 0) return null;

  final d = _debit.firstMatch(body);
  final c = _credit.firstMatch(body);
  Direction dir;
  if (d != null && c != null) {
    // "debited ... credited to X" style: whichever comes first is about you.
    dir = d.start < c.start ? Direction.debit : Direction.credit;
  } else if (d != null) {
    dir = Direction.debit;
  } else if (c != null) {
    dir = Direction.credit;
  } else {
    return null;
  }

  final vpa = _vpa.firstMatch(body)?.group(1)?.toLowerCase();
  final name = (dir == Direction.debit ? _toName : _fromName).firstMatch(body)?.group(1)?.trim();

  return BankSms(
    direction: dir,
    amount: amount,
    bank: bank,
    account: _account.firstMatch(body)?.group(1),
    vpa: vpa,
    counterparty: (name == null || name.isEmpty || name.contains('@')) ? null : _title(name),
    reference: _ref.firstMatch(body)?.group(1),
  );
}

String _title(String s) => s
    .split(RegExp(r'\s+'))
    .where((w) => w.isNotEmpty)
    .map((w) => w.length <= 2 && w == w.toUpperCase() ? w : w[0].toUpperCase() + w.substring(1).toLowerCase())
    .join(' ');
