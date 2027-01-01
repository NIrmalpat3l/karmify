import 'dart:ffi';
import 'dart:io';

import 'package:pdfium_dart/pdfium_dart.dart';

/// Phones have the PDF library inside the app. On a computer it's downloaded
/// once, and loaded here so the reader finds it.
Future<void> loadPdfium() async {
  final dir = Directory('${Directory.systemTemp.path}/karmify_pdfium')..createSync(recursive: true);
  DynamicLibrary.open(await PDFiumDownloader.downloadAndGetPDFiumModulePath(dir.path));
}
