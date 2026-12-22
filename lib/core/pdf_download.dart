import 'dart:typed_data' show Uint8List;

import 'package:file_saver/file_saver.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart' show PlatformException;

/// Saves a completed PDF without granting the app broad storage access.
Future<String?> saveStudentPdf(String title, {String? filePath, Uint8List? bytes}) async {
  final cleaned = title.replaceAll(RegExp(r'[^A-Za-z0-9 _.-]'), '').trim()
    .replaceFirst(RegExp(r'\.pdf$', caseSensitive: false), '').trim();
  final name = cleaned.isEmpty ? 'NOUN Update' : cleaned;
  final boundedName = name.length > 100 ? name.substring(0, 100).trimRight() : name;
  final saver = FileSaver.instance;
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    try {
      final saved = await saver.saveToDownloads(name: boundedName, filePath: filePath, bytes: bytes,
        fileExtension: 'pdf', mimeType: MimeType.pdf, subfolder: 'NOUN Update');
      if (saved != null && saved.isNotEmpty) return 'Downloads/NOUN Update';
    } on PlatformException {
      // The system picker also works on older Android without a storage grant.
    } on UnsupportedError {
      // Keep the same picker on platforms without a shared download directory.
    }
  }
  final saved = await saver.saveAs(name: boundedName, filePath: filePath, bytes: bytes,
    fileExtension: 'pdf', mimeType: MimeType.pdf);
  return saved != null && saved.isNotEmpty ? 'your selected folder' : null;
}
