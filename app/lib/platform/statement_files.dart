import 'dart:io';

import 'package:flutter/services.dart';

/// A statement PDF, copied into Karmify's private cache.
class StatementFile {
  const StatementFile(this.path, this.name);
  final String path, name;

  /// Deletes the copy. The one in your Downloads or email stays.
  Future<void> discard() async {
    try {
      await File(path).delete();
    } on FileSystemException {
      // Already gone.
    }
  }

  static const _ch = MethodChannel('karmify/statement');
  static StatementFile? of(Object? m) => m is Map ? StatementFile(m['path'] as String, m['name'] as String) : null;

  /// Opens Android's file picker. Null if you went back without choosing.
  static Future<StatementFile?> pick() async => of(await _ch.invokeMethod<Object?>('pick'));
}

/// PDF passwords you asked Karmify to remember, encrypted on the phone.
class PdfPasswords {
  static Future<List<String>> all() async {
    try {
      return (await StatementFile._ch.invokeListMethod<String>('passwords')) ?? const [];
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  static Future<void> remember(String password) => StatementFile._ch.invokeMethod<void>('remember', password);
  static Future<void> forgetAll() => StatementFile._ch.invokeMethod<void>('forget');
}
