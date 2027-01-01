import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Karmify's own letters, and Flutter's icons, instead of the boxes tests draw.
Future<void> loadFonts() async {
  Future<ByteData> read(String path) async => ByteData.sublistView(await File(path).readAsBytes());
  for (final (family, weights) in [('AnekText', [400, 500, 600, 700]), ('AnekTicket', [600, 700, 800])]) {
    final f = FontLoader(family);
    for (final w in weights) {
      f.addFont(read('fonts/$family-$w.ttf'));
    }
    await f.load();
  }
  final flutter = Platform.environment['FLUTTER_ROOT'] ?? File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.path;
  final icons = '$flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  if (File(icons).existsSync()) await (FontLoader('MaterialIcons')..addFont(read(icons))).load();
}

/// Lets the database answer, and animations run to their end.
Future<void> settle(WidgetTester t, {int times = 6}) async {
  for (var i = 0; i < times; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await t.pump(const Duration(milliseconds: 300));
  }
}
