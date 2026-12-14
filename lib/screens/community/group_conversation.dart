import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';

import '../../core/api_client.dart';
import '../../core/appearance.dart';
import '../../widgets/native_ui.dart';
import 'community_vault.dart';
import 'community_text.dart';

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
  Timer? _voiceLimit;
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

  bool get _archive => widget.room['local_only'] == true;
  bool get _direct => _roomDetails['kind'] == 'direct';
  bool get _canWrite =>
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
      (_) => unawaited(_refresh()),
    );
  }

  Future<void> _save() =>
      widget.vault.saveRoom(_room, {'cursor': _cursor, 'messages': _messages});

  Future<void> _refresh() async {
    if (!_current ||
        !_active ||
        _archive ||
        _clearing ||
        _fetching ||
        ModalRoute.of(context)?.isCurrent != true)
      return;
    _fetching = true;
    final since = _cursor;
    try {
      final data = unpack(
        await widget.api.getJson('$_route/messages?after=$_cursor'),
      );
      if (!_current || _clearing) return;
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
      for (final row in incoming) {
        if (row['mine'] == true) byId.remove('local-${row['client_id']}');
        byId[row['id'] as String] = row;
      }
      final merge = byId.values.toList()
        ..sort((a, b) => _position(b).compareTo(_position(a)));
      final next = data['cursor'] as int? ?? _cursor;
      setState(() {
        _messages = merge;
        _cursor = next;
        if (data['direct'] is Map)
          _roomDetails = Map<String, dynamic>.from(data['direct'] as Map);
        _error = null;
      });
      if (incoming.isNotEmpty || removed.isNotEmpty || next != since)
        await _save();
      if (next > since) await widget.vault.rememberChat(_room, {'seen': next});
      if (data['has_more'] == true) {
        unawaited(
          Future<void>.delayed(const Duration(milliseconds: 120), _refresh),
        );
      }
      unawaited(_prefetch());
    } on ApiException catch (error) {
      if (_current) setState(() => _error = error);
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

  Future<void> _send(Map<String, dynamic> queued) async {
    final id = queued['client_id'] as String;
    if (!_current || _sending.contains(id)) return;
    setState(() => _sending.add(id));
    try {
      final kind = queued['kind'] as String;
      final text = queued['text'] as String;
      final media = kind == 'text'
          ? null
          : await widget.vault.attachment(_room, id).readAsBytes();
      if (!_current) return;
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
      if (!_current) return;
      final message = unpack(response);
      await _keepOwnAttachment(message);
      if (!_current) return;
      setState(() {
        _messages.removeWhere(
          (row) => row['id'] == queued['id'] || row['id'] == message['id'],
        );
        if (message['removed'] != true) _messages.add(message);
        _messages.sort((a, b) => _position(b).compareTo(_position(a)));
      });
      await _save();
      unawaited(_refresh());
    } catch (error) {
      if (_current) {
        if (error is ApiException && error.statusCode == 422) {
          // A rejected message can be edited or discarded on this device.
          setState(() => queued['rejected'] = true);
          await _save();
        }
        if (_current) nuMessage(context, error);
      }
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
    if (_picking || _recording || _sending.isNotEmpty) return;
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

  Future<void> _startVoice() async {
    if (!_current || _picking || _recording || _sending.isNotEmpty) return;
    try {
      final started =
          await communityMedia.invokeMethod<bool>('startVoice') == true;
      if (!_current) {
        await communityMedia.invokeMethod<void>('cancelVoice');
        return;
      }
      if (!started) {
        nuMessage(context, 'Allow microphone access to record a voice note.');
        return;
      }
      setState(() => _recording = true);
      _voiceLimit = Timer(
        const Duration(minutes: 2),
        () => unawaited(_finishVoice(keep: true)),
      );
    } catch (error) {
      if (_current) nuMessage(context, error);
    }
  }

  Future<void> _finishVoice({required bool keep}) async {
    _voiceLimit?.cancel();
    if (_current) setState(() => _recording = false);
    try {
      if (!keep) {
        await communityMedia.invokeMethod<void>('cancelVoice');
        return;
      }
      final path = await communityMedia.invokeMethod<String>('stopVoice');
      if (!_current) {
        if (path != null) await _discardFile(path);
      } else if (path == null) {
        nuMessage(context, 'Record a little longer to send a voice note.');
      } else {
        setState(() => _stagedVoice = path);
      }
    } catch (error) {
      if (_current) nuMessage(context, error);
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
    return Align(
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
                  if (!mine)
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

  Widget _buildComposer() => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 5, 12, 6),
      child: _recording
          ? Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text('Recording voice note'),
                FilledButton(
                  onPressed: () => _finishVoice(keep: true),
                  child: const Text('Stop recording'),
                ),
                TextButton(
                  onPressed: () => _finishVoice(keep: false),
                  child: const Text('Discard recording'),
                ),
              ],
            )
          : _stagedVoice != null
          ? Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                TextButton.icon(
                  onPressed: () => pushNu(
                    context,
                    CommunityMediaViewer(
                      file: File(_stagedVoice!),
                      kind: 'voice',
                    ),
                  ),
                  icon: const Icon(Icons.play_circle_outline),
                  label: const Text('Preview voice note'),
                ),
                FilledButton(
                  onPressed: () => _confirmVoice(send: true),
                  child: const Text('Send voice note'),
                ),
                TextButton(
                  onPressed: () => _confirmVoice(send: false),
                  child: const Text('Discard'),
                ),
              ],
            )
          : Column(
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
                TextField(
                  controller: _composer,
                  focusNode: _input,
                  textCapitalization: TextCapitalization.sentences,
                  minLines: 1,
                  maxLines: 3,
                  maxLength: 1500,
                  decoration: const InputDecoration(
                    labelText: 'Write a message',
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 2,
                  alignment: WrapAlignment.end,
                  children: [
                    if (!_direct || _roomDetails['state'] == 'accepted') ...[
                      TextButton(
                        onPressed: _picking || _clearing ? null : _pick,
                        child: const Text('Attach media'),
                      ),
                      if (Platform.isAndroid)
                        TextButton(
                          onPressed: _startVoice,
                          child: const Text('Voice note'),
                        ),
                    ],
                    FilledButton.icon(
                      onPressed: _sending.isEmpty && !_clearing
                          ? _sendNew
                          : null,
                      icon: const Icon(Icons.send_outlined),
                      label: const Text('Send'),
                    ),
                  ],
                ),
              ],
            ),
    ),
  );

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
      title: '${_roomDetails['title']}',
      helpTopic: 'Community chat',
      actions: [
        PopupMenuButton<String>(
          tooltip: 'Chat options',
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
                                ? 'Messages will appear here.'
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
                if (!restricted && _canWrite && !_searching) _buildComposer(),
              ],
            ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    if (_active) {
      if (_recording && mounted) setState(() => _recording = false);
      unawaited(_refresh());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _voiceLimit?.cancel();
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
