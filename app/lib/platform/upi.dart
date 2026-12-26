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
  const UpiResult(this.status, {this.reference, this.raw});
}

/// What a scanned UPI QR says.
class UpiQr {
  final String vpa;
  final String name;
  final Paise? amount;
  final bool merchant; // the QR carries a merchant code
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
    kv[part.substring(0, i).trim().toLowerCase()] = Uri.decodeQueryComponent(part.substring(i + 1).trim());
  }
  final s = (kv['status'] ?? '').toUpperCase();
  final status = switch (s) {
    'SUCCESS' || 'SUCCESSFUL' => UpiStatus.success,
    'SUBMITTED' || 'PENDING' => UpiStatus.submitted,
    'FAILURE' || 'FAILED' => UpiStatus.failure,
    _ => resultCode == 0 ? UpiStatus.cancelled : UpiStatus.unknown,
  };
  String? ref(String k) {
    final v = kv[k];
    return v == null || v.isEmpty || v.toLowerCase() == 'null' || v.toLowerCase() == 'na' ? null : v;
  }

  return UpiResult(status, reference: ref('approvalrefno') ?? ref('txnref') ?? ref('txnid'), raw: raw);
}

/// Reads a scanned UPI QR ("upi://pay?pa=...&pn=...&am=...&mc=...").
UpiQr? parseUpiQr(String raw) {
  final u = Uri.tryParse(raw.trim());
  if (u == null || u.scheme.toLowerCase() != 'upi') return null;
  final q = {for (final e in u.queryParameters.entries) e.key.toLowerCase(): e.value};
  final pa = q['pa']?.trim();
  if (pa == null || !pa.contains('@')) return null;
  final am = q['am'];
  final mc = q['mc'];
  final name = q['pn']?.trim();
  return UpiQr(
    pa,
    name == null || name.isEmpty ? pa : name,
    am == null ? null : parseRupees(am),
    mc != null && mc.isNotEmpty && mc != '0000',
    mcc: mc == null || mc.isEmpty || mc == '0000' ? null : mc,
    raw: raw.trim(),
  );
}

class Upi {
  static const _ch = MethodChannel('karmify/upi');
  static List<UpiApp>? _cache;

  /// The link handed to the UPI app.
  ///
  /// A scanned QR is passed on exactly as the shop printed it: merchant QRs
  /// carry their own code, reference and signature, and banks decline the
  /// payment when an app rebuilds or adds to them. Only a missing amount or
  /// note is appended.
  ///
  /// A typed UPI ID gets the plain person-to-person form (pa, pn, am, cu, tn)
  /// with no transaction reference: a `tr` on a personal UPI ID makes banks
  /// treat it as a merchant request and fail it as a "technical issue".
  static String payUri({required String vpa, required String name, required Paise amount, required String note, String? qrRaw}) {
    final rupees = (amount / 100).toStringAsFixed(2);
    final tn = note.length > 50 ? note.substring(0, 50) : note;
    final qr = qrRaw == null ? null : Uri.tryParse(qrRaw);
    if (qr != null && qr.scheme.toLowerCase() == 'upi') {
      final keys = {for (final k in qr.queryParameters.keys) k.toLowerCase(): qr.queryParameters[k]};
      if (keys['pa']?.trim().toLowerCase() == vpa.trim().toLowerCase()) {
        final extra = <String, String>{
          if ((keys['am'] ?? '').isEmpty) 'am': rupees,
          if ((keys['cu'] ?? '').isEmpty) 'cu': 'INR',
          if ((keys['tn'] ?? '').isEmpty && tn.isNotEmpty && keys['sign'] == null) 'tn': tn,
        };
        if (extra.isEmpty) return qrRaw!;
        final add = extra.entries.map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value).replaceAll('+', '%20')}').join('&');
        final base = qrRaw!.replaceAll(RegExp(r'&?\b(am|cu|tn)=(?=&|$)', caseSensitive: false), '');
        return base.contains('?') ? (base.endsWith('?') ? '$base$add' : '$base&$add') : '$base?$add';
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

  /// Apps known to open a payment from a QR picture sent to them.
  static const _takesQr = {'com.google.android.apps.nbu.paisa.user'};

  /// NPCI's limit for paying a person from a shared QR.
  static const Paise qrShareLimit = 200000;

  static bool canSendQr(UpiApp app, Paise amount) => _takesQr.contains(app.package) && amount <= qrShareLimit;

  /// The app that can pay a person from Karmify (Google Pay), if installed.
  static Future<UpiApp?> personApp() async {
    for (final a in await apps()) {
      if (_takesQr.contains(a.package)) return a;
    }
    return null;
  }

  /// Call right before opening [app] to pay. Leaves a notification that leads
  /// back here and, if you turned it on, brings Karmify back by itself
  /// [settle] after the UPI PIN screen closes.
  static Future<void> remind(String title, String text, UpiApp? app, {Duration settle = const Duration(seconds: 5)}) async {
    try {
      final notify = await _ch.invokeMethod<bool>('allowReminders') ?? false;
      await _ch.invokeMethod<void>('remind', {
        'title': title,
        'text': text,
        'notify': notify,
        'package': app?.package,
        'settleMs': settle.inMilliseconds,
      });
    } on PlatformException {
      // Only a convenience: Home still asks.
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

  /// Installed UPI apps, with icons.
  static Future<List<UpiApp>> apps({bool refresh = false}) async {
    if (_cache != null && !refresh) return _cache!;
    final list = await _ch.invokeListMethod<Map<dynamic, dynamic>>('apps') ?? const [];
    _cache = [
      for (final m in list) UpiApp(m['package'] as String, m['label'] as String, m['icon'] as Uint8List?),
    ]..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
    return _cache!;
  }

  /// Opens [app] (or the system chooser when null) and waits for its reply.
  static Future<UpiResult> payWith(UpiApp? app, String uri) async {
    try {
      final r = await _ch.invokeMapMethod<String, dynamic>('pay', {'uri': uri, 'package': app?.package});
      return parseUpiResponse(r?['raw'] as String?, r?['resultCode'] as int?);
    } on PlatformException catch (e) {
      return UpiResult(UpiStatus.failure, raw: e.code);
    }
  }

}
