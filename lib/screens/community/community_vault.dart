import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/api_client.dart';

const communityMedia = MethodChannel('nounupdate/community_media');

class CommunityVault {
  CommunityVault._(this.root);

  final Directory root;
  static final _id = RegExp(r'^[a-f0-9]{32}$');
  static final _room = RegExp(r'^[a-z0-9_-]{3,39}$');
  Future<void> _writes = Future<void>.value();

  static Future<CommunityVault> open(String accountId) async {
    final directory = Platform.isAndroid
        ? Directory((await communityMedia.invokeMethod<String>('storagePath'))!)
        : await getApplicationSupportDirectory();
    return fromAppDirectory(directory, accountId);
  }

  static Future<CommunityVault> fromAppDirectory(
    Directory directory,
    String accountId,
  ) async {
    if (!RegExp(r'^[1-9][0-9]{0,18}$').hasMatch(accountId)) {
      throw const ApiException('Sign in to open your local community history.');
    }
    final root = Directory('${directory.path}/noun-community/$accountId');
    await root.create(recursive: true);
    return CommunityVault._(root);
  }

  static String requestId() {
    final random = Random.secure();
    return List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  String _roomPath(String room) {
    if (!_room.hasMatch(room))
      throw const ApiException('This group is unavailable.');
    return '${root.path}/$room';
  }

  Future<Map<String, dynamic>> _read(String path) async {
    try {
      final object = jsonDecode(await File(path).readAsString());
      return object is Map ? Map<String, dynamic>.from(object) : {};
    } on FileSystemException {
      if (await File(path).exists()) rethrow;
      return {};
    }
  }

  Future<void> _serial(Future<void> Function() action) {
    final next = _writes.catchError((Object _) {}).then((_) => action());
    _writes = next;
    return next;
  }

  Future<void> _writeFile(String path, String value) async {
    final temporary = File('$path.pending');
    await temporary.parent.create(recursive: true);
    await temporary.writeAsString(value, flush: true);
    await temporary.rename(path);
  }

  Future<void> _write(String path, Map<String, dynamic> data) {
    final value = jsonEncode(data);
    return _serial(() => _writeFile(path, value));
  }

  Future<Map<String, dynamic>> directory() =>
      _read('${root.path}/directory.json');
  Future<void> saveDirectory(Map<String, dynamic> data) =>
      _write('${root.path}/directory.json', data);
  Future<Map<String, dynamic>> room(String room) async {
    await _writes.catchError((Object _) {});
    return _read('${_roomPath(room)}/messages.json');
  }

  Future<void> saveRoom(String room, Map<String, dynamic> data) =>
      _write('${_roomPath(room)}/messages.json', data);

  String get _chatPreferences => '${root.path}/chats.json';

  Future<Map<String, dynamic>> chats() => _read(_chatPreferences);

  Future<void> rememberChat(String room, Map<String, dynamic> change) {
    _roomPath(room);
    return _serial(() async {
      final preferences = await chats();
      final previous = Map<String, dynamic>.from(
        preferences[room] as Map? ?? {},
      );
      preferences[room] = {...previous, ...change};
      await _writeFile(_chatPreferences, jsonEncode(preferences));
    });
  }

  Future<void> clearChat(String room, int through) => _serial(() async {
    final path = _roomPath(room);
    final history = await _read('$path/messages.json');
    final cursor = history['cursor'] as int? ?? 0;
    final seen = cursor > through ? cursor : through;
    // Keep only the delivery position so cleared messages cannot reappear.
    await _writeFile(
      '$path/messages.json',
      jsonEncode({'cursor': seen, 'messages': []}),
    );
    final directory = Directory(path);
    await for (final file in directory.list()) {
      if (file is File &&
          (file.path.endsWith('.media') ||
              file.path.endsWith('.media.pending'))) {
        await file.delete();
      }
    }
  });

  Future<Map<String, dynamic>> blocks() => _read('${root.path}/blocked.json');
  Future<void> saveBlocks(Map<String, dynamic> blocked) =>
      _write('${root.path}/blocked.json', blocked);

  File attachment(String room, String id) {
    if (!_id.hasMatch(id))
      throw const ApiException('The attachment is unavailable.');
    return File('${_roomPath(room)}/$id.media');
  }

  Future<void> copyAttachment(String room, String id, String path) async {
    final source = File(path);
    final length = await source.length();
    if (length < 1 || length > ApiClient.communityMediaLimit) {
      throw const ApiException('Choose an attachment smaller than 12 MB.');
    }
    final file = attachment(room, id);
    await _serial(() async {
      await file.parent.create(recursive: true);
      final temporary = await source.copy('${file.path}.pending');
      await temporary.rename(file.path);
    });
  }

  Future<void> storeAttachment(String room, String id, Uint8List bytes) {
    final file = attachment(room, id);
    return _serial(() async {
      if (await file.exists()) return;
      await file.parent.create(recursive: true);
      final temporary = File('${file.path}.pending');
      await temporary.writeAsBytes(bytes, flush: true);
      await temporary.rename(file.path);
    });
  }

  Future<void> removeAttachment(String room, String id) {
    final file = attachment(room, id);
    return _serial(() async {
      if (await file.exists()) await file.delete();
    });
  }
}
