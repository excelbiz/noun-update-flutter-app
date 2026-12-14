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
      if (!_current) return;
      setState(() {
        _messages = records(cache['messages']);
        _cursor = cache['cursor'] as int? ?? 0;
        _blocked = blocks.keys.toSet();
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
        _fetching ||
        ModalRoute.of(context)?.isCurrent != true)
      return;
    _fetching = true;
    try {
      final data = unpack(
        await widget.api.getJson('$_route/messages?after=$_cursor'),
      );
      if (!_current) return;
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
          if (!removed.contains(item['id'])) item['id'] as String: item,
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
        _error = null;
      });
      if (incoming.isNotEmpty || removed.isNotEmpty) await _save();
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
    if (!_current || _sending.isNotEmpty) return;
    final caption = _composer.text.trim();
    if (caption.isEmpty && path == null) return;
    final id = CommunityVault.requestId();
    try {
      if (path != null) await widget.vault.copyAttachment(_room, id, path);
      if (!_current) return;
      final now = DateTime.now();
      final queued = <String, dynamic>{
        'id': 'local-$id',
        'client_id': id,
        'sequence': now.microsecondsSinceEpoch,
        'time': now.millisecondsSinceEpoch ~/ 1000,
        'kind': kind,
        'text': caption,
        'mine': true,
        'pending': true,
      };
      setState(() {
        _messages.insert(0, queued);
        _composer.clear();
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
      final response = kind == 'text'
          ? await widget.api.postJson('$_route/messages', {
              'request_id': id,
              'kind': kind,
              'text': text,
            })
          : await widget.api.sendCommunityAttachment(
              _room,
              id,
              kind,
              text,
              await widget.vault.attachment(_room, id).readAsBytes(),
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
      if (_current) nuMessage(context, error);
    } finally {
      if (_current) setState(() => _sending.remove(id));
    }
  }

  String _attachmentId(Map<String, dynamic> item) =>
      item[item['pending'] == true ? 'client_id' : 'id'] as String;

  Future<void> _prefetch() async {
    if (!_current ||
        !_active ||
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
          _LocalMedia(file: file, kind: item['kind'] as String),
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

  Future<void> _messageOptions(Map<String, dynamic> row) async {
    if (row['pending'] == true) return;
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.flag_outlined),
              title: const Text('Report message'),
              onTap: () => Navigator.pop(context, 'report'),
            ),
            if (row['mine'] != true)
              ListTile(
                leading: const Icon(Icons.person_off_outlined),
                title: Text('Report ${row['sender']}'),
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
    );
    if (!_current || action == null) return;
    if (action == 'block') {
      final values = await widget.vault.blocks();
      values['${row['sender_id']}'] = row['sender'];
      await widget.vault.saveBlocks(values);
      if (_current) setState(() => _blocked = values.keys.toSet());
      return;
    }
    final reason = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Why are you reporting this?'),
        children: [
          for (final reason in const [
            'Harassment or abuse',
            'Spam or scam',
            'Inappropriate material',
            'Copyright or privacy',
            'Other',
          ])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, reason),
              child: Text(reason),
            ),
        ],
      ),
    );
    if (!_current || reason == null) return;
    try {
      await widget.api.postJson('$_route/report/${row['id']}', {
        'reason': reason,
      });
      if (_current) nuMessage(context, 'Report sent for review.');
    } catch (error) {
      if (_current) nuMessage(context, error);
    }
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
                  if (row['kind'] != 'text') _attachment(row),
                  if ('${row['text']}'.isNotEmpty)
                    Text(
                      '${row['text']}',
                      style: TextStyle(
                        color: mine
                            ? scheme.onPrimaryContainer
                            : scheme.onSurface,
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
                                onPressed: () => _send(row),
                                child: const Text('Retry'),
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

  Widget _buildComposer() => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(5, 6, 8, 7),
      child: _recording
          ? Row(
              children: [
                IconButton(
                  tooltip: 'Discard recording',
                  onPressed: () => _finishVoice(keep: false),
                  icon: const Icon(Icons.close_rounded),
                ),
                const Expanded(child: Text('Recording voice note…')),
                FilledButton(
                  onPressed: () => _finishVoice(keep: true),
                  child: const Text('Stop recording'),
                ),
              ],
            )
          : _stagedVoice != null
          ? Row(
              children: [
                IconButton(
                  tooltip: 'Discard recording',
                  onPressed: () => _confirmVoice(send: false),
                  icon: const Icon(Icons.close_rounded),
                ),
                Expanded(
                  child: TextButton.icon(
                    onPressed: () => pushNu(
                      context,
                      _LocalMedia(file: File(_stagedVoice!), kind: 'voice'),
                    ),
                    icon: const Icon(Icons.play_circle_outline),
                    label: const Text('Preview voice note'),
                  ),
                ),
                FilledButton(
                  onPressed: () => _confirmVoice(send: true),
                  child: const Text('Send'),
                ),
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: 'Attach media',
                  onPressed: _picking ? null : _pick,
                  icon: const Icon(Icons.add_rounded),
                ),
                Expanded(
                  child: TextField(
                    controller: _composer,
                    textCapitalization: TextCapitalization.sentences,
                    minLines: 1,
                    maxLines: 4,
                    maxLength: 1500,
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: Theme.of(context)
                          .colorScheme
                          .surfaceContainerLow,
                      hintText: 'Message your group',
                      counterText: '',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                if (Platform.isAndroid)
                  IconButton(
                    tooltip: 'Record voice note',
                    onPressed: _startVoice,
                    icon: const Icon(Icons.mic_none_rounded),
                  ),
                IconButton.filled(
                  tooltip: 'Send message',
                  onPressed: _sending.isEmpty ? _sendNew : null,
                  icon: const Icon(Icons.send_rounded),
                ),
              ],
            ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final visible = _messages
        .where((row) => !_blocked.contains(row['sender_id']))
        .toList();
    final restricted =
        _error is ApiException &&
        const {401, 403}.contains((_error! as ApiException).statusCode);
    return NuPage(
      title: '${widget.room['title']}',
      actions: [
        IconButton(
          tooltip: 'Refresh messages',
          onPressed: _refresh,
          icon: const Icon(Icons.refresh),
        ),
      ],
      child: !_current
          ? const Center(child: Text('Reopen Community for this account.'))
          : !_loaded
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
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
                      ? const Center(
                          child: Text('Start a NOUN discussion in this group.'),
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
                if (!restricted) _buildComposer(),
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

class _LocalMedia extends StatefulWidget {
  const _LocalMedia({required this.file, required this.kind});
  final File file;
  final String kind;
  @override
  State<_LocalMedia> createState() => _LocalMediaState();
}

class _LocalMediaState extends State<_LocalMedia> {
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
