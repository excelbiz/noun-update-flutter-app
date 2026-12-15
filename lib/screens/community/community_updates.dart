import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/api_client.dart';
import '../../widgets/native_ui.dart';
import 'community_text.dart';
import 'community_vault.dart';
import 'group_conversation.dart';

class CommunityUpdates extends StatefulWidget {
  const CommunityUpdates({super.key, required this.api, required this.rooms});
  final ApiClient api;
  final List<Map<String, dynamic>> rooms;

  @override
  State<CommunityUpdates> createState() => _CommunityUpdatesState();
}

class _CommunityUpdatesState extends State<CommunityUpdates> {
  late Future<Map<String, dynamic>> _feed;
  final _reacting = <String>{};
  String? _openingMedia;
  late final int _account;

  @override
  void initState() {
    super.initState();
    _account = widget.api.sessionGeneration;
    _feed = _fetch();
  }

  Future<Map<String, dynamic>> _fetch() async {
    final feed = unpack(await widget.api.getJson('/community/updates'));
    if (_account != widget.api.sessionGeneration)
      throw const ApiException('Reopen Community for the active account.');
    return feed;
  }

  Future<void> _reload() async {
    if (!mounted) return;
    setState(() => _feed = _fetch());
    try {
      await _feed;
    } catch (_) {
      /* The feed shows the error and retry action. */
    }
  }

  String _path(Map<String, dynamic> item) => '/community/rooms/${item['room']}';

  Future<void> _compose({required bool status}) async {
    if (_account != widget.api.sessionGeneration) return;
    final published = await pushNu<bool>(
      context,
      _PublishUpdate(api: widget.api, rooms: widget.rooms, status: status),
    );
    if (mounted && published == true) await _reload();
  }

  Future<void> _react(Map<String, dynamic> item) async {
    if (_reacting.contains(item['id'])) return;
    final reaction = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : const AnimationStyle(duration: Duration(milliseconds: 180)),
      builder: (context) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('React to this update', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              Wrap(
                spacing: 5,
                runSpacing: 6,
                alignment: WrapAlignment.center,
                children: [
                  for (final entry in communityReactions.entries)
                    IconButton.filledTonal(
                      tooltip: entry.value.$2,
                      isSelected: item['my_reaction'] == entry.key,
                      onPressed: () => Navigator.pop(context,
                          item['my_reaction'] == entry.key ? '' : entry.key),
                      icon: Text(entry.value.$1, style: const TextStyle(fontSize: 26)),
                    ),
                ],
              ),
              if (item['my_reaction'] != null)
                TextButton(
                  onPressed: () => Navigator.pop(context, ''),
                  child: const Text('Remove my reaction'),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted ||
        reaction == null ||
        _account != widget.api.sessionGeneration)
      return;
    setState(() => _reacting.add(item['id'] as String));
    try {
      final updated = unpack(
        await widget.api.postJson('${_path(item)}/react/${item['id']}', {
          'reaction': reaction.isEmpty ? null : reaction,
        }),
      );
      if (mounted) setState(() => item.addAll(updated));
    } catch (error) {
      if (mounted) nuMessage(context, error);
    } finally {
      if (mounted) setState(() => _reacting.remove(item['id']));
    }
  }

  Future<void> _report(Map<String, dynamic> item) async {
    final reason = await askCommunityReport(context);
    if (!mounted || reason == null || _account != widget.api.sessionGeneration)
      return;
    try {
      await widget.api.postJson('${_path(item)}/report/${item['id']}', {
        'reason': reason,
      });
      if (mounted) nuMessage(context, 'Report sent to the moderation team.');
    } catch (error) {
      if (mounted) nuMessage(context, error);
    }
  }

  Future<void> _media(Map<String, dynamic> item) async {
    if (_openingMedia != null) return;
    final id = item['id'] as String;
    setState(() => _openingMedia = id);
    Directory? folder;
    try {
      final bytes = await widget.api.getCommunityAttachment(
        item['room'] as String,
        id,
      );
      final cache = await getTemporaryDirectory();
      folder = await cache.createTemp('community-preview-');
      final file = await File('${folder.path}/attachment').writeAsBytes(bytes);
      if (!mounted || _account != widget.api.sessionGeneration) return;
      await pushNu(
        context,
        CommunityMediaViewer(file: file, kind: item['kind'] as String),
      );
    } catch (error) {
      if (mounted) nuMessage(context, error);
    } finally {
      if (folder != null)
        await folder.delete(recursive: true).catchError((Object _) => folder!);
      if (mounted) setState(() => _openingMedia = null);
    }
  }

  Widget _entry(Map<String, dynamic> item, {required bool status}) {
    final reactions = item['reaction_counts'] as Map? ?? {};
    final mine = communityReactions[item['my_reaction']];
    final time = DateTime.fromMillisecondsSinceEpoch(
      (item['time'] as int) * 1000,
    );
    final date = MaterialLocalizations.of(context).formatShortDate(time);
    return NuPanel(
      padding: 0,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onLongPress: _reacting.contains(item['id']) ? null : () => _react(item),
        child: Padding(
          padding: const EdgeInsets.all(13),
          child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${item['sender']}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      status
                          ? 'Student status · $date'
                          : 'Student post · ${item['audience']} · $date',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (item['mine'] != true)
                IconButton(
                  onPressed: () => _report(item),
                  tooltip: 'Report this update',
                  icon: const Icon(Icons.flag_outlined),
                ),
            ],
          ),
          if ((item['text'] as String? ?? '').isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: CommunityText(item['text'] as String),
            ),
          if (item['attachment'] is Map)
            OutlinedButton.icon(
              onPressed: _openingMedia == null ? () => _media(item) : null,
              icon: Icon(
                item['kind'] == 'image'
                    ? Icons.image_outlined
                    : Icons.play_circle_outline,
              ),
              label: Text(
                _openingMedia == item['id']
                    ? 'Opening…'
                    : item['kind'] == 'image'
                    ? 'Open photo'
                    : 'Play video',
              ),
            ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton.icon(
                onPressed: _reacting.contains(item['id'])
                    ? null
                    : () => _react(item),
                icon: const Icon(Icons.add_reaction_outlined),
                label: Text(mine == null ? 'React' : mine.$2),
              ),
              for (final entry in communityReactions.entries)
                if (reactions[entry.key] case final int count)
                  Semantics(
                    label: '$count ${entry.value.$2}',
                    child: Text('${entry.value.$1} $count'),
                  ),
            ],
          ),
        ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => NuPage(
    title: 'Community updates',
    child: RefreshIndicator(
      onRefresh: _reload,
      child: FutureBuilder(
        future: _feed,
        builder: (context, snapshot) {
          final data = snapshot.data;
          final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
          final statuses = records(data?['statuses'])
              .where((item) => (item['time'] as int) > now - 86400);
          final posts = records(data?['posts']);
          return ListView(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  FilledButton.icon(
                    onPressed: () => _compose(status: false),
                    icon: const Icon(Icons.create_outlined),
                    label: const Text('Write a post'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _compose(status: true),
                    icon: const Icon(Icons.add_circle_outline),
                    label: const Text('Share a status'),
                  ),
                ],
              ),
              if (snapshot.hasError)
                AsyncError(snapshot.error!, _reload)
              else if (data == null)
                const LinearProgressIndicator(
                  semanticsLabel: 'Loading Community updates',
                )
              else ...[
                const NuTitle(
                  'Student statuses',
                  subtitle: 'Statuses are visible for 24 hours.',
                ),
                if (statuses.isEmpty)
                  const Text('Recent student statuses will appear here.'),
                for (final item in statuses) _entry(item, status: true),
                const NuTitle('Campus and study centre posts'),
                if (posts.isEmpty)
                  const Text('Posts from students will appear here.'),
                for (final item in posts) _entry(item, status: false),
              ],
            ],
          );
        },
      ),
    ),
  );
}

class _PublishUpdate extends StatefulWidget {
  const _PublishUpdate({
    required this.api,
    required this.rooms,
    required this.status,
  });
  final ApiClient api;
  final List<Map<String, dynamic>> rooms;
  final bool status;
  @override
  State<_PublishUpdate> createState() => _PublishUpdateState();
}

class _PublishUpdateState extends State<_PublishUpdate> {
  final _text = TextEditingController();
  final _picker = ImagePicker();
  XFile? _media;
  bool _busy = false, _picking = false;
  String _room = 'general', _kind = 'text';
  String? _error, _request;
  late final int _account;
  @override
  void initState() {
    super.initState();
    _account = widget.api.sessionGeneration;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pick(bool video) async {
    if (_busy || _picking) return;
    setState(() => _picking = true);
    try {
      final file = video
          ? await _picker.pickVideo(source: ImageSource.gallery)
          : await _picker.pickImage(
              source: ImageSource.gallery,
              maxWidth: 2048,
              maxHeight: 2048,
              imageQuality: 86,
            );
      if (!mounted || file == null) return;
      if (await file.length() > ApiClient.communityMediaLimit) {
        if (mounted)
          setState(
            () => _error = 'Choose a photo or video smaller than 12 MB.',
          );
        return;
      }
      if (mounted)
        setState(() {
          _media = file;
          _kind = video ? 'video' : 'image';
          _request = null;
          _error = null;
        });
    } catch (error) {
      if (mounted)
        setState(() => _error = 'The photo library could not be opened.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _publish() async {
    if (_busy || _picking) return;
    if (_account != widget.api.sessionGeneration) {
      setState(() => _error = 'Reopen Community for the active account.');
      return;
    }
    final text = _text.text.trim();
    if (text.isEmpty && _media == null) {
      setState(() => _error = 'Write an update or choose a photo or video.');
      return;
    }
    final category = widget.status ? 'status' : 'post';
    final room = widget.status ? 'general' : _room;
    final request = _request ??= CommunityVault.requestId();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_media case final media?) {
        final bytes = await media.readAsBytes();
        if (!mounted || _account != widget.api.sessionGeneration) return;
        await widget.api.sendCommunityAttachment(
          room,
          request,
          _kind,
          text,
          bytes,
          category: category,
        );
      } else {
        await widget.api.postJson('/community/rooms/$room/messages', {
          'request_id': request,
          'kind': 'text',
          'category': category,
          'text': text,
        });
      }
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted)
        setState(
          () => _error = error is ApiException
              ? error.message
              : 'Could not publish. Your draft is still here.',
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => NuPage(
    title: widget.status ? 'Share a status' : 'Write a student post',
    helpTopic: 'Community updates',
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (widget.status)
          const Text(
            'All Student Community members can see this status for 24 hours.',
          )
        else
          DropdownButtonFormField<String>(
            initialValue: _room,
            decoration: const InputDecoration(
              labelText: 'Who can see this post?',
            ),
            isExpanded: true,
            items: [
              for (final room in widget.rooms.where(
                (room) => room['kind'] == 'general' || room['kind'] == 'centre',
              ))
                DropdownMenuItem(
                  value: room['id'] as String,
                  child: Text(
                    '${room['title']}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: _busy
                ? null
                : (value) {
                    if (value != null)
                      setState(() {
                        _room = value;
                        _request = null;
                      });
                  },
          ),
        const SizedBox(height: 12),
        TextField(
          controller: _text,
          enabled: !_busy,
          minLines: 3,
          maxLines: 8,
          maxLength: 1500,
          onChanged: (_) => _request = null,
          decoration: const InputDecoration(
            labelText: 'Your update',
            helperText: 'Official NOUN and NOUN Update links only.',
            helperMaxLines: 2,
          ),
        ),
        if (_media != null)
          ListTile(
            leading: Icon(
              _kind == 'image'
                  ? Icons.image_outlined
                  : Icons.video_library_outlined,
            ),
            title: Text(_kind == 'image' ? 'Photo attached' : 'Video attached'),
            trailing: IconButton(
              tooltip: 'Remove attachment',
              onPressed: _busy
                  ? null
                  : () => setState(() {
                      _media = null;
                      _kind = 'text';
                      _request = null;
                    }),
              icon: const Icon(Icons.close),
            ),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            OutlinedButton.icon(
              onPressed: _busy || _picking ? null : () => _pick(false),
              icon: const Icon(Icons.image_outlined),
              label: const Text('Add photo'),
            ),
            OutlinedButton.icon(
              onPressed: _busy || _picking ? null : () => _pick(true),
              icon: const Icon(Icons.video_library_outlined),
              label: const Text('Add video'),
            ),
          ],
        ),
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Semantics(liveRegion: true, child: Text(error)),
          ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _busy || _picking ? null : _publish,
          child: Text(
            _busy
                ? 'Publishing…'
                : widget.status
                ? 'Share status'
                : 'Publish post',
          ),
        ),
      ],
    ),
  );
}
