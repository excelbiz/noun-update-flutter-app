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
  static final _room = RegExp(r'^[a-z0-9-]{3,32}$');
  Future<void> _writes = Future<void>.value();

  static Future<CommunityVault> open(String accountId) async {
    if (!RegExp(r'^[1-9][0-9]{0,18}$').hasMatch(accountId)) {
      throw const ApiException('Sign in to open your local community history.');
    }
    final directory = Platform.isAndroid
        ? Directory((await communityMedia.invokeMethod<String>('storagePath'))!)
        : await getApplicationSupportDirectory();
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

  Future<void> _write(String path, Map<String, dynamic> data) async {
    final value = jsonEncode(data);
    final next = _writes.catchError((Object _) {}).then((_) async {
      final temporary = File('$path.pending');
      await temporary.parent.create(recursive: true);
      await temporary.writeAsString(value, flush: true);
      await temporary.rename(path);
    });
    _writes = next;
    await next;
  }

  Future<Map<String, dynamic>> directory() =>
      _read('${root.path}/directory.json');
  Future<void> saveDirectory(Map<String, dynamic> data) =>
      _write('${root.path}/directory.json', data);
  Future<Map<String, dynamic>> room(String room) =>
      _read('${_roomPath(room)}/messages.json');
  Future<void> saveRoom(String room, Map<String, dynamic> data) =>
      _write('${_roomPath(room)}/messages.json', data);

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
    await file.parent.create(recursive: true);
    final temporary = await source.copy('${file.path}.pending');
    await temporary.rename(file.path);
  }

  Future<void> storeAttachment(String room, String id, Uint8List bytes) async {
    final file = attachment(room, id);
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.pending');
    await temporary.writeAsBytes(bytes, flush: true);
    await temporary.rename(file.path);
  }

  Future<void> removeAttachment(String room, String id) async {
    final file = attachment(room, id);
    if (await file.exists()) await file.delete();
  }
}
