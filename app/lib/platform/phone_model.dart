import 'package:flutter/services.dart';

enum ModelStatus { none, download, downloading, ready }

/// Gemini Nano, the AI model built into newer Android phones. It runs on the
/// phone and works offline. Other phones don't have it; Karmify then goes by
/// your past payments alone.
class PhoneModel {
  static const _ch = MethodChannel('karmify/ai');

  static Future<ModelStatus> status() async {
    try {
      return ModelStatus.values.asNameMap()[await _ch.invokeMethod<String>('status')] ?? ModelStatus.none;
    } on PlatformException {
      return ModelStatus.none;
    } on MissingPluginException {
      return ModelStatus.none;
    }
  }

  static Future<bool> download({void Function(int bytes)? progress}) async {
    _ch.setMethodCallHandler((c) async {
      if (c.method == 'progress') progress?.call(c.arguments as int);
    });
    try {
      return await _ch.invokeMethod<bool>('download') ?? false;
    } on PlatformException {
      return false;
    } finally {
      _ch.setMethodCallHandler(null);
    }
  }

  /// Throws a [PlatformException] when it's busy or used too much for now.
  static Future<String?> ask(String prompt, {int tokens = 40}) => _ch.invokeMethod<String>('ask', {'prompt': prompt, 'tokens': tokens});
}
