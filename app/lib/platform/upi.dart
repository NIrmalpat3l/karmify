import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/money.dart';

/// A UPI app installed on the phone (GPay, PhonePe, super.money, PayZapp...).
class UpiApp {
  final String package;
  final String label;
  final Uint8List? icon; // PNG, null when the icon could not be read
  const UpiApp(this.package, this.label, this.icon);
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
  const UpiQr(this.vpa, this.name, this.amount, this.merchant, {this.mcc});
}

/// Reads the reply a UPI app sends back, e.g.
/// "txnId=AXI123&responseCode=00&Status=SUCCESS&txnRef=KMF1&ApprovalRefNo=435911802276".
/// [resultCode] is Android's: -1 OK, 0 cancelled.
UpiResult parseUpiResponse(String? raw, int? resultCode) {
  if (raw == null || raw.trim().isEmpty) {
    return UpiResult(resultCode == 0 ? UpiStatus.cancelled : UpiStatus.unknown, raw: raw);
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
  );
}

class Upi {
  static const _ch = MethodChannel('karmify/upi');
  static List<UpiApp>? _cache;

  static Uri payUri({required String vpa, required String name, required Paise amount, required String note, String? ref}) {
    final rupees = (amount / 100).toStringAsFixed(2);
    return Uri(scheme: 'upi', host: 'pay', queryParameters: {
      'pa': vpa,
      'pn': name,
      'am': rupees,
      'cu': 'INR',
      if (note.isNotEmpty) 'tn': note.length > 50 ? note.substring(0, 50) : note,
      'tr': ?ref,
    });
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
  static Future<UpiResult> payWith(UpiApp? app, Uri uri) async {
    try {
      final r = await _ch.invokeMapMethod<String, dynamic>('pay', {'uri': uri.toString(), 'package': app?.package});
      return parseUpiResponse(r?['raw'] as String?, r?['resultCode'] as int?);
    } on PlatformException catch (e) {
      return UpiResult(UpiStatus.failure, raw: e.code);
    }
  }

  /// Fire-and-forget payment through the system chooser (used for settling up).
  static Future<bool> pay({required String vpa, required String name, required Paise amount, required String note}) =>
      launchUrl(payUri(vpa: vpa, name: name, amount: amount, note: note), mode: LaunchMode.externalApplication);
}
