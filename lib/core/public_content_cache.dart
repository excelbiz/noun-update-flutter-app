import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// A small, disposable cache for explicitly public, read-only responses.
class PublicContentCache {
  PublicContentCache({Future<Directory> Function()? directory, DateTime Function()? now})
    : _directory = directory ?? getApplicationCacheDirectory,
      _now = now ?? DateTime.now;

  final Future<Directory> Function() _directory;
  final DateTime Function() _now;
  static const _maxEntries = 36;
  static const _maxBytes = 220000;
  static const expiry = Duration(days: 7);

  static bool allows(String path) {
    final uri = Uri.tryParse(path);
    if (uri == null || uri.hasScheme || uri.hasAuthority || uri.hasFragment ||
        path.length > 180 || uri.queryParameters.keys.any((key) =>
            !const {'page', 'q', 'course', 'code', 'semester', 'source', 'distribution'}.contains(key))) return false;
    return RegExp(
      r'^/(?:fetch_statuses\.php|app/notifications/config|calendar|services|study/[A-Z0-9]{5,12}|materials(?:/search)?|past-questions|tma-archive|'
      r'course-summaries/catalogue|exam-summaries|motivation/today|'
      r'posts/(?:announcements|exams|news|blog|scholarships|guides|career)(?:/[1-9][0-9]{0,9})?)$',
    ).hasMatch(uri.path);
  }

  Future<Directory> _folder() async =>
      Directory('${(await _directory()).path}/nu-public-v1');

  String _key(String path) => base64Url.encode(utf8.encode(path)).replaceAll('=', '');

  Future<({Object data, Duration age})?> read(String path) async {
    if (!allows(path)) return null;
    try {
      final file = File('${(await _folder()).path}/${_key(path)}.json');
      if (!await file.exists() || await file.length() > _maxBytes) return null;
      final age = _now().difference(await file.lastModified());
      if (age.isNegative || age > expiry) return null;
      final data = jsonDecode(await file.readAsString());
      return data is Map || data is List ? (data: data as Object, age: age) : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> write(String path, Object data) async {
    if (!allows(path)) return;
    try {
      final bytes = utf8.encode(jsonEncode(data));
      if (bytes.length > _maxBytes) return;
      final folder = await (await _folder()).create(recursive: true);
      final temporary = await folder.createTemp('write-');
      try {
        final entry = await File('${temporary.path}/response.json').writeAsBytes(bytes, flush: true);
        await entry.rename('${folder.path}/${_key(path)}.json');
      } finally {
        await temporary.delete(recursive: true);
      }
      final files = await folder.list(followLinks: false).where((entity) => entity is File).cast<File>().toList();
      if (files.length <= _maxEntries) return;
      final entries = await Future.wait(files.map((file) async => (file, await file.lastModified())));
      entries.sort((a, b) => b.$2.compareTo(a.$2));
      for (final entry in entries.skip(_maxEntries)) {
        await entry.$1.delete();
      }
    } catch (_) {
      // Cache storage is optional.
    }
  }

  Future<void> clear() async {
    try {
      final folder = await _folder();
      if (await folder.exists()) await folder.delete(recursive: true);
    } catch (_) {
      // The OS may have already evicted the cache.
    }
  }
}
