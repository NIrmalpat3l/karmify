import 'package:flutter/services.dart';

class RawSms {
  final int id;
  final String sender;
  final String body;
  final DateTime at;
  const RawSms(this.id, this.sender, this.body, this.at);
}

/// Reads the SMS inbox through a small Kotlin channel (see MainActivity.kt).
class SmsBridge {
  static const _ch = MethodChannel('karmify/sms');

  static Future<bool> hasPermission() async => (await _ch.invokeMethod<bool>('hasPermission')) ?? false;

  /// Shows Android's permission prompt. Returns whether access was given.
  static Future<bool> requestPermission() async => (await _ch.invokeMethod<bool>('requestPermission')) ?? false;

  /// Messages with an id above [afterId] and newer than [since], oldest first.
  static Future<List<RawSms>> inbox({required int afterId, required DateTime since}) async {
    final list = await _ch.invokeListMethod<Map<dynamic, dynamic>>(
      'inbox',
      {'afterId': afterId, 'since': since.millisecondsSinceEpoch},
    );
    return (list ?? const [])
        .map((m) => RawSms(
              (m['id'] as num).toInt(),
              (m['address'] as String?) ?? '',
              (m['body'] as String?) ?? '',
              DateTime.fromMillisecondsSinceEpoch((m['date'] as num).toInt()),
            ))
        .toList();
  }
}
