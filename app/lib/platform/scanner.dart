import 'package:flutter/services.dart';

/// Google's QR scanner (from Play services). Needs no camera permission.
class Scanner {
  static const _ch = MethodChannel('karmify/scan');

  /// The scanned text, or null when the user backed out.
  static Future<String?> scan() => _ch.invokeMethod<String>('scan');
}
