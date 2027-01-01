import 'dart:io';
import 'dart:math';

import 'package:pdfrx_engine/pdfrx_engine.dart';

import '../core/statement.dart';

/// The PDF needs a password, or the one given is wrong.
class PdfLocked implements Exception {}

/// The PDF can't be read: it isn't one, or it's damaged.
class PdfUnreadable implements Exception {}

bool _started = false;

Future<void> _start() async {
  if (_started) return;
  Pdfrx.getCacheDirectory ??= () => Directory.systemTemp.path;
  await PdfrxEntryFunctions.instance.init();
  _started = true;
}

/// Every word of the PDF at [path] with its place on the page. Read on the
/// phone; the file isn't sent anywhere. Empty for a scan, which holds a picture
/// and no text.
Future<List<Word>> readPdfWords(String path, {String? password, void Function(int page, int of)? progress}) async {
  await _start();
  final PdfDocument doc;
  try {
    var asked = false;
    doc = await PdfDocument.openFile(path, passwordProvider: () {
      if (asked) return null;
      asked = true;
      return password;
    });
  } on PdfPasswordException {
    throw PdfLocked();
  } on PdfException {
    throw PdfUnreadable();
  }
  try {
    final words = <Word>[];
    for (final page in doc.pages) {
      progress?.call(page.pageNumber, doc.pages.length);
      final raw = await page.loadText();
      if (raw != null) words.addAll(wordsOf(raw, page));
    }
    return words;
  } finally {
    await doc.dispose();
  }
}

/// Puts letters together into words. A space ends one, and so does a jump to
/// another column or line.
List<Word> wordsOf(PdfPageRawText raw, PdfPage page) {
  final out = <Word>[];
  final b = StringBuffer();
  double left = 0, right = 0, top = 0, bottom = 0;
  void end() {
    if (b.isNotEmpty) out.add(Word('$b', page: page.pageNumber, left: left, right: right, top: top, bottom: bottom));
    b.clear();
  }

  final n = min(raw.fullText.length, raw.charRects.length);
  for (var i = 0; i < n; i++) {
    final c = raw.fullText[i];
    if (c.trim().isEmpty || c.codeUnitAt(0) < 32 || c == '\u00ad' || c == '\ufffe') {
      end();
      continue;
    }
    final r = _upright(raw.charRects[i], page);
    if (b.isNotEmpty) {
      final height = max(bottom - top, r.bottom - r.top);
      final sameLine = r.top < bottom && r.bottom > top;
      if (!sameLine || r.left - right > height * .8 || r.left < left) end();
    }
    if (b.isEmpty) {
      (left, right, top, bottom) = (r.left, r.right, r.top, r.bottom);
    } else {
      (right, top, bottom) = (max(right, r.right), min(top, r.top), max(bottom, r.bottom));
    }
    b.write(c);
  }
  end();
  return out;
}

/// PDFs count from the bottom of an unturned page; this counts from the top of
/// the page as you see it.
({double left, double right, double top, double bottom}) _upright(PdfRect r, PdfPage page) {
  final turned = page.rotation == PdfPageRotation.clockwise90 || page.rotation == PdfPageRotation.clockwise270;
  final (w, h) = turned ? (page.height, page.width) : (page.width, page.height); // before turning
  return switch (page.rotation) {
    PdfPageRotation.none => (left: r.left, right: r.right, top: h - r.top, bottom: h - r.bottom),
    PdfPageRotation.clockwise90 => (left: r.bottom, right: r.top, top: r.left, bottom: r.right),
    PdfPageRotation.clockwise180 => (left: w - r.right, right: w - r.left, top: r.bottom, bottom: r.top),
    PdfPageRotation.clockwise270 => (left: h - r.top, right: h - r.bottom, top: w - r.right, bottom: w - r.left),
  };
}
