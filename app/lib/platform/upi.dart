import 'dart:convert';

import 'package:flutter/services.dart';

import '../core/money.dart';

/// A UPI app installed on the phone (GPay, PhonePe, super.money, PayZapp...).
class UpiApp {
  final String package;
  final String label;
  final Uint8List? icon; // PNG, null when the icon could not be read
  const UpiApp(this.package, this.label, this.icon);
}

/// Whether Karmify may come back by itself after a payment: see which screen
/// is open, and bring itself to the front.
class ReturnAccess {
  final bool screens;
  final bool front;
  const ReturnAccess({required this.screens, required this.front});
  bool get ready => screens && front;
}

enum UpiStatus { success, submitted, failure, cancelled, unknown }

class UpiResult {
  final UpiStatus status;
  final String? reference;
  final String? raw;
  final bool notOpened; // the app is gone, or can't take the link
  const UpiResult(this.status, {this.reference, this.raw, this.notOpened = false});

  /// It said something, even if that isn't a clear yes or no.
  bool get answered => (raw ?? '').trim().isNotEmpty;
}

/// What a scanned UPI QR says.
class UpiQr {
  final String vpa;
  final String name;
  final Paise? amount;
  final bool merchant; // a shop's QR, not a person's
  final String? mcc; // merchant category code, e.g. "5812" for restaurants
  final String raw; // the QR exactly as scanned; merchant QRs are paid with it untouched
  const UpiQr(this.vpa, this.name, this.amount, this.merchant, {this.mcc, this.raw = ''});
}

/// Reads the reply a UPI app sends back, e.g.
/// "txnId=AXI123&responseCode=00&Status=SUCCESS&txnRef=KMF1&ApprovalRefNo=435911802276".
/// [resultCode] is Android's: -1 OK, 0 cancelled. An empty "cancelled" isn't
/// trusted: Google Pay sends one even after a payment that went through.
UpiResult parseUpiResponse(String? raw, int? resultCode) {
  if (raw == null || raw.trim().isEmpty) {
    return UpiResult(UpiStatus.unknown, raw: raw);
  }
  final kv = <String, String>{};
  for (final part in raw.split('&')) {
    final i = part.indexOf('=');
    if (i <= 0) continue;
    kv[part.substring(0, i).trim().toLowerCase()] = _text(part.substring(i + 1).trim());
  }
  final s = (kv['status'] ?? '').toUpperCase();
  // Some apps say SUCCESS next to an error code, for example after a wrong PIN.
  final code = kv['responsecode'] ?? '';
  final ok = code.isEmpty || const {'0', '00', 'null', 'undefined'}.contains(code.toLowerCase());
  final status = switch (s) {
    'SUCCESS' || 'SUCCESSFUL' => ok ? UpiStatus.success : UpiStatus.unknown,
    'SUBMITTED' || 'PENDING' => UpiStatus.submitted,
    'FAILURE' || 'FAILED' => UpiStatus.failure,
    // Without a word for it, Android's own "cancelled" says nothing.
    _ => (s.isEmpty ? raw : s).toUpperCase().contains('CANCEL') ? UpiStatus.cancelled : UpiStatus.unknown,
  };
  String? ref(String k) {
    final v = kv[k];
    return v == null || v.isEmpty || const {'null', 'na', 'undefined'}.contains(v.toLowerCase()) ? null : v;
  }

  return UpiResult(status, reference: ref('approvalrefno') ?? ref('txnref') ?? ref('txnid'), raw: raw);
}

/// A link's fields, by lower-case name. Uri.queryParameters refuses the whole
/// link when a shop's name isn't proper UTF-8.
Map<String, String> _fields(Uri u) => {
      for (final part in u.query.split('&'))
        if (part.indexOf('=') case final i when i > 0) _text(part.substring(0, i)).toLowerCase(): _text(part.substring(i + 1)),
    };

String _text(String v) {
  try {
    return Uri.decodeQueryComponent(v);
  } catch (_) {
    final bytes = <int>[];
    for (var i = 0; i < v.length; i++) {
      final hex = v[i] == '%' && i + 2 < v.length ? int.tryParse(v.substring(i + 1, i + 3), radix: 16) : null;
      if (hex != null) i += 2;
      bytes.addAll(hex != null ? [hex] : v[i] == '+' ? const [32] : utf8.encode(v[i]));
    }
    return utf8.decode(bytes, allowMalformed: true);
  }
}

/// UPI IDs that payment companies give to shops. Their stickers often leave out
/// the merchant code, so without this a shop would look like a person.
final _shopId = RegExp(
  r'^(paytmqr|paytm[-.]|e?q[r]?\d{6,}@|bharatpe|gpay-\d+@|vyapar\.|eazypay|ibkpos|pos\.|razorpay|rzr\.|cf\.|cashfree|mswipe|ezetap|pinelabs'
  r'|payswiff|mab\.?\d{6,}@|ombk\.|yespay\.|fcbiz|bajajpay\.\d|autope-\d)'
  r'|\.(rzp|razorpay|payu|eazypay)@|@okbiz\w+$|@fbpe$',
  caseSensitive: false,
);

/// Reads a scanned UPI QR ("upi://pay?pa=...&pn=...&am=...&mc=...").
///
/// A signature alone doesn't make it a shop: payment apps sign people's QRs
/// too. The ones shops make carry NPCI's orgid 000000.
UpiQr? parseUpiQr(String raw) {
  final u = Uri.tryParse(raw.trim());
  if (u == null || u.scheme.toLowerCase() != 'upi') return null;
  final q = _fields(u);
  final pa = q['pa']?.trim();
  if (pa == null || !pa.contains('@')) return null;
  final am = q['am'];
  final mc = q['mc'];
  final name = q['pn']?.trim();
  return UpiQr(
    pa,
    name == null || name.isEmpty ? pa : name,
    am == null ? null : parseRupees(am),
    (mc != null && mc.isNotEmpty && mc != '0000') || ((q['sign'] ?? '').isNotEmpty && q['orgid'] == '000000') || _shopId.hasMatch(pa),
    mcc: mc == null || mc.isEmpty || mc == '0000' ? null : mc,
    raw: raw.trim(),
  );
}

/// Another app's checkout asking to be paid, with Karmify picked as the UPI app.
class PayRequest {
  final String link; // passed on to the UPI app exactly as it came
  final String? from; // the asking app's name, when Android tells
  final bool restored; // Android closed this window after you went to pay
  const PayRequest(this.link, this.from, {this.restored = false});

  /// From the arguments PayRequestActivity starts main() with.
  static PayRequest? fromArgs(List<String> args) => args.length == 4 && args.first == 'pay-request'
      ? PayRequest(args[1], args[2].isEmpty ? null : args[2], restored: args[3] == 'restored')
      : null;
}

class Upi {
  static const _ch = MethodChannel('karmify/upi');
  static List<UpiApp>? _cache;

  /// The link handed to the UPI app.
  ///
  /// A scanned QR is passed on exactly as the shop printed it: merchant QRs
  /// carry their own code, reference and signature, and banks decline the
  /// payment when an app rebuilds or adds to them. Only a missing amount or
  /// note is appended, and to a signed one nothing at all: the signature covers
  /// every field, so the amount is typed in the app instead.
  ///
  /// A typed UPI ID gets the plain person-to-person form (pa, pn, am, cu, tn)
  /// with no transaction reference: a `tr` on a personal UPI ID makes banks
  /// treat it as a merchant request and fail it as a "technical issue".
  static String payUri({required String vpa, required String name, required Paise amount, required String note, String? qrRaw}) {
    final rupees = (amount / 100).toStringAsFixed(2);
    final tn = note.length > 50 ? note.substring(0, 50) : note;
    final qr = qrRaw == null ? null : Uri.tryParse(qrRaw);
    if (qr != null && qr.scheme.toLowerCase() == 'upi') {
      final keys = _fields(qr);
      if (keys['pa']?.trim().toLowerCase() == vpa.trim().toLowerCase()) {
        // A person's signed QR without an amount is only an address: write the
        // plain form of it below, which can carry the amount.
        final signed = (keys['sign'] ?? '').isNotEmpty;
        final noAmount = (parseRupees(keys['am'] ?? '') ?? 0) == 0;
        if (signed && (!noAmount || parseUpiQr(qrRaw!)!.merchant)) return qrRaw!;
        final extra = <String, String>{
          if (noAmount) 'am': rupees,
          if ((keys['cu'] ?? '').isEmpty) 'cu': 'INR',
          if ((keys['tn'] ?? '').isEmpty && tn.isNotEmpty) 'tn': tn,
        };
        if (!signed) {
          if (extra.isEmpty) return qrRaw!;
          final add = extra.entries.map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value).replaceAll('+', '%20')}').join('&');
          final base = qrRaw!.replaceAll(RegExp(r'(?<=[?&])(?:(?:am|cu|tn)=|am=0+(?:\.0*)?)(?:&|$)', caseSensitive: false), '');
          return base.endsWith('?') || base.endsWith('&') ? '$base$add' : '$base&$add';
        }
      }
    }
    String enc(String v) => Uri.encodeQueryComponent(v).replaceAll('+', '%20');
    return [
      'upi://pay?pa=${enc(vpa.trim())}',
      'pn=${enc(name.trim().isEmpty ? vpa.trim() : name.trim())}',
      'am=$rupees',
      'cu=INR',
      if (tn.isNotEmpty) 'tn=${enc(tn)}',
    ].join('&');
  }

  /// False when the amount has to be typed in the app.
  static bool hasAmount(String uri) => RegExp(r'[?&]am=[^&]*[1-9]', caseSensitive: false).hasMatch(uri);

  /// Apps known to open a payment from a QR picture sent to them.
  static const _takesQr = {'com.google.android.apps.nbu.paisa.user'};

  /// NPCI's limit for paying a person from a shared QR.
  static const Paise qrShareLimit = 200000;

  static bool canSendQr(UpiApp app, Paise amount) => _takesQr.contains(app.package) && amount <= qrShareLimit;

  /// P2P payments must not be handed to another UPI app as a payment link:
  /// banks can decline them after PIN entry. Use a QR where supported, or let
  /// the user complete the payment in the app.
  static bool shouldUsePaymentLink({required UpiApp app, required Paise amount, required bool toPerson, UpiQr? qr}) {
    if (toPerson) return false;
    return !(canSendQr(app, amount) && (qr?.mcc == null || qr?.mcc == '7407'));
  }

  /// The app that can pay a person from Karmify (Google Pay), if installed.
  static Future<UpiApp?> personApp() async {
    for (final a in await apps()) {
      if (_takesQr.contains(a.package)) return a;
    }
    return null;
  }

  /// Call right before opening [app] to pay. Leaves a notification that leads
  /// back here and, if you turned it on, brings Karmify back by itself
  /// [settle] after the UPI PIN screen closes. Pass [vpa] and [amount] when
  /// the app can't open filled in, to get buttons that copy them.
  static Future<void> remind(String title, String text, UpiApp? app,
      {String? vpa, Paise? amount, Duration settle = const Duration(seconds: 7)}) async {
    try {
      final notify = await _ch.invokeMethod<bool>('allowReminders') ?? false;
      await _ch.invokeMethod<void>('remind', {
        'title': title,
        'text': text,
        'notify': notify,
        'package': app?.package,
        'settleMs': settle.inMilliseconds,
        'vpa': vpa,
        'amount': amount == null ? null : (amount % 100 == 0 ? '${amount ~/ 100}' : (amount / 100).toStringAsFixed(2)),
      });
    } on PlatformException {
      // Only a convenience: Home still asks.
    }
  }

  /// Whether the phone's screen history shows your UPI PIN being entered in
  /// [package] for a payment handed over at [since]. False without "Usage
  /// access". A PIN doesn't prove the bank accepted the payment.
  static Future<bool> pinEntered(String package, DateTime since) async {
    try {
      return await _ch.invokeMethod<bool>('pinEntered', {'package': package, 'since': since.millisecondsSinceEpoch}) ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// Answers to payments that arrived after Android had closed Karmify, with
  /// the link each was opened with. Each is given once.
  /// With the time the payment was started, which tells them apart.
  static Future<List<(int, String, UpiResult)>> lateReplies() async {
    try {
      final all = await _ch.invokeListMethod<Map<dynamic, dynamic>>('lateReplies') ?? const [];
      return [for (final m in all) (m['id'] as int, m['link'] as String, parseUpiResponse(m['raw'] as String?, m['resultCode'] as int?))];
    } on PlatformException {
      return const [];
    }
  }

  /// Closes the checkout window and gives the app that opened it the UPI app's
  /// answer. [say] shows for a moment over that app.
  static Future<void> finishRequest({String? say}) async {
    try {
      await _ch.invokeMethod<void>('finishRequest', {'say': say});
    } on PlatformException {
      // Already closing.
    }
  }

  static Future<ReturnAccess> returnAccess() async {
    try {
      final m = await _ch.invokeMapMethod<String, bool>('returnAccess');
      return ReturnAccess(screens: m?['screens'] ?? false, front: m?['front'] ?? false);
    } on PlatformException {
      return const ReturnAccess(screens: false, front: false);
    }
  }

  /// Opens a phone settings page: `screens`, `front` or `info`.
  static Future<bool> openSetting(String which) async {
    try {
      return await _ch.invokeMethod<bool>('openSetting', {'which': which}) ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// Tells Android which look you chose, so its start screen matches.
  static Future<void> setNight(String mode) async {
    try {
      await _ch.invokeMethod<void>('setNight', {'mode': mode});
    } on PlatformException {
      // Older phones can't; only the start screen is affected.
    }
  }

  /// Hands [app] the payment as a QR picture, so it opens filled in.
  static Future<bool> sendQr(UpiApp app, String uri) async {
    try {
      return await _ch.invokeMethod<bool>('sendQr', {'uri': uri, 'package': app.package}) ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// Opens [app]'s home screen, for paying inside it by hand.
  static Future<bool> open(UpiApp app) async {
    try {
      return await _ch.invokeMethod<bool>('open', {'package': app.package}) ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// Looks again next time: an app may have been installed or removed.
  static void forgetApps() => _cache = null;

  /// Installed UPI apps, with icons.
  static Future<List<UpiApp>> apps() async {
    if (_cache case final known?) return known;
    final list = await _ch.invokeListMethod<Map<dynamic, dynamic>>('apps') ?? const [];
    return _cache = [
      for (final m in list) UpiApp(m['package'] as String, m['label'] as String, m['icon'] as Uint8List?),
    ]..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
  }

  /// Opens [app] (or the system chooser when null) and waits for its reply.
  static Future<UpiResult> payWith(UpiApp? app, String uri, {required int id}) async {
    try {
      final r = await _ch.invokeMapMethod<String, dynamic>('pay', {'uri': uri, 'package': app?.package, 'id': id});
      return parseUpiResponse(r?['raw'] as String?, r?['resultCode'] as int?);
    } on PlatformException catch (e) {
      return UpiResult(UpiStatus.unknown, raw: e.code, notOpened: e.code == 'NO_APP');
    }
  }

}
