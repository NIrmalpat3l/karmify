import 'package:intl/intl.dart';

/// All money in the app is stored as integer paise to avoid float errors.
typedef Paise = int;

final _inr = NumberFormat.decimalPattern('en_IN');

/// 90000 -> "₹900", 12050 -> "₹120.50". Always shows the absolute value.
String inr(Paise p) {
  final abs = p.abs();
  final rupees = abs ~/ 100;
  final rest = abs % 100;
  final whole = '₹${_inr.format(rupees)}';
  return rest == 0 ? whole : '$whole.${rest.toString().padLeft(2, '0')}';
}

/// What an amount field may hold while typing: up to 7 digits, then
/// optionally a dot and up to 2 decimals ("", "12", "12.", "12.5", "12.50").
final rupeeTyping = RegExp(r'^\d{0,7}(\.\d{0,2})?$');

/// "1,200.5" -> 120050. Returns null when the text holds no number.
Paise? parseRupees(String text) {
  final cleaned = text.replaceAll(',', '').trim();
  final v = double.tryParse(cleaned);
  if (v == null || v.isNaN || v < 0) return null;
  return (v * 100).round();
}
