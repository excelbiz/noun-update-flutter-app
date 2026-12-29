import 'dart:convert';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'api_client.dart';

/// Files are app-private. This is not DRM. The lease is stored in secure storage.
class SemesterVideoStore {
  const SemesterVideoStore();
  static const _secure = FlutterSecureStorage();
  static const _accountKey = 'nu_semester_video_account';
  Future<void> rememberAccount(String account) async {
    if (!RegExp(r'^[1-9][0-9]*$').hasMatch(account)) throw const FormatException();
    await _secure.write(key: _accountKey, value: account);
  }
  Future<Directory> _folder(String account) async {
    if (!RegExp(r'^[1-9][0-9]*$').hasMatch(account)) throw const FormatException();
    final root = await getApplicationSupportDirectory();
    return Directory('${root.path}/semester-videos/$account');
  }
  String _key(String account, String semester, int id) => 'nu_video_${account}_${semester}_$id';
  Future<List<Map<String, dynamic>>> list() async {
    final account = await _secure.read(key: _accountKey);
    if (account == null) return [];
    final folder = await _folder(account);
    if (!await folder.exists()) return [];
    final result = <Map<String, dynamic>>[];
    await for (final entity in folder.list(followLinks: false)) {
      if (entity is! File || !entity.path.endsWith('.mp4')) continue;
      final name = entity.uri.pathSegments.last;
      final match = RegExp(r'^(20[0-9]{2}_[12])_([1-9][0-9]*)\.mp4$').firstMatch(name);
      if (match == null) continue;
      final data = await _secure.read(key: _key(account, match[1]!, int.parse(match[2]!)));
      if (data == null) continue;
      final meta = jsonDecode(data) as Map<String, dynamic>;
      final expiry = DateTime.tryParse('${meta['expires']}');
      if (expiry != null && DateTime.now().toUtc().isBefore(expiry)) {
        result.add({...meta, 'path': entity.path});
      }
    }
    return result;
  }
  Future<void> save(ApiClient api, String account, String semester,
    Map<String, dynamic> lesson, DateTime expires, void Function(int, int?) progress) async {
    final id = int.parse('${lesson['id']}');
    if (id < 1 || !RegExp(r'^20[0-9]{2}_[12]$').hasMatch(semester) ||
      !expires.isAfter(DateTime.now().toUtc())) throw const FormatException('Invalid offline access.');
    final folder = await _folder(account);
    await folder.create(recursive: true);
    final target = File('${folder.path}/${semester}_$id.mp4');
    final temp = File('${target.path}.part');
    final response = await api.downloadSemesterVideo(id, semester);
    final sink = temp.openWrite();
    var count = 0;
    try {
      await for (final chunk in response.stream) {
        count += chunk.length;
        if (count > 1000000000) throw const FileSystemException('Lecture exceeds the 1 GB limit.');
        sink.add(chunk);
        progress(count, response.contentLength);
      }
      await sink.flush();
      await sink.close();
      if (count == 0 || (response.contentLength != null && count != response.contentLength)) {
        throw const FileSystemException('Download was interrupted.');
      }
      await temp.rename(target.path);
      await _secure.write(key: _key(account, semester, id), value: jsonEncode({
        ...lesson, 'semester': semester, 'expires': expires.toUtc().toIso8601String(),
      }));
      await rememberAccount(account);
    } catch (_) {
      try { await sink.close(); } catch (_) {}
      if (await temp.exists()) await temp.delete();
      rethrow;
    }
  }
  Future<void> remove(Map<String, dynamic> item) async {
    final account = await _secure.read(key: _accountKey);
    if (account == null) return;
    final semester = '${item['semester']}';
    final id = int.tryParse('${item['id']}');
    if (id == null || id < 1 || !RegExp(r'^20[0-9]{2}_[12]$').hasMatch(semester)) return;
    final folder = await _folder(account);
    final file = File('${folder.path}/${semester}_$id.mp4');
    await _secure.delete(key: _key(account, semester, id));
    if (await file.exists()) await file.delete();
  }
}
