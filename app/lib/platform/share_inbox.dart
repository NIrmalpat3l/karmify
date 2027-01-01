import 'package:flutter/services.dart';

import '../core/receipt_parser.dart';
import 'statement_files.dart';

/// Receipts and statements shared to Karmify from another app's Share button.
class ShareInbox {
  static const _ch = MethodChannel('karmify/share');

  /// [onReading] fires when a picture starts being read, [onReceipt] with the
  /// lines found in it (none if it couldn't be read), and [onStatement] with a
  /// shared PDF.
  static void listen({required void Function() onReading, required void Function(List<ReceiptLine>) onReceipt, required void Function(StatementFile) onStatement}) {
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'reading') onReading();
      if (call.method == 'shared') onReceipt(_lines(call.arguments as Map));
      if (call.method == 'statement') onStatement(StatementFile.of(call.arguments)!);
    });
    // Anything shared while the app was still starting is delivered now.
    _ch.invokeMethod<void>('ready').ignore();
  }

  static void stop() => _ch.setMethodCallHandler(null);

  static List<ReceiptLine> _lines(Map<dynamic, dynamic> m) {
    if (m['text'] case final String text) {
      return [for (final (i, l) in text.split('\n').indexed) ReceiptLine(l, top: i * 10)];
    }
    return [
      for (final l in (m['lines'] as List? ?? const []).cast<Map<dynamic, dynamic>>())
        ReceiptLine(l['text'] as String, top: l['top'] as double, left: l['left'] as double, height: l['height'] as double),
    ];
  }
}
