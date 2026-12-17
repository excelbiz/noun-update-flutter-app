import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'api_client.dart';

Map<String, dynamic> coachPayload(Map<String, dynamic> response) {
  final data = response['data'];
  return data is Map<String, dynamic> ? data : response;
}

String coachRequestId() {
  final bytes = List.generate(16, (_) => _random.nextInt(256));
  return bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
}

final _random = Random.secure();

class CoachTarget {
  const CoachTarget(this.module, {this.sample = false});
  final int module;
  final bool sample;
  String get key => '${module}_${sample ? 'sample' : 'member'}';
  String get query => 'module=$module${sample ? '&sample=1' : ''}';
}

class CoachSnapshot {
  const CoachSnapshot(this.data, this.expires, {this.cached = false});
  final Map<String, dynamic> data;
  final DateTime expires;
  final bool cached;
  int get revision => (data['revision'] as num).toInt();
}

/// Private, session-bound lesson snapshots and a write-ahead queue of answers.
class StudyCoachStore extends ChangeNotifier {
  StudyCoachStore(this.api, {Future<Directory> Function()? folder, DateTime Function()? clock})
      : _folder = folder ?? getApplicationSupportDirectory,
        _clock = clock ?? DateTime.now;

  static final _stores = Expando<StudyCoachStore>();
  static StudyCoachStore of(ApiClient api) => _stores[api] ??= StudyCoachStore(api);
  final ApiClient api;
  final Future<Directory> Function() _folder;
  final DateTime Function() _clock;
  static const _maxLease = 86400;
  static const _maxAudioCache = 16 * 1024 * 1024;
  static const _maxPending = 32;
  static final _safeScope = RegExp(r'^[a-f0-9]{32}$');
  static final _safeHash = RegExp(r'^[a-f0-9]{64}$');

  Future<void> _writes = Future.value();
  Future<void>? _syncing;

  Future<Directory?> _space({bool create = false}) async {
    if (kIsWeb) return null;
    try {
      final scope = await api.coachCacheScope(create: create);
      if (scope == null || !_safeScope.hasMatch(scope)) return null;
      final root = Directory('${(await _folder()).path}/nu-coach');
      final dir = Directory('${root.path}/$scope');
      if (create && !await dir.exists()) {
        await dir.create(recursive: true);
        // An old account's encrypted session key is cleared on sign-out.
        await for (final entity in root.list(followLinks: false)) {
          if (entity is Directory && entity.path != dir.path &&
              _safeScope.hasMatch(entity.uri.pathSegments.where((part) => part.isNotEmpty).last)) {
            try { await entity.delete(recursive: true); } on FileSystemException { /* Restricted to this app's cache. */ }
          }
        }
      }
      return await dir.exists() ? dir : null;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>> _read(Directory dir, String name) async {
    try {
      final file = File('${dir.path}/$name.json');
      if (await file.length() > 192 * 1024) return {};
      final json = jsonDecode(await file.readAsString());
      return json is Map<String, dynamic> ? json : {};
    } catch (_) { return {}; }
  }

  Future<void> _write(Directory dir, String name, Map<String, dynamic> value) async {
    final file = File('${dir.path}/$name.json');
    final draft = File('${dir.path}/.$name-${coachRequestId()}.tmp');
    try {
      await draft.writeAsString(jsonEncode(value), flush: true);
      await draft.rename(file.path);
    } finally { if (await draft.exists()) await draft.delete(); }
  }

  Future<T> _serial<T>(Future<T> Function() work) {
    final task = _writes.then((_) => work());
    _writes = task.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return task;
  }

  static bool temporary(Object error) => error is ApiException &&
      (error.code == 'NETWORK_UNAVAILABLE' || (error.statusCode ?? 0) >= 500);

  DateTime _expiry(dynamic seconds, DateTime now) {
    return now.add(Duration(seconds: ((seconds as num?)?.toInt() ?? 0).clamp(0, _maxLease).toInt()));
  }

  Future<CoachSnapshot?> _cached(Directory dir, String name) async {
    final file = await _read(dir, name);
    final readAt = DateTime.tryParse('${file['saved_at']}');
    final expires = DateTime.tryParse('${file['expires']}');
    final content = file['data'];
    final now = _clock();
    if (readAt == null || expires == null || now.isBefore(readAt) || !now.isBefore(expires) ||
        content is! Map<String, dynamic>) return null;
    return CoachSnapshot(content, expires, cached: true);
  }

  Future<void> _remember(Directory dir, String name, Map<String, dynamic> data, DateTime now, DateTime expiry) async {
    if (!now.isBefore(expiry)) {
      final file = File('${dir.path}/$name.json');
      if (await file.exists()) await file.delete();
      return;
    }
    await _write(dir, name, {'data': data, 'saved_at': now.toIso8601String(), 'expires': expiry.toIso8601String()});
  }

  Future<void> rememberHome(Map<String, dynamic> data) async {
    final available = data['coach_sample'] is Map;
    final now = _clock();
    final expires = _expiry(data['active'] == true ? data['coach_offline_seconds'] : (available ? _maxLease : 0), now);
    try {
      final dir = await _space(create: available);
      if (dir != null) {
        await _remember(dir, 'home', {...data, 'wallet_ready': false}, now, expires);
        if (data['active'] != true) {
          await for (final file in dir.list(followLinks: false)) {
            if (file is File && RegExp(r'lesson_[1-9][0-9]*_member\.json$').hasMatch(file.path)) await file.delete();
          }
        }
      }
    } on FileSystemException { /* The live Study Hub is still usable. */ }
  }

  Future<Map<String, dynamic>?> offlineHome() async {
    final dir = await _space();
    if (dir == null) return null;
    final saved = await _cached(dir, 'home');
    if (saved == null) return null;
    final offline = <Map<String, dynamic>>[];
    final name = RegExp(r'^lesson_[1-9][0-9]*_(member|sample)\.json$');
    await for (final file in dir.list(followLinks: false)) {
      final leaf = file.uri.pathSegments.last;
      if (!name.hasMatch(leaf) || (leaf.endsWith('_member.json') && saved.data['active'] != true)) continue;
      final lesson = await _cached(dir, leaf.substring(0, leaf.length - 5));
      if (lesson != null) offline.add({...lesson.data, 'sample': leaf.endsWith('_sample.json')});
    }
    return {...saved.data, 'offline': true, 'wallet_ready': false, 'offline_lessons': offline};
  }

  Future<CoachSnapshot> lesson(CoachTarget target) async {
    final generation = api.sessionGeneration;
    final name = 'lesson_${target.key}';
    Map<String, dynamic> data;
    try {
      data = coachPayload(await api.getJson('/study-hub/coach-lesson?${target.query}'));
    } catch (error) {
      if (generation != api.sessionGeneration) rethrow;
      final dir = await _space();
      if (dir != null && temporary(error)) {
        final saved = await _cached(dir, name);
        if (saved != null) return saved;
      } else if (dir != null && error is ApiException && [403,404,409].contains(error.statusCode)) {
        final file = File('${dir.path}/$name.json');
        if (await file.exists()) await file.delete();
      }
      rethrow;
    }
    if (data['module'] != target.module || data['revision'] is! num || data['options'] is! List ||
        generation != api.sessionGeneration) {
      throw const ApiException('The coached lesson could not be opened. Refresh and try again.');
    }
    final now = _clock();
    final expires = _expiry(data['offline_seconds'], now);
    try {
      final dir = await _space(create: true);
      if (dir != null && generation == api.sessionGeneration) await _remember(dir, name, data, now, expires);
    } on FileSystemException { /* Reading online does not depend on disk space. */ }
    return CoachSnapshot(data, expires);
  }

  bool offlineAllowed(CoachSnapshot lesson) => _clock().isBefore(lesson.expires);

  Future<File> audio(CoachTarget target, CoachSnapshot lesson) async {
    final audio = lesson.data['audio'];
    if (audio is! Map || audio['sha256'] is! String || audio['bytes'] is! int ||
        !_safeHash.hasMatch(audio['sha256'] as String)) {
      throw const ApiException('There is no recording for this lesson. The transcript is available.');
    }
    if (lesson.cached && !offlineAllowed(lesson)) {
      throw const ApiException('Connect to the internet to refresh your Study Coach access.');
    }
    final generation = api.sessionGeneration;
    final dir = await _space(create: true);
    if (dir == null || generation != api.sessionGeneration) {
      throw const ApiException('Audio storage is unavailable. The transcript is available.');
    }
    final hash = audio['sha256'] as String;
    final size = audio['bytes'] as int;
    final file = File('${dir.path}/$hash.mp3');
    if (offlineAllowed(lesson) && await file.exists() && await file.length() == size &&
        sha256.convert(await file.readAsBytes()).toString() == hash && generation == api.sessionGeneration) {
      await file.setLastModified(_clock());
      return file;
    }
    if (lesson.cached) {
      throw const ApiException('Audio has not been downloaded. Read the transcript or listen when connected.');
    }
    final bytes = await api.studyCoachAudio(module: target.module, revision: lesson.revision, sample: target.sample, size: size);
    if (sha256.convert(bytes).toString() != hash || generation != api.sessionGeneration) {
      throw const ApiException('The recording download was interrupted. Try again or read the transcript.');
    }
    return _serial(() async {
      if (generation != api.sessionGeneration) throw const ApiException('Your Study Hub session changed.');
      final directoryFiles = await dir.list(followLinks: false).where((entry) =>
        entry is File && entry.path.endsWith('.mp3') && entry.path != file.path).cast<File>().toList();
      final sizes = <(File, FileStat)>[for (final entry in directoryFiles) (entry, await entry.stat())]
        ..sort((a, b) => a.$2.modified.compareTo(b.$2.modified));
      var total = size + sizes.fold(0, (sum, entry) => sum + entry.$2.size);
      for (final entry in sizes) {
        if (total <= _maxAudioCache) break;
        await entry.$1.delete();
        total -= entry.$2.size;
      }
      final draft = File('${dir.path}/.$hash-${coachRequestId()}.tmp');
      try {
        await draft.writeAsBytes(bytes, flush: true);
        await draft.rename(file.path);
      } finally { if (await draft.exists()) await draft.delete(); }
      return file;
    });
  }

  Future<void> clearAudio() async {
    final dir = await _space();
    if (dir == null) return;
    await _serial(() async {
      await for (final file in dir.list(followLinks: false)) {
        if (file is File && file.path.endsWith('.mp3')) await file.delete();
      }
    });
  }

  String _answerKey(CoachTarget target, int revision) => '${target.key}_$revision';

  Future<Map<String, dynamic>?> answerState(CoachTarget target, int revision) async {
    final dir = await _space();
    if (dir == null) return null;
    final state = await _read(dir, 'answers');
    final key = _answerKey(target, revision);
    for (final item in state['pending'] as List? ?? const []) {
      if (item is Map<String, dynamic> && item['key'] == key) return {'pending': true, 'answer_index': item['answer_index']};
    }
    final result = (state['results'] as Map?)?[key];
    return result is Map<String, dynamic> ? result : null;
  }

  Future<Map<String, dynamic>?> answer(CoachTarget target, CoachSnapshot lesson, int index, String requestId) async {
    if (lesson.cached && !offlineAllowed(lesson)) {
      throw const ApiException('Connect to the internet to refresh your Study Coach access.');
    }
    final generation = api.sessionGeneration;
    final dir = await _space(create: true);
    final attempt = <String, dynamic>{
      'key': _answerKey(target, lesson.revision), 'query': target.query, 'revision': lesson.revision,
      'request_id': requestId, 'answer_index': index,
    };
    if (generation != api.sessionGeneration) throw const ApiException('Your Study Hub session changed.');
    if (dir == null) return _sendAnswer(attempt);
    await _serial(() async {
      if (generation != api.sessionGeneration) throw const ApiException('Your Study Hub session changed.');
      final state = await _read(dir, 'answers');
      final pending = List<Map<String, dynamic>>.from(state['pending'] as List? ?? []);
      if (pending.any((item) => item['key'] == attempt['key'])) return;
      if (pending.length >= _maxPending) throw const ApiException('Sync your saved answers before adding another.');
      await _write(dir, 'answers', {...state, 'pending': [...pending, attempt]});
    });
    await sync();
    return answerState(target, lesson.revision);
  }

  Future<Map<String, dynamic>> _sendAnswer(Map<String, dynamic> attempt) async {
    final result = await api.postJson('/study-hub/coach-answer?${attempt['query']}&revision=${attempt['revision']}',
      {'request_id': attempt['request_id'], 'answer_index': attempt['answer_index']});
    return {...coachPayload(result), 'answer_index': attempt['answer_index']};
  }

  Future<void> sync() {
    return _syncing ??= _drain().whenComplete(() => _syncing = null);
  }

  Future<void> _drain() async {
    final generation = api.sessionGeneration;
    final dir = await _space();
    if (dir == null) return;
    final deferred = <String>{};
    try {
      while (generation == api.sessionGeneration) {
        final state = await _read(dir, 'answers');
        final pending = (state['pending'] as List? ?? []).where((item) => !deferred.contains(item['request_id'])).toList();
        if (pending.isEmpty || generation != api.sessionGeneration) break;
        final attempt = Map<String, dynamic>.from(pending.first as Map);
        Map<String, dynamic> result;
        try {
          result = await _sendAnswer(attempt);
        } on ApiException catch (error) {
          if (temporary(error) || error.statusCode == 401 || error.statusCode == 429) break;
          if (error.code == 'HUB_MEMBERSHIP') {
            deferred.add(attempt['request_id'] as String);
            continue;
          }
          result = {'error': studentMessage(error), 'answer_index': attempt['answer_index']};
        }
        if (generation != api.sessionGeneration) break;
        await _serial(() async {
          final current = await _read(dir, 'answers');
          final queued = List<Map<String, dynamic>>.from(current['pending'] as List? ?? []);
          final old = Map<String, dynamic>.from(current['results'] as Map? ?? {});
          final key = attempt['key'] as String;
          old.remove(key);
          old[key] = result;
          if (old.length > 48) old.remove(old.keys.first);
          await _write(dir, 'answers', {
            'pending': queued.where((item) => item['request_id'] != attempt['request_id']).toList(),
            'results': old,
          });
        });
        notifyListeners();
      }
    } on FileSystemException { /* Keep the write-ahead answer for a later retry. */ }
  }

  Future<void> event(CoachTarget target, CoachSnapshot lesson, String event) async {
    if (lesson.cached) return;
    try {
      await api.postJson('/study-hub/coach-event?${target.query}&revision=${lesson.revision}', {'event': event});
    } catch (_) { /* Optional aggregated usage counts do not interrupt learning. */ }
  }

  Future<void> recordVisit(CoachTarget target, CoachSnapshot lesson) async {
    if (lesson.cached) return;
    try {
      final dir = await _space();
      if (dir == null) return;
      final course = lesson.data['course'] as String?;
      if (course == null) return;
      final day = _clock().toUtc().toIso8601String().substring(0, 10);
      final last = await _serial(() async {
        final visits = await _read(dir, 'visits');
        final previous = visits[course];
        if (previous != day) await _write(dir, 'visits', {...visits, course: day});
        return previous;
      });
      if (last != null && last != day) await event(target, lesson, 'return');
    } catch (_) { /* Optional aggregated usage counts do not interrupt learning. */ }
  }
}
