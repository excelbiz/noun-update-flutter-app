import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';

import '../../core/api_client.dart';
import '../../core/appearance.dart';
import '../../widgets/native_ui.dart';
import 'community_vault.dart';
import 'community_text.dart';
import 'room_rank_badge.dart';

enum _VoiceFinish { discard, send, preview }

String _voiceTime(Duration duration) =>
    '${duration.inMinutes}:${(duration.inSeconds % 60).toString().padLeft(2, '0')}';

class GroupConversation extends StatefulWidget {
  const GroupConversation({
    super.key,
    required this.api,
    required this.vault,
    required this.room,
  });
  final ApiClient api;
  final CommunityVault vault;
  final Map<String, dynamic> room;

  @override
  State<GroupConversation> createState() => _GroupConversationState();
}

class _GroupConversationState extends State<GroupConversation>
    with WidgetsBindingObserver {
  final _composer = TextEditingController();
  final _input = FocusNode();
  final _search = TextEditingController();
  bool _searching = false;
  final _imagePicker = ImagePicker();
  final _downloading = <String>{};
  final _failedDownloads = <String>{};
  final _sending = <String>{};
  List<Map<String, dynamic>> _messages = [];
  Set<String> _blocked = {};
  Timer? _poll;
  StreamSubscription<List<ConnectivityResult>>? _connection;
  DateTime? _retryAfter;
  bool _flushing = false;
  Timer? _voiceTick;
  final _voiceWatch = Stopwatch();
  final _voiceMeter = ValueNotifier((Duration.zero, 0));
  final _activeVoice = ValueNotifier<String?>(null);
  bool _voicePreparing = false;
  bool _voiceFinishing = false;
  bool _voicePaused = false;
  bool _voiceLocked = false;
  bool _stopBeforeStart = false;
  bool _changingPause = false;
  bool get _voiceBusy => _voicePreparing || _recording || _voiceFinishing;
  bool get _canRecord => _canWrite && !_clearing && !_picking && _sending.isEmpty &&
      (!_direct || _roomDetails['state'] == 'accepted');
  late final int _session;
  String? _stagedVoice;
  int _cursor = 0;
  bool _active = true;
  bool _loaded = false;
  bool _fetching = false;
  bool _picking = false;
  bool _recording = false;
  Object? _error;
  Map<String, dynamic>? _reply;
  late Map<String, dynamic> _roomDetails = widget.room;
  bool _pinned = false;
  bool _updatingChat = false;
  bool _clearing = false;

  Map? _myRoomRank;
  List<Map<String,dynamic>> _roomMembers=[];
  List<dynamic> _roomLevels=[];
  DateTime? _roomPresenceSent,_roomPresenceReceived;
  bool get _updateRoom=>_room=='general';
  bool get _presenceFresh=>_roomPresenceReceived!=null&&DateTime.now().difference(_roomPresenceReceived!)<const Duration(seconds:90);

  bool get _archive => widget.room['local_only'] == true;
  bool get _direct => _roomDetails['kind'] == 'direct';
  late bool _posting=_room!='general';
  bool _permissionChecked=false;
  bool get _canWrite => _posting &&
      !_archive &&
      (!_direct ||
          _roomDetails['state'] == 'accepted' ||
          (_roomDetails['state'] == 'pending' &&
              _roomDetails['incoming'] != true &&
              _roomDetails['intro_sent'] != true &&
              !_messages.any((row) => row['mine'] == true)));

  String get _room => widget.room['id'] as String;
  String get _route => '/community/rooms/$_room';
  bool get _current => mounted && _session == widget.api.sessionGeneration;

  @override
  void initState() {
    super.initState();
    _session = widget.api.sessionGeneration;
    final initial=widget.room['update_room'];
    if(initial is Map){
      _myRoomRank=initial['my_rank'] is Map?initial['my_rank'] as Map:null;
      _roomLevels=initial['levels'] is List?initial['levels'] as List:[];
    }
    WidgetsBinding.instance.addObserver(this);
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      final cache = await widget.vault.room(_room);
      final blocks = await widget.vault.blocks();
      final chats = await widget.vault.chats();
      if (!_current) return;
      setState(() {
        _messages = records(cache['messages']);
        _cursor = cache['cursor'] as int? ?? 0;
        _blocked = blocks.keys.toSet();
        _pinned = (chats[_room] as Map?)?['pinned'] == true;
        _loaded = true;
      });
    } catch (error) {
      if (!_current) return;
      setState(() {
        _error = error;
        _loaded = true;
      });
    }
    if (!_current) return;
    unawaited(_refresh());
    _poll = Timer.periodic(
      const Duration(seconds: 7),
      (_) { if (!Appearance.instance.dataSaver) unawaited(_refresh()); },
    );
    _connection = Connectivity().onConnectivityChanged.listen((connection) {
      if (connection.any((value) => value != ConnectivityResult.none)) unawaited(_refresh(force: true));
    }, onError: (Object _) {});
  }

  Future<void> _save() =>
      widget.vault.saveRoom(_room, {'cursor': _cursor, 'messages': _messages});

  Future<void> _refresh({bool force = false}) async {
    if (!_current ||
        !_active ||
        _archive ||
        _clearing ||
        _fetching ||
        ModalRoute.of(context)?.isCurrent != true)
      return;
    if (!force && _retryAfter?.isAfter(DateTime.now()) == true) return;
    _fetching = true;
    final since = _cursor;
    try {
      // Heartbeat piggybacks on a normal delta poll, at most once per 21 seconds.
      final announce=_updateRoom&&(_roomPresenceSent==null||DateTime.now().difference(_roomPresenceSent!)>=const Duration(seconds:21));
      if(announce)_roomPresenceSent=DateTime.now();
      final data = unpack(
        await widget.api.getJson('$_route/messages?after=$_cursor${announce?'&room_presence=1':''}'),
      );
      if(_current)setState((){_permissionChecked=true;if(data['posting_enabled'] is bool)_posting=data['posting_enabled']==true;});
      if (!_current || _clearing) return;
      _retryAfter = null;
      final removed = (data['removed'] as List? ?? [])
          .whereType<String>()
          .toSet();
      final incoming = records(data['items'])
          .where((row) => row['removed'] != true)
          .toList();
      for (final row in incoming) {
        if (row['mine'] == true) await _keepOwnAttachment(row);
      }
      for (final id in removed) {
        await widget.vault.removeAttachment(_room, id);
      }
      if (!_current) return;
      final byId = <String, Map<String, dynamic>>{
        for (final item in _messages)
          item['id'] as String: removed.contains(item['id'])
              ? {
                  'id': item['id'],
                  'sequence': item['sequence'],
                  'removed': true,
                }
              : item,
      };
      for (final update in records(data['reaction_updates'])) {
        final id = update['id'];
        if (byId.containsKey(id)) {
          byId[id as String] = {...byId[id]!, 'my_reaction': update['my_reaction'],
            'reaction_counts': update['reaction_counts'],
            if(update['rank'] is Map) 'rank':update['rank']};
        }
      }
      for (final row in incoming) {
        if (row['mine'] == true) byId.remove('local-${row['client_id']}');
        byId[row['id'] as String] = row;
      }
      final merge = byId.values.toList()
        ..sort((a, b) => _position(b).compareTo(_position(a)));
      final next = data['cursor'] as int? ?? _cursor;
      setState(() {
        if(_updateRoom){
          if(data['room_rank'] is Map)_myRoomRank=data['room_rank'] as Map;
          if(data['room_levels'] is List)_roomLevels=data['room_levels'] as List;
          if(data['room_members'] is List){
            _roomMembers=records(data['room_members']);
            _roomPresenceReceived=DateTime.now();
          }
        }
        _messages = merge;
        _cursor = next;
        if (data['direct'] is Map)
          _roomDetails = Map<String, dynamic>.from(data['direct'] as Map);
        _error = null;
      });
      if (incoming.isNotEmpty || removed.isNotEmpty || next != since || (_updateRoom&&announce))
        await _save();
      if (next > since) await widget.vault.rememberChat(_room, {'seen': next});
      if (data['has_more'] == true) {
        unawaited(
          Future<void>.delayed(const Duration(milliseconds: 120), _refresh),
        );
      } else {
        unawaited(_flushPending());
      }
      unawaited(_prefetch());
    } on ApiException catch (error) {
      if (error.code == 'NETWORK_UNAVAILABLE' || (error.statusCode ?? 0) >= 500) {
        _retryAfter = DateTime.now().add(const Duration(seconds: 30));
      }
      if (_current) setState(() { _error = error; if(error.code=='COMMUNITY_ROOM'||error.code=='POSTING_PAUSED'){_posting=false;_permissionChecked=true;} });
    } catch (_) {
      if (_current)
        setState(
          () => _error = const ApiException(
            'Could not refresh this group. Your saved chats are available.',
          ),
        );
    } finally {
      _fetching = false;
    }
  }

  Future<void> _flushPending() async {
    final canDeliver = _canWrite || !_archive && _direct && _roomDetails['state']=='pending' &&
      _roomDetails['incoming']!=true && _roomDetails['intro_sent']!=true;
    if (_flushing || !_current || !canDeliver || _sending.isNotEmpty) return;
    _flushing = true;
    try {
      final pending = _messages.reversed.where((row) => row['pending'] == true && row['rejected'] != true).take(3).toList();
      for (final row in pending) {
        if (!_current || !_active || ModalRoute.of(context)?.isCurrent != true) return;
        if (!await _send(row, quiet: true)) return;
      }
    } finally { _flushing = false; }
  }

  int _position(Map<String, dynamic> message) =>
      message['sequence'] as int? ?? 0;

  Future<void> _keepOwnAttachment(Map<String, dynamic> message) async {
    if (message['attachment'] is! Map) return;
    final source = widget.vault.attachment(
      _room,
      message['client_id'] as String,
    );
    final destination = widget.vault.attachment(_room, message['id'] as String);
    if (await source.exists() && !await destination.exists()) {
      try {
        await source.rename(destination.path);
      } on FileSystemException {
        if (!await destination.exists()) rethrow;
      }
    }
  }

  Future<void> _sendNew({String kind = 'text', String? path}) async {
    if (!_current || !_canWrite || _clearing || _sending.isNotEmpty) return;
    final caption = _composer.text.trim();
    if (caption.isEmpty && path == null) return;
    final id = CommunityVault.requestId();
    try {
      if (path != null) await widget.vault.copyAttachment(_room, id, path);
      if (!_current) return;
      final now = DateTime.now();
      final reply = _reply;
      final queued = <String, dynamic>{
        'id': 'local-$id',
        'client_id': id,
        'sequence': now.microsecondsSinceEpoch,
        'time': now.millisecondsSinceEpoch ~/ 1000,
        'kind': kind,
        'text': caption,
        'mine': true,
        'pending': true,
        if (reply != null) 'reply': reply,
      };
      setState(() {
        _messages.insert(0, queued);
        _composer.clear();
        _reply = null;
      });
      await _save();
      await _send(queued);
    } catch (error) {
      if (_current) nuMessage(context, error);
    }
  }

  Future<bool> _send(Map<String, dynamic> queued, {bool quiet = false}) async {
    final id = queued['client_id'] as String;
    if (!_current || _sending.contains(id)) return false;
    setState(() => _sending.add(id));
    try {
      final kind = queued['kind'] as String;
      final text = queued['text'] as String;
      final media = kind == 'text'
          ? null
          : await widget.vault.attachment(_room, id).readAsBytes();
      if (!_current) return false;
      final response = media == null
          ? await widget.api.postJson('$_route/messages', {
              'request_id': id,
              'kind': kind,
              'text': text,
              if (queued['reply'] != null) 'reply': queued['reply'],
            })
          : await widget.api.sendCommunityAttachment(
              _room,
              id,
              kind,
              text,
              media,
              reply: queued['reply'] as Map<String, dynamic>?,
            );
      if (!_current) return false;
      final message = unpack(response);
      await _keepOwnAttachment(message);
      if (!_current) return false;
      setState(() {
        _messages.removeWhere(
          (row) => row['id'] == queued['id'] || row['id'] == message['id'],
        );
        if (message['removed'] != true) _messages.add(message);
        _messages.sort((a, b) => _position(b).compareTo(_position(a)));
      });
      await _save();
      unawaited(_refresh());
      return true;
    } catch (error) {
      if (_current) {
        if (error is ApiException && error.statusCode == 422) {
          // A rejected message can be edited or discarded on this device.
          setState(() => queued['rejected'] = true);
          await _save();
        }
        if (!quiet && _current) {
          nuMessage(context, error is ApiException && error.code == 'NETWORK_UNAVAILABLE'
            ? 'Message queued. It will send when this chat reconnects.' : error);
        }
      }
      return false;
    } finally {
      if (_current) setState(() => _sending.remove(id));
    }
  }

  String _attachmentId(Map<String, dynamic> item) =>
      item[item['pending'] == true ? 'client_id' : 'id'] as String;

  Future<void> _prefetch() async {
    if (!_current ||
        !_active ||
        _clearing ||
        _downloading.isNotEmpty ||
        Appearance.instance.dataSaver)
      return;
    final next = _messages
        .where(
          (item) =>
              item['attachment'] is Map &&
              !_blocked.contains(item['sender_id']) &&
              !_failedDownloads.contains(item['id']) &&
              !widget.vault.attachment(_room, _attachmentId(item)).existsSync(),
        )
        .firstOrNull;
    if (next != null) await _saveMedia(next, open: false);
  }

  Future<void> _saveMedia(
    Map<String, dynamic> item, {
    required bool open,
  }) async {
    final id = _attachmentId(item);
    final file = widget.vault.attachment(_room, id);
    if (_downloading.contains(id)) return;
    try {
      if (!await file.exists()) {
        if (!_current || item['pending'] == true) return;
        setState(() => _downloading.add(id));
        final bytes = await widget.api.getCommunityAttachment(_room, id);
        if (!_current) return;
        await widget.vault.storeAttachment(_room, id, bytes);
      }
      if (_current && open) {
        await pushNu(
          context,
          CommunityMediaViewer(file: file, kind: item['kind'] as String),
        );
      }
    } catch (error) {
      _failedDownloads.add(id);
      if (_current && open) nuMessage(context, error);
    } finally {
      if (_current) setState(() => _downloading.remove(id));
    }
  }

  Future<void> _pick() async {
    if (_picking || _voiceBusy || _stagedVoice != null || _sending.isNotEmpty) return;
    final kind = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final option in [
              ('image', 'Photo', Icons.image_outlined),
              ('video', 'Video', Icons.movie_outlined),
              if (Platform.isAndroid)
                ('audio', 'Audio file', Icons.audio_file_outlined),
            ])
              ListTile(
                leading: Icon(option.$3),
                title: Text(option.$2),
                onTap: () => Navigator.pop(context, option.$1),
              ),
          ],
        ),
      ),
    );
    if (kind == null || !_current) return;
    setState(() => _picking = true);
    String? temporary;
    try {
      final String? path;
      if (kind == 'audio') {
        temporary = await communityMedia.invokeMethod<String>('pickAudio');
        path = temporary;
      } else if (kind == 'video') {
        path = (await _imagePicker.pickVideo(source: ImageSource.gallery))
            ?.path;
      } else {
        path = (await _imagePicker.pickImage(
          source: ImageSource.gallery,
          maxWidth: 2048,
          maxHeight: 2048,
          imageQuality: 85,
        ))?.path;
      }
      if (path != null && _current) await _sendNew(kind: kind, path: path);
    } catch (error) {
      if (_current) nuMessage(context, error);
    } finally {
      if (temporary != null) await _discardFile(temporary);
      if (_current) setState(() => _picking = false);
    }
  }

  Future<void> _startVoice({required bool handsFree}) async {
    if (!_current || !_canRecord || _voiceBusy || _stagedVoice != null) return;
    _input.unfocus();
    _activeVoice.value = null;
    setState(() {
      _voicePreparing = true;
      _voiceLocked = handsFree;
      _stopBeforeStart = false;
    });
    try {
      final allowed = await communityMedia.invokeMethod<bool>('microphonePermission') == true;
      if (!_current) return;
      if (_stopBeforeStart) {
        if (allowed && _active) nuMessage(context, 'Hold the microphone again to record.');
        return;
      }
      if (!allowed) {
        nuMessage(context, 'Allow microphone access to record a voice note.');
        return;
      }
      final started = await communityMedia.invokeMethod<bool>('startVoice') == true;
      if (!_current || _stopBeforeStart || !_active) {
        if (started) await communityMedia.invokeMethod<void>('cancelVoice');
        return;
      }
      if (!started) {
        nuMessage(context, 'Could not start the microphone. Try again.');
        return;
      }
      _voiceWatch..reset()..start();
      _voiceMeter.value = (Duration.zero, 0);
      setState(() {
        _recording = true;
        _voicePaused = false;
      });
      if (Appearance.instance.hapticFeedback && !Appearance.instance.performanceMode) unawaited(HapticFeedback.lightImpact());
      _voiceTick = Timer.periodic(const Duration(milliseconds: 200), _updateVoiceMeter);
    } catch (_) {
      if (_current && !_stopBeforeStart) {
        nuMessage(context, 'Could not start recording. Check microphone access and try again.');
      }
    } finally {
      if (_current) setState(() => _voicePreparing = false);
    }
  }

  Future<void> _updateVoiceMeter(Timer timer) async {
    if (!_current || !_recording || _voicePaused) return;
    final elapsed = _voiceWatch.elapsed;
    if (elapsed >= const Duration(minutes: 2)) {
      await _finishVoice(_VoiceFinish.preview);
      return;
    }
    try {
      final amplitude = await communityMedia.invokeMethod<int>('voiceLevel');
      if (_current && timer.isActive && !_voicePaused) _voiceMeter.value = (elapsed, amplitude ?? 0);
    } catch (_) {
      if (_current && timer.isActive) _voiceMeter.value = (elapsed, 0);
    }
  }

  void _moveVoiceHold(LongPressMoveUpdateDetails details) {
    if (_voiceLocked || !(_recording || _voicePreparing) || _stopBeforeStart) return;
    final offset = details.offsetFromOrigin;
    if (offset.dx <= -70 && -offset.dx >= -offset.dy) {
      unawaited(_finishVoice(_VoiceFinish.discard));
      if (Appearance.instance.hapticFeedback && !Appearance.instance.performanceMode) unawaited(HapticFeedback.selectionClick());
    } else if (offset.dy <= -62) {
      setState(() => _voiceLocked = true);
      if (Appearance.instance.hapticFeedback && !Appearance.instance.performanceMode) unawaited(HapticFeedback.selectionClick());
    }
  }

  Future<void> _pauseVoice() async {
    if (!_recording || !_voiceLocked || _changingPause) return;
    _changingPause = true;
    try {
      final pause = !_voicePaused;
      final ok = await communityMedia.invokeMethod<bool>(pause ? 'pauseVoice' : 'resumeVoice');
      if (!_current || !_recording) return;
      if (ok != true) {
        nuMessage(context, 'Pause is unavailable on this device. You can stop and preview the note.');
        return;
      }
      if (pause) {
        _voiceWatch.stop();
      } else {
        _voiceWatch.start();
      }
      setState(() => _voicePaused = pause);
    } catch (_) {
      if (_current) nuMessage(context, 'The recording control is unavailable. Try stopping the note.');
    } finally {
      _changingPause = false;
    }
  }

  Future<void> _finishVoice(_VoiceFinish finish, {bool silent = false}) async {
    if (_voicePreparing && !_recording) {
      _stopBeforeStart = true;
      return;
    }
    if (!_recording || _voiceFinishing) return;
    _voiceTick?.cancel();
    _voiceWatch.stop();
    setState(() {
      _recording = false;
      _voiceFinishing = true;
    });
    try {
      if (finish == _VoiceFinish.discard) {
        await communityMedia.invokeMethod<void>('cancelVoice');
        return;
      }
      final path = await communityMedia.invokeMethod<String>('stopVoice');
      if (path == null) {
        if (_current && !silent) nuMessage(context, 'Hold a little longer to record a voice note.');
      } else if (!_current || !_active || !_canWrite) {
        await _discardFile(path);
      } else if (finish == _VoiceFinish.send) {
        try {
          await _sendNew(kind: 'voice', path: path);
        } finally {
          await _discardFile(path);
        }
      } else {
        setState(() => _stagedVoice = path);
      }
    } catch (_) {
      if (_current && !silent) nuMessage(context, 'Could not save that voice note. Try recording again.');
    } finally {
      if (_current) setState(() => _voiceFinishing = false);
    }
  }

  void _tapMicrophone() {
    if (_recording && _voiceLocked) {
      unawaited(_finishVoice(_VoiceFinish.preview));
    } else if (!_voiceBusy) {
      unawaited(_startVoice(handsFree: true));
    }
  }

  Future<void> _confirmVoice({required bool send}) async {
    final path = _stagedVoice;
    if (path == null || !_current) return;
    setState(() => _stagedVoice = null);
    try {
      if (send) await _sendNew(kind: 'voice', path: path);
    } finally {
      await _discardFile(path);
    }
  }

  static Future<void> _discardFile(String path) async {
    try {
      await File(path).delete();
    } on FileSystemException {
      // The OS can already have reclaimed a recording in its cache.
    }
  }

  void _startReply(Map<String, dynamic> row) {
    final trusted = row['quote'];
    final text = (row['text'] as String? ?? '').trim();
    setState(
      () => _reply = trusted is Map
          ? Map<String, dynamic>.from(trusted)
          : {
              'id': row['id'],
              'sender': row['sender'],
              'excerpt': text.isEmpty ? 'Attachment' : text,
            },
    );
    _input.requestFocus();
  }

  Future<void> _editFailedMessage(Map<String, dynamic> row) async {
    if (!_current || _sending.isNotEmpty) return;
    if (_composer.text.trim().isNotEmpty) {
      nuMessage(
        context,
        'Finish or clear your current draft before editing this message.',
      );
      return;
    }
    if (row['kind'] != 'text')
      await widget.vault.removeAttachment(_room, row['client_id'] as String);
    if (!_current) return;
    setState(() {
      _messages.remove(row);
      _composer.text = row['text'] as String;
      _reply = row['reply'] as Map<String, dynamic>?;
    });
    await _save();
    if (_current) _input.requestFocus();
  }

  Future<void> _messageOptions(Map<String, dynamic> row) async {
    if (_archive || row['pending'] == true || row['removed'] == true) return;
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!_archive && row['pending'] != true)
                Wrap(
                  alignment: WrapAlignment.center,
                  children: [
                    for (final entry in const {'like':'👍','love':'❤️','support':'🤝','celebrate':'🎉','laugh':'😂','wow':'😮'}.entries)
                      IconButton(tooltip: entry.key, icon: Text(entry.value, style: const TextStyle(fontSize: 23)),
                        onPressed: () => Navigator.pop(context, 'react:' + (row['my_reaction'] == entry.key ? 'remove' : entry.key))),
                  ],
                ),
              if (_canWrite)
                ListTile(
                  leading: const Icon(Icons.reply_outlined),
                  title: const Text('Reply to message'),
                  onTap: () => Navigator.pop(context, 'reply'),
                ),
              if (!_direct && row['mine'] != true)
                ListTile(
                  leading: const Icon(Icons.chat_bubble_outline),
                  title: Text('Message ${row['sender']} privately'),
                  onTap: () => Navigator.pop(context, 'private'),
                ),
              if (row['mine'] != true)
                ListTile(
                  leading: const Icon(Icons.flag_outlined),
                  title: const Text('Report message'),
                  onTap: () => Navigator.pop(context, 'report'),
                ),
              if (row['mine'] != true)
                ListTile(
                  leading: const Icon(Icons.block),
                  title: Text('Block ${row['sender']}'),
                  onTap: () => Navigator.pop(context, 'block'),
                ),
            ],
          ),
        ),
      ),
    );
    if (!_current || action == null) return;
    try {
      if (action.startsWith('react:')) {
        final reaction = action.substring(6);
        final updated = unpack(await widget.api.postJson('$_route/react/${row['id']}', {
          'reaction': reaction == 'remove' ? null : reaction,
        }));
        if (_current) setState(() {
          _messages = _messages.map((m) => m['id'] == row['id']
            ? {...m, 'my_reaction': updated['my_reaction'], 'reaction_counts': updated['reaction_counts']} : m).toList();
        });
        return;
      }
      switch (action) {
        case 'reply':
          _startReply(row);
          break;
        case 'private':
          final direct = unpack(
            await widget.api.postJson('/community/inbox', {
              'room': _room,
              'message_id': row['id'],
            }),
          );
          if (_current) {
            await pushNu(
              context,
              GroupConversation(
                api: widget.api,
                vault: widget.vault,
                room: direct,
              ),
            );
          }
          break;
        case 'block':
          final id = '${row['sender_id']}';
          await widget.api.postJson('/community/blocks', {
            'student_id': id,
            'blocked': true,
          });
          final values = await widget.vault.blocks();
          values[id] = row['sender'];
          await widget.vault.saveBlocks(values);
          if (_current) {
            setState(() => _blocked = values.keys.toSet());
            unawaited(_refresh());
          }
          break;
        case 'report':
          final reason = await askCommunityReport(context);
          if (!_current || reason == null) return;
          await widget.api.postJson('$_route/report/${row['id']}', {
            'reason': reason,
          });
          if (_current)
            nuMessage(context, 'Report sent to the moderation team.');
          break;
      }
    } catch (error) {
      if (_current) nuMessage(context, error);
    }
  }

  Future<void> _setPinned() async {
    final next = !_pinned;
    try {
      await widget.vault.rememberChat(_room, {'pinned': next});
      if (_current) {
        setState(() => _pinned = next);
        nuMessage(
          context,
          next ? 'Pinned to the top of your chats.' : 'Chat unpinned.',
        );
      }
    } catch (error) {
      if (_current) nuMessage(context, error);
    }
  }

  Future<void> _clearChat() async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear chat on this device?'),
        content: const Text(
          'This removes saved messages, pending drafts and attachments from this device. Other students keep their copies. New messages can still arrive.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear chat'),
          ),
        ],
      ),
    );
    if (!_current || accepted != true) return;
    if (_fetching || _sending.isNotEmpty || _downloading.isNotEmpty) {
      nuMessage(
        context,
        'Wait for the current message or attachment to finish and try again.',
      );
      return;
    }
    setState(() => _clearing = true);
    try {
      await widget.vault.clearChat(_room, _cursor);
      if (!_current) return;
      setState(() {
        _messages.clear();
        _composer.clear();
        _reply = null;
        _failedDownloads.clear();
      });
    } catch (error) {
      if (_current) nuMessage(context, error);
    } finally {
      if (_current) setState(() => _clearing = false);
    }
  }

  Future<void> _decide(String decision) async {
    if (_updatingChat) return;
    setState(() => _updatingChat = true);
    try {
      final room = unpack(
        await widget.api.postJson('$_route/decision', {'decision': decision}),
      );
      if (_current) setState(() => _roomDetails = room);
    } catch (error) {
      if (_current) nuMessage(context, error);
    } finally {
      if (_current) setState(() => _updatingChat = false);
    }
  }

  Widget _requestBanner() {
    final state = _roomDetails['state'];
    if (!_direct || state == 'accepted') return const SizedBox.shrink();
    final pending = state == 'pending';
    final incoming = _roomDetails['incoming'] == true;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      child: NuPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              pending
                  ? incoming
                        ? 'Accept this private chat to reply.'
                        : 'Send an introduction. The student can accept or decline your request.'
                  : state == 'declined'
                  ? 'This chat request was declined.'
                  : 'Messaging is unavailable for this conversation.',
            ),
            if (pending && incoming)
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  FilledButton(
                    onPressed: _updatingChat ? null : () => _decide('accept'),
                    child: const Text('Accept chat'),
                  ),
                  TextButton(
                    onPressed: _updatingChat ? null : () => _decide('decline'),
                    child: const Text('Decline'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _attachment(Map<String, dynamic> row) {
    final kind = row['kind'];
    final id = _attachmentId(row);
    final file = widget.vault.attachment(_room, id);
    final exists = file.existsSync();
    if (exists && (kind == 'voice' || kind == 'audio')) {
      return _InlineAudio(key: ValueKey(id), file: file, active: _activeVoice);
    }
    final label = switch (kind) {
      'image' => 'Photo',
      'video' => 'Video',
      'voice' => 'Voice note',
      _ => 'Audio',
    };
    if (kind == 'image' && exists) {
      return Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 4),
        child: InkWell(
          onTap: () => _saveMedia(row, open: true),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: Image.file(
              file,
              width: 185,
              height: 126,
              cacheWidth: 380,
              fit: BoxFit.cover,
              semanticLabel: 'Open photo',
              errorBuilder: (_, _, _) =>
                  const Text('Photo preview unavailable'),
            ),
          ),
        ),
      );
    }
    final icon = switch (kind) {
      'image' => Icons.image_outlined,
      'video' => Icons.play_circle_outline,
      _ => Icons.graphic_eq_rounded,
    };
    return TextButton.icon(
      onPressed: _downloading.contains(id)
          ? null
          : () => _saveMedia(row, open: true),
      icon: Icon(icon),
      label: Text(
        _downloading.contains(id)
            ? 'Saving $label…'
            : exists
            ? 'Open $label'
            : 'Save $label',
      ),
    );
  }

  Widget _bubble(Map<String, dynamic> row) {
    if (row['removed'] == true) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 6),
        child: Center(child: Text('Message removed by moderation.')),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    final mine = row['mine'] == true;
    final now = DateTime.fromMillisecondsSinceEpoch(
      (row['time'] as int) * 1000,
    );
    final time = MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(now));
    final id = row['client_id'] as String;
    final bubble = Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * .78,
        ),
        child: Card(
          margin: const EdgeInsets.only(bottom: 7),
          color: mine ? scheme.primaryContainer : scheme.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(14),
              topRight: const Radius.circular(14),
              bottomLeft: Radius.circular(mine ? 14 : 4),
              bottomRight: Radius.circular(mine ? 4 : 14),
            ),
          ),
          child: InkWell(
            onLongPress: () => _messageOptions(row),
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(11, 8, 11, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if(_updateRoom)
                    Wrap(spacing:7,runSpacing:4,crossAxisAlignment:WrapCrossAlignment.center,children:[
                      Text(mine?'You':'${row['sender']}',style:TextStyle(fontWeight:FontWeight.w800,color:scheme.primary)),
                      RoomRankBadge(rank:row['rank'] is Map?row['rank'] as Map:mine?_myRoomRank:null,compact:true),
                    ])
                  else if (!mine)
                    Text(
                      '${row['sender']}',
                      style: TextStyle(
                        color: scheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  if (row['reply'] is Map)
                    _quoted(Map<String, dynamic>.from(row['reply'] as Map)),
                  if (row['kind'] != 'text') _attachment(row),
                  if ('${row['text']}'.isNotEmpty)
                    CommunityText(
                      '${row['text']}',
                      style: TextStyle(
                        color: mine
                            ? scheme.onPrimaryContainer
                            : scheme.onSurface,
                        height: 1.35,
                      ),
                    ),

                  if (row['reaction_counts'] is Map && (row['reaction_counts'] as Map).isNotEmpty)
                    Wrap(spacing: 6, children: [
                      for (final entry in (row['reaction_counts'] as Map).entries)
                        Text('${entry.key} ${entry.value}', style: Theme.of(context).textTheme.labelSmall),
                    ]),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          time,
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ),
                      if (row['pending'] == true)
                        _sending.contains(id)
                            ? const Padding(
                                padding: EdgeInsets.only(left: 8),
                                child: Icon(Icons.schedule_rounded, size: 14),
                              )
                            : TextButton(
                                onPressed: () => row['rejected'] == true
                                    ? _editFailedMessage(row)
                                    : _send(row),
                                child: Text(
                                  row['rejected'] == true
                                      ? 'Edit message'
                                      : 'Retry',
                                ),
                              ),
                    ],
                  ),
                  if (row['pending'] != true && !_archive)
                    Wrap(
                      spacing: 2,
                      children: [
                        if (_canWrite)
                          TextButton.icon(
                            icon: const Icon(Icons.reply_outlined),
                            onPressed: () => _startReply(row),
                            label: const Text('Reply'),
                          ),
                        if (!mine)
                          IconButton(
                            tooltip: 'More options for ${row['sender']}',
                            onPressed: () => _messageOptions(row),
                            icon: const Icon(Icons.more_horiz),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (!_canWrite || row['pending'] == true) return bubble;
    return Dismissible(
      key: ValueKey('reply-$id'),
      direction: DismissDirection.startToEnd,
      dismissThresholds: const {DismissDirection.startToEnd: .22},
      confirmDismiss: (_) async {
        if (Appearance.instance.hapticFeedback && !Appearance.instance.performanceMode) unawaited(HapticFeedback.selectionClick());
        _startReply(row);
        return false;
      },
      background: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Icon(Icons.reply_rounded, color: scheme.primary),
      ),
      child: bubble,
    );
  }

  Widget _quoted(Map<String, dynamic> quote) => Container(
    padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
    margin: const EdgeInsets.only(bottom: 5),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface.withValues(alpha: .62),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Reply to ${quote['sender'] ?? 'message'}',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        Text(
          '${quote['excerpt'] ?? ''}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    ),
  );

  Widget _buildComposer() {
    final colors = Theme.of(context).colorScheme;
    final mediaAllowed = !_direct || _roomDetails['state'] == 'accepted';
    final voiceAvailable = _canRecord && _stagedVoice == null;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 5, 12, 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_reply case final quote?)
              Row(
                children: [
                  Expanded(child: _quoted(quote)),
                  IconButton(
                    tooltip: 'Cancel reply',
                    onPressed: () => setState(() => _reply = null),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            if (_voiceBusy)
              _recordingPanel()
            else if (_stagedVoice case final path?)
              Card(
                elevation: 0,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                      child: Text('Preview voice note', style: Theme.of(context).textTheme.titleSmall),
                    ),
                    _InlineAudio(key: ValueKey(path), file: File(path), active: _activeVoice),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        IconButton(
                          tooltip: 'Discard voice note',
                          onPressed: () => _confirmVoice(send: false),
                          icon: const Icon(Icons.delete_outline_rounded),
                        ),
                        IconButton.filled(
                          tooltip: 'Send voice note',
                          onPressed: _canRecord ? () => _confirmVoice(send: true) : null,
                          icon: const Icon(Icons.send_rounded),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ),
                    const SizedBox(height: 4),
                  ],
                ),
              )
            else
              TextField(
                controller: _composer,
                focusNode: _input,
                textCapitalization: TextCapitalization.sentences,
                minLines: 1,
                maxLines: 3,
                maxLength: 1500,
                decoration: const InputDecoration(labelText: 'Write a message', counterText: ''),
              ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (mediaAllowed)
                  IconButton(
                    tooltip: 'Attach media',
                    onPressed: _picking || _clearing || _voiceBusy || _stagedVoice != null ? null : _pick,
                    icon: const Icon(Icons.attach_file_rounded),
                  ),
                if (mediaAllowed && Platform.isAndroid)
                  Tooltip(
                    key: const ValueKey('community-microphone'),
                    message: 'Hold to record or tap for hands-free',
                    triggerMode: TooltipTriggerMode.manual,
                    child: Semantics(
                      label: _recording && _voiceLocked ? 'Stop and preview voice note' : 'Record voice note',
                      button: true,
                      enabled: voiceAvailable,
                      onTap: voiceAvailable ? _tapMicrophone : null,
                      child: GestureDetector(
                        excludeFromSemantics: true,
                        behavior: HitTestBehavior.opaque,
                        onTap: voiceAvailable ? _tapMicrophone : null,
                        onLongPressStart: voiceAvailable ? (_) => unawaited(_startVoice(handsFree: false)) : null,
                        onLongPressMoveUpdate: voiceAvailable ? _moveVoiceHold : null,
                        onLongPressEnd: voiceAvailable ? (_) {
                          if (!_voiceLocked) unawaited(_finishVoice(_VoiceFinish.send));
                        } : null,
                        onLongPressCancel: voiceAvailable ? () {
                          if (!_voiceLocked) unawaited(_finishVoice(_VoiceFinish.discard));
                        } : null,
                        child: SizedBox.square(
                          dimension: 48,
                          child: Center(
                            child: Icon(
                              _recording && _voiceLocked ? Icons.stop_circle_outlined : Icons.mic_none_rounded,
                              color: _recording ? colors.error : voiceAvailable ? colors.primary : colors.outline,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                IconButton.filled(
                  tooltip: 'Send message',
                  onPressed: !_voiceBusy && _stagedVoice == null && _sending.isEmpty && !_clearing
                      ? _sendNew
                      : null,
                  icon: const Icon(Icons.send_rounded),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _recordingPanel() {
    if (!_recording) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Text(_voicePreparing ? 'Starting microphone…' : 'Preparing voice note…'),
      );
    }
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Icon(_voiceLocked ? Icons.lock_outline_rounded : Icons.mic_rounded, size: 19, color: colors.error),
            ValueListenableBuilder(
              valueListenable: _voiceMeter,
              builder: (context, meter, _) => Text(
                '${_voicePaused ? 'Paused' : 'Recording'} ${_voiceTime(meter.$1)}',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            ValueListenableBuilder(
              valueListenable: _voiceMeter,
              builder: (context, meter, _) => SizedBox(
                width: 46,
                height: 18,
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FractionallySizedBox(
                    widthFactor: (meter.$2 / 14000).clamp(.05, 1.0).toDouble(),
                    child: Container(height: 4, decoration: BoxDecoration(color: colors.error, borderRadius: BorderRadius.circular(4))),
                  ),
                ),
              ),
            ),
          ],
        ),
        if (_voiceLocked)
          Wrap(
            children: [
              IconButton(
                tooltip: _voicePaused ? 'Resume recording' : 'Pause recording',
                onPressed: _pauseVoice,
                icon: Icon(_voicePaused ? Icons.play_arrow_rounded : Icons.pause_rounded),
              ),
              IconButton(
                tooltip: 'Stop and preview',
                onPressed: () => _finishVoice(_VoiceFinish.preview),
                icon: const Icon(Icons.stop_circle_outlined),
              ),
              IconButton(
                tooltip: 'Discard recording',
                onPressed: () => _finishVoice(_VoiceFinish.discard),
                icon: const Icon(Icons.delete_outline_rounded),
              ),
            ],
          )
        else
          const Text('Release to send · Slide left to cancel · Slide up to lock'),
      ],
    );
  }

  void _showRoomRanks(){
    showModalBottomSheet<void>(context:context,isScrollControlled:true,builder:(context)=>SafeArea(child:SizedBox(
      height:MediaQuery.sizeOf(context).height*.72,
      child:Column(children:[
        const Padding(padding:EdgeInsets.all(16),child:NuTitle('Study Arena ranks',subtitle:'Earn rank XP in multiplayer course quizzes, not by sending messages.')),
        Expanded(child:ListView(children:[
          for(final (i,entry) in _roomLevels.indexed)
            if(entry is List&&entry.length>=2)ListTile(
              leading:CircleAvatar(child:Text('${i+1}')),
              title:RoomRankBadge(rank:{'stage':i+1,'name':entry[1]}),
              trailing:Text('${entry[0]} XP'),
            ),
        ])),
      ]),
    )));
  }
  void _showRoomMembers(){
    final members=_presenceFresh?_roomMembers.where((m)=>!_blocked.contains(m['id'])).toList():<Map<String,dynamic>>[];
    showModalBottomSheet<void>(context:context,isScrollControlled:true,builder:(context)=>SafeArea(child:SizedBox(
      height:MediaQuery.sizeOf(context).height*.66,
      child:Column(children:[
        const Padding(padding:EdgeInsets.all(16),child:NuTitle('Students in Update Room',subtitle:'Entering the room shares your recent activity here for up to 90 seconds. Up to 25 students shown.')),
        Expanded(child:members.isEmpty?const Center(child:Text('No recent participants to display.')):ListView.builder(
          itemCount:members.length,itemBuilder:(context,i){
            final item=members[i];
            return ListTile(leading:const CircleAvatar(child:Icon(Icons.person_outline)),
              title:Text('${item['name']}${item['me']==true?' (You)':''}',maxLines:1,overflow:TextOverflow.ellipsis),
              subtitle:RoomRankBadge(rank:item['rank'] is Map?item['rank'] as Map:null,compact:true));
          })),
      ]),
    )));
  }
  Widget _updateRoomHeader(){
    final scheme=Theme.of(context).colorScheme;
    final count=_roomMembers.where((m)=>!_blocked.contains(m['id'])).length;
    return Container(
      margin:const EdgeInsets.fromLTRB(12,8,12,2),padding:const EdgeInsets.symmetric(horizontal:10,vertical:6),
      decoration:BoxDecoration(color:scheme.surfaceContainerLow,border:Border.all(color:scheme.outlineVariant),borderRadius:BorderRadius.circular(14)),
      child:Wrap(spacing:8,runSpacing:3,crossAxisAlignment:WrapCrossAlignment.center,children:[
        if(_myRoomRank!=null)RoomRankBadge(rank:_myRoomRank,compact:true),
        TextButton.icon(onPressed:_presenceFresh?_showRoomMembers:null,icon:Icon(Icons.groups_rounded,size:18,color:_presenceFresh?scheme.primary:null),
          label:Text(_presenceFresh?'$count recently active':'Room members')),
        TextButton.icon(onPressed:_roomLevels.isEmpty?null:_showRoomRanks,icon:const Icon(Icons.leaderboard_outlined,size:18),label:const Text('Ranks')),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final visible = _messages
        .where(
          (row) =>
              !_blocked.contains(row['sender_id']) &&
              (query.isEmpty ||
                  '${row['sender'] ?? ''} ${row['text'] ?? ''}'
                      .toLowerCase()
                      .contains(query)),
        )
        .toList();
    final restricted =
        _error is ApiException &&
        const {401, 403}.contains((_error! as ApiException).statusCode);
    return NuPage(
      title: _updateRoom?'Update Room':'${_roomDetails['title']}',
      helpTopic: 'Community chat',
      actions: [
        PopupMenuButton<String>(
          tooltip: 'Chat options',
          enabled: !_voiceBusy && _stagedVoice == null,
          itemBuilder: (_) => [
            PopupMenuItem(
              value: 'pin',
              child: Text(_pinned ? 'Unpin chat' : 'Pin chat'),
            ),
            const PopupMenuItem(
              value: 'search',
              child: Text('Search saved messages'),
            ),
            const PopupMenuItem(
              value: 'refresh',
              child: Text('Refresh messages'),
            ),
            const PopupMenuItem(
              value: 'clear',
              child: Text('Clear chat on this device'),
            ),
          ],
          onSelected: (value) {
            if (value == 'search') setState(() => _searching = true);
            if (value == 'pin') unawaited(_setPinned());
            if (value == 'refresh') unawaited(_refresh());
            if (value == 'clear') unawaited(_clearChat());
          },
        ),
      ],
      child: !_current
          ? const Center(child: Text('Reopen Community for this account.'))
          : !_loaded
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                if (_archive)
                  const Padding(
                    padding: EdgeInsets.all(10),
                    child: Text('Saved chat on this device.'),
                  ),
                if(_updateRoom&&!_archive&&!_searching) _updateRoomHeader(),
                _requestBanner(),
                if (_searching)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
                    child: TextField(
                      controller: _search,
                      autofocus: true,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        labelText: 'Search saved messages',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: IconButton(
                          tooltip: 'Close message search',
                          onPressed: () => setState(() {
                            _search.clear();
                            _searching = false;
                          }),
                          icon: const Icon(Icons.close),
                        ),
                      ),
                    ),
                  ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 5, 12, 0),
                    child: Text(
                      '$_error',
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                Expanded(
                  child: visible.isEmpty
                      ? Center(
                          child: Text(
                            query.isEmpty
                                ? (_updateRoom?'Start the conversation. Welcome to Update Room!':'Messages will appear here.')
                                : 'No saved messages match your search.',
                          ),
                        )
                      : ListView.builder(
                          reverse: true,
                          padding: const EdgeInsets.fromLTRB(13, 12, 13, 8),
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          itemCount: visible.length,
                          itemBuilder: (context, i) => _bubble(visible[i]),
                        ),
                ),
                if(!_posting)SafeArea(child:Padding(padding:const EdgeInsets.all(8),child:Text(_permissionChecked?'Chat is temporarily paused by the administrator.':'Checking chat availability…'))),
                if (!restricted && _canWrite && !_searching) _buildComposer(),
              ],
            ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    if (_active) {
      unawaited(_refresh(force: true));
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      _activeVoice.value = null;
      if (_voiceBusy) unawaited(_finishVoice(_VoiceFinish.discard, silent: true));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    unawaited(_connection?.cancel());
    _voiceTick?.cancel();
    _voiceMeter.dispose();
    _activeVoice.dispose();
    _composer.dispose();
    _input.dispose();
    _search.dispose();
    if (_stagedVoice case final path?) unawaited(_discardFile(path));
    if (_recording)
      unawaited(
        communityMedia
            .invokeMethod<void>('cancelVoice')
            .catchError((Object _) {}),
      );
    super.dispose();
  }
}

class _InlineAudio extends StatefulWidget {
  const _InlineAudio({super.key, required this.file, required this.active});
  final File file;
  final ValueNotifier<String?> active;

  @override
  State<_InlineAudio> createState() => _InlineAudioState();
}

class _InlineAudioState extends State<_InlineAudio> {
  VideoPlayerController? _player;
  bool _starting = false;
  bool _failed = false;
  double _speed = 1;

  @override
  void initState() {
    super.initState();
    widget.active.addListener(_handleActive);
  }

  void _handleActive() {
    final player = _player;
    if (widget.active.value != widget.file.path && player?.value.isPlaying == true) {
      unawaited(player!.pause().catchError((Object _) {}));
    }
  }

  Future<void> _togglePlayback() async {
    if (_starting) return;
    var player = _player;
    if (player?.value.isPlaying == true) {
      await player!.pause();
      return;
    }
    widget.active.value = widget.file.path;
    setState(() {
      _starting = true;
      _failed = false;
    });
    try {
      if (player == null) {
        player = VideoPlayerController.file(widget.file);
        _player = player;
        await player.initialize();
      }
      if (!mounted || widget.active.value != widget.file.path) return;
      if (player.value.position >= player.value.duration) await player.seekTo(Duration.zero);
      if (!mounted || widget.active.value != widget.file.path) return;
      await player.play();
    } catch (_) {
      if (mounted) {
        _player = null;
        setState(() => _failed = true);
        await player?.dispose();
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _changeSpeed(VideoPlayerController player) async {
    final speed = _speed == 1 ? 1.5 : _speed == 1.5 ? 2.0 : 1.0;
    try {
      await player.setPlaybackSpeed(speed);
      if (mounted) setState(() => _speed = speed);
    } catch (_) {
      if (mounted) nuMessage(context, 'This device could not change the playback speed.');
    }
  }

  @override
  void dispose() {
    widget.active.removeListener(_handleActive);
    final player = _player;
    if (player != null) unawaited(player.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;
    if (player == null || _starting) {
      return TextButton.icon(
        onPressed: _starting ? null : _togglePlayback,
        icon: const Icon(Icons.play_circle_outline_rounded),
        label: Text(_starting ? 'Opening audio…' : _failed ? 'Retry audio' : 'Play audio'),
      );
    }
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: player,
      builder: (context, value, _) {
        final duration = value.duration.inMilliseconds.toDouble();
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: value.isPlaying ? 'Pause audio' : 'Play audio',
                  onPressed: _togglePlayback,
                  icon: Icon(value.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
                ),
                Expanded(
                  child: Slider(
                    value: value.position.inMilliseconds.toDouble().clamp(0.0, duration).toDouble(),
                    max: duration > 0 ? duration : 1.0,
                    onChanged: duration > 0 ? (ms) => player.seekTo(Duration(milliseconds: ms.round())) : null,
                    semanticFormatterCallback: (ms) => _voiceTime(Duration(milliseconds: ms.round())),
                  ),
                ),
              ],
            ),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 10),
                  child: Text('${_voiceTime(value.position)} / ${_voiceTime(value.duration)}',
                      style: Theme.of(context).textTheme.bodySmall),
                ),
                TextButton(
                  onPressed: () => _changeSpeed(player),
                  child: Text('${_speed == 1.5 ? '1.5' : _speed.round()}×'),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class CommunityMediaViewer extends StatefulWidget {
  const CommunityMediaViewer({required this.file, required this.kind});
  final File file;
  final String kind;
  @override
  State<CommunityMediaViewer> createState() => CommunityMediaViewerState();
}

class CommunityMediaViewerState extends State<CommunityMediaViewer> {
  VideoPlayerController? _controller;
  Future<void>? _ready;

  @override
  void initState() {
    super.initState();
    if (widget.kind != 'image') {
      final player = VideoPlayerController.file(widget.file);
      _controller = player;
      _ready = player.initialize();
    }
  }

  @override
  void dispose() {
    unawaited(_controller?.dispose() ?? Future<void>.value());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = _controller;
    return NuPage(
      title: widget.kind == 'image'
          ? 'Photo'
          : widget.kind == 'video'
          ? 'Video'
          : 'Audio',
      child: player == null
          ? Center(child: InteractiveViewer(child: Image.file(widget.file)))
          : FutureBuilder<void>(
              future: _ready,
              builder: (context, snapshot) {
                if (snapshot.hasError)
                  return const Center(
                    child: Text(
                      'This recording could not be played on this device.',
                    ),
                  );
                if (snapshot.connectionState != ConnectionState.done)
                  return const Center(child: CircularProgressIndicator());
                return ValueListenableBuilder<VideoPlayerValue>(
                  valueListenable: player,
                  builder: (context, value, _) => Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.kind == 'video')
                          AspectRatio(
                            aspectRatio: value.aspectRatio,
                            child: VideoPlayer(player),
                          )
                        else
                          const Icon(Icons.graphic_eq_rounded, size: 68),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: Slider(
                            value: value.position.inMilliseconds
                                .toDouble()
                                .clamp(
                                  0,
                                  value.duration.inMilliseconds.toDouble(),
                                )
                                .toDouble(),
                            max: value.duration.inMilliseconds.toDouble(),
                            onChanged: (position) => player.seekTo(
                              Duration(milliseconds: position.round()),
                            ),
                          ),
                        ),
                        FilledButton.icon(
                          onPressed: () =>
                              value.isPlaying ? player.pause() : player.play(),
                          icon: Icon(
                            value.isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                          ),
                          label: Text(value.isPlaying ? 'Pause' : 'Play'),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
