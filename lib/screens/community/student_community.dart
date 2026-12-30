import '../../core/feature_help.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/appearance.dart';
import '../../widgets/glass_components.dart';
import '../../widgets/native_ui.dart';
import 'community_vault.dart';
import 'community_updates.dart';
import 'community_statuses.dart';
import 'group_conversation.dart';
import 'room_rank_badge.dart';

class StudentCommunity extends StatefulWidget {
  const StudentCommunity({
    super.key,
    required this.api,
    required this.accountId,
    required this.onSignIn,
    this.currentCourses, this.refreshCourses,
  });

  final ApiClient api;
  final String? accountId;
  final Future<String?> Function() onSignIn;
  final List<String>? Function()? currentCourses;
  final Future<void> Function()? refreshCourses;

  @override
  State<StudentCommunity> createState() => _StudentCommunityState();
}

class _StudentCommunityState extends State<StudentCommunity>
    with WidgetsBindingObserver {
  final _search = TextEditingController();
  late String? _account = widget.accountId;
  CommunityVault? _vault;
  Map<String, dynamic>? _directory;
  Object? _error;
  bool _loading = false;
  bool _offline = false;
  bool _conversationOpen = false;
  bool _active = true;
  bool _inbox = false;
  Timer? _poll;
  Map<String, dynamic> _chats = {};
  final _expiredMedia = <String>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_account != null) unawaited(_load());
    _poll = Timer.periodic(const Duration(seconds: 22), (_) {
      if (!Appearance.instance.dataSaver && _active &&
          !_conversationOpen &&
          _directory?['accepted'] == true &&
          ModalRoute.of(context)?.isCurrent == true) {
        unawaited(_load(quiet: true));
      }
    });
  }

  Future<void> _signIn() async {
    if (_loading) return;
    final account = await widget.onSignIn();
    if (account == null || !mounted) return;
    _account = account;
    await _load();
  }

  Future<void> _load({bool quiet = false}) async {
    final account = _account;
    if (_loading || account == null) return;
    final session = widget.api.sessionGeneration;
    _loading = true;
    if (!quiet) setState(() => _error = null);
    try {
      final vault = _vault ??= await CommunityVault.open(account);
      final stored = await vault.directory();
      final chats = await vault.chats();
      if (!mounted || session != widget.api.sessionGeneration) return;
      if (_directory == null && stored.isNotEmpty)
        setState(() {
          _directory = stored;
          _chats = chats;
        });
      try {await widget.refreshCourses?.call();} catch (_) {}
      final fresh = unpack(await widget.api.getJson('/community/rooms'));
      if (!mounted || session != widget.api.sessionGeneration) return;
      if (fresh['member_id'] != account)
        throw const ApiException('Your account changed. Open Community again.');
      if (fresh['blocked'] case final Map values) {
        final original = await vault.blocks();
        final next = Map<String, dynamic>.of(original);
        for (final id in values.keys) {
          next.putIfAbsent('$id', () => 'Student');
        }
        if (next.length != original.length) await vault.saveBlocks(next);
      }
      final live = [...records(fresh['rooms']).where(_eligible), ...records(fresh['inbox'])];
      // Keep the local chat database for history, but never resurrect departed groups.
      await vault.saveDirectory(fresh);
      final latest = await vault.chats();
      if (!mounted || session != widget.api.sessionGeneration) return;
      setState(() {
        _directory = fresh;
        _offline = false;
        _chats = latest;
        _error = null;
      });
      if (fresh['accepted'] == true) await _receiveChats(vault, live, session);
    } catch (error) {
      if (!mounted || session != widget.api.sessionGeneration) return;
      setState(() {
        _error = error;
        _offline = true;
        if (error is ApiException && error.statusCode == 401) {
          _directory = null;
          _account = null;
          _vault = null;
        } else if (error is ApiException && error.statusCode == 403) {
          _directory = null;
        }
      });
    } finally {
      _loading = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _receiveChats(
    CommunityVault vault,
    List<Map<String, dynamic>> rooms,
    int session,
  ) async {
    bool active() =>
        mounted &&
        _active &&
        !_conversationOpen &&
        session == widget.api.sessionGeneration;
    var fetched = 0;
    var savedMedia = false;
    final blocked = await vault.blocks();
    for (final room in rooms) {
      if (!active()) return;
      final id = room['id'] as String;
      if (room['kind'] != 'direct' && !_chats.containsKey(id)) continue;
      final recent = room['last_sequence'] as int? ?? 0;
      if (recent == 0) continue;
      final saved = await vault.room(id);
      final cursor = saved['cursor'] as int? ?? 0;
      var messages = records(saved['messages']);
      if (messages.any((row) => row['pending'] == true)) continue;
      try {
        if (recent > cursor && fetched < 3 && active()) {
          fetched++;
          final data = unpack(
            await widget.api.getJson(
              '/community/rooms/$id/messages?after=$cursor',
            ),
          );
          if (!active()) return;
          final removed = (data['removed'] as List? ?? [])
              .whereType<String>()
              .toSet();
          final combined = <String, Map<String, dynamic>>{
            for (final row in messages)
              row['id'] as String: removed.contains(row['id'])
                  ? {
                      'id': row['id'],
                      'sequence': row['sequence'],
                      'removed': true,
                    }
                  : row,
            for (final row in records(data['items'])) row['id'] as String: row,
          };
          messages = combined.values.toList()
            ..sort(
              (a, b) => (b['sequence'] as int).compareTo(a['sequence'] as int),
            );
          await vault.saveRoom(id, {
            'messages': messages,
            'cursor': data['cursor'] ?? cursor,
          });
          for (final message in removed) {
            await vault.removeAttachment(id, message);
          }
        }
        if (active() && !savedMedia && !Appearance.instance.dataSaver) {
          final cutoff =
              DateTime.now().millisecondsSinceEpoch ~/ 1000 - 72 * 3600;
          final item = messages.reversed
              .where(
                (row) =>
                    row['attachment'] is Map &&
                    (row['time'] as int? ?? 0) > cutoff &&
                    !blocked.containsKey(row['sender_id']) &&
                    !_expiredMedia.contains(row['id']) &&
                    !vault.attachment(id, row['id'] as String).existsSync(),
              )
              .firstOrNull;
          if (item != null) {
            savedMedia = true;
            final idOfMessage = item['id'] as String;
            try {
              final bytes = await widget.api.getCommunityAttachment(
                id,
                idOfMessage,
              );
              if (active()) await vault.storeAttachment(id, idOfMessage, bytes);
            } on ApiException catch (error) {
              if (error.statusCode == 404) _expiredMedia.add(idOfMessage);
            }
          }
        }
      } catch (_) {
        // Access and connectivity can change between inbox refreshes.
      }
    }
  }

  Future<void> _rules({required bool join}) async {
    final version = _directory?['terms_version'];
    final rules = (_directory?['rules'] as List? ?? [])
        .whereType<String>()
        .toList();
    if (version is! int || rules.isEmpty) return;
    final agreed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Community rules'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final rule in rules)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(rule),
                ),
              const Text(
                'Your phone saves chat history and attachments. The delivery relay keeps recent messages for up to 72 hours. Moderators can review reported messages.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(join ? 'Cancel' : 'Close'),
          ),
          if (join)
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Accept and join'),
            ),
        ],
      ),
    );
    if (agreed != true || !mounted || _loading || _offline) return;
    try {
      await widget.api.postJson('/community/terms', {'version': version});
      if (mounted) await _load();
    } catch (error) {
      if (mounted) nuMessage(context, error);
    }
  }

  Future<void> _manageBlocked() async {
    final vault = _vault;
    if (vault == null) return;
    final names = await vault.blocks();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Blocked students'),
          content: SingleChildScrollView(
            child: names.isEmpty
                ? const Text('Your blocked students will appear here.')
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final entry in names.entries)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text('${entry.value}'),
                          trailing: TextButton(
                            onPressed: () async {
                              try {
                                await widget.api.postJson('/community/blocks', {
                                  'student_id': entry.key,
                                  'blocked': false,
                                });
                                final revised = {...names}..remove(entry.key);
                                await vault.saveBlocks(revised);
                                if (context.mounted)
                                  setDialogState(() => names.remove(entry.key));
                              } catch (error) {
                                if (context.mounted) nuMessage(context, error);
                              }
                            },
                            child: const Text('Unblock'),
                          ),
                        ),
                    ],
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    if (!Appearance.instance.dataSaver && _active && !_conversationOpen && _directory?['accepted'] == true)
      unawaited(_load(quiet: true));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _search.dispose();
    super.dispose();
  }

  IconData _icon(String kind) => switch (kind) {
    'direct' => Icons.person_outline,
    'course' => Icons.menu_book_outlined,
    'centre' => Icons.location_on_outlined,
    'programme' => Icons.school_outlined,
    _ => Icons.forum_outlined,
  };

  bool _eligible(Map<String,dynamic> room){
    if(room['kind']!='course')return true;
    final chosen=widget.currentCourses?.call();
    return chosen==null||chosen.any((c)=>'course-${c.toLowerCase()}'==room['id']);
  }
  Future<void> _openRoom(Map<String, dynamic> room) async {
    if(!_eligible(room)){await _load();return;}
    final vault = _vault;
    if (vault == null || _conversationOpen) return;
    _conversationOpen = true;
    try {
      if (room['local_only'] != true)
        await vault.rememberChat(room['id'] as String, {'room': room});
      if (!mounted) return;
      await pushNu(
        context,
        GroupConversation(api: widget.api, vault: vault, room: room),
        introduction: guideForService('community-chat'),
      );
      if (mounted) setState(() => _search.clear());
    } finally {
      _conversationOpen = false;
      if (mounted) await _load(quiet: true);
    }
  }

  Future<void> _pin(Map<String, dynamic> room, bool selected) async {
    final vault = _vault;
    if (vault == null) return;
    try {
      await vault.rememberChat(room['id'] as String, {
        'room': room,
        'pinned': selected,
      });
      final refreshed = await vault.chats();
      if (mounted) setState(() => _chats = refreshed);
    } catch (error) {
      if (mounted) nuMessage(context, error);
    }
  }

  bool _unread(Map<String, dynamic> room) =>
      (room['last_sequence'] as int? ?? 0) >
      ((_chats[room['id']] as Map?)?['seen'] as int? ?? 0);

  Widget _row(Map<String, dynamic> room) {
    final pinned = (_chats[room['id']] as Map?)?['pinned'] == true;
    final request =
        room['kind'] == 'direct' &&
        room['incoming'] == true &&
        room['state'] == 'pending';
    if(room['id']=='general'){
      final scheme=Theme.of(context).colorScheme;
      final info=room['update_room'] is Map?room['update_room'] as Map:null;
      return NuPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[
          CircleAvatar(radius:24,backgroundColor:scheme.primaryContainer,child:Icon(Icons.forum_rounded,color:scheme.onPrimaryContainer)),
          const SizedBox(width:12),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('Update Room',style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w800)),
            Text(_unread(room)?'New messages · campus-wide chat':'Meet students across NOUN',style:Theme.of(context).textTheme.bodySmall),
          ])),
        ]),
        const SizedBox(height:10),
        if(info?['my_rank'] is Map)Wrap(crossAxisAlignment:WrapCrossAlignment.center,spacing:8,children:[
          const Text('Your rank'),RoomRankBadge(rank:info!['my_rank'] as Map),
        ]),
        const SizedBox(height:10),
        FilledButton.icon(onPressed:()=>_openRoom(room),icon:const Icon(Icons.meeting_room_outlined),label:const Text('Enter Update Room')),
      ]));
    }
    return NuPanel(
      padding: 0,
      child: ListTile(
        minVerticalPadding: 10,
        leading: Icon(
          _icon('${room['kind']}'),
          color: Theme.of(context).colorScheme.primary,
        ),
        title: Text(
          '${room['title']}',
          style: TextStyle(
            fontWeight: _unread(room) || request
                ? FontWeight.w800
                : FontWeight.w600,
          ),
        ),
        subtitle: Text(
          ([
            room['local_only'] == true
                ? 'Saved on this device'
                : room['subtitle'],
            if (request) 'Accept or decline',
            if (!request && _unread(room)) 'New messages',
            if (pinned) 'Pinned',
          ]).join(' · '),
        ),
        trailing: PopupMenuButton<bool>(
          tooltip: 'Chat options for ${room['title']}',
          icon: Icon(pinned ? Icons.push_pin : Icons.more_vert),
          onSelected: (value) => _pin(room, value),
          itemBuilder: (_) => [
            PopupMenuItem(
              value: !pinned,
              child: Text(pinned ? 'Unpin chat' : 'Pin chat'),
            ),
          ],
        ),
        onTap: () => _openRoom(room),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final directory = _directory;
    final accepted = directory?['accepted'] == true;
    final groups = records(directory?['rooms']).where(_eligible).map((room)=>room['id']=='general'?{
      ...room,'title':'Update Room','subtitle':'Campus-wide ranked student chat',
      if(directory?['update_room'] is Map) 'update_room':directory!['update_room'],
    }:room).toList();
    final private = records(directory?['inbox']);
    final live = [...groups, ...private].map((room) => room['id']).toSet();
    final offline = [
      for (final entry in _chats.entries)
        if (!live.contains(entry.key) &&
            entry.value is Map &&
            (entry.value as Map)['room'] is Map &&
            ((entry.value as Map)['room'] as Map)['kind']=='direct')
          {
            ...Map<String, dynamic>.from((entry.value as Map)['room'] as Map),
            'local_only': true,
          },
    ];
    final query = _search.text.trim().toLowerCase();
    final rooms =
        [
              ...(_inbox ? private : groups),
              ...offline.where((room) => (room['kind'] == 'direct') == _inbox),
            ]
            .where(
              (room) => '${room['title']} ${room['subtitle']}'
                  .toLowerCase()
                  .contains(query),
            )
            .toList()
          ..sort((a, b) {
            if(a['id']=='general'&&b['id']!='general')return -1;
            if(b['id']=='general'&&a['id']!='general')return 1;
            final aPinned = (_chats[a['id']] as Map?)?['pinned'] == true;
            final bPinned = (_chats[b['id']] as Map?)?['pinned'] == true;
            if (aPinned != bPinned) return aPinned ? -1 : 1;
            return (b['last_time'] as int? ?? 0).compareTo(
              a['last_time'] as int? ?? 0,
            );
          });
    final newInbox = private
        .where(
          (room) =>
              _unread(room) ||
              (room['incoming'] == true && room['state'] == 'pending'),
        )
        .length;
    return NuPage(
      title: 'Student Community',
      actions: [
        if (directory != null)
          PopupMenuButton<String>(
            tooltip: 'Community settings',
            onSelected: (action) =>
                action == 'rules' ? _rules(join: false) : _manageBlocked(),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'rules', child: Text('Community rules')),
              PopupMenuItem(value: 'blocked', child: Text('Blocked students')),
            ],
          ),
      ],
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
          children: [
            if (_account == null)
              NuPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Sign in to join NOUN groups, send private messages and share student updates.',
                    ),
                    const SizedBox(height: 10),
                    GlassAction(label: 'Sign in', onPressed: _signIn),
                  ],
                ),
              )
            else if (_loading && directory == null)
              const Center(
                child: CircularProgressIndicator(
                  semanticsLabel: 'Loading Student Community',
                ),
              )
            else if (directory == null)
              AsyncError('${_error ?? 'The community could not load.'}', _load)
            else if (!accepted)
              NuPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Join discussions for your NOUN courses, study centre and programme.',
                    ),
                    const SizedBox(height: 12),
                    if (_offline)
                      AsyncError(
                        '${_error ?? 'Reconnect to join the community.'}',
                        _load,
                      )
                    else
                      GlassAction(
                        label: 'Read community rules',
                        onPressed: () => _rules(join: true),
                      ),
                  ],
                ),
              )
            else ...[
              if (_offline)
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text('Offline · your saved current groups and private chats are available'),
                ),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ChoiceChip(
                    label: const Text('Group chats'),
                    selected: !_inbox,
                    onSelected: (_) => setState(() {
                      _inbox = false;
                      _search.clear();
                    }),
                  ),
                  ChoiceChip(
                    label: Text(
                      newInbox > 0
                          ? 'Private inbox ($newInbox)'
                          : 'Private inbox',
                    ),
                    selected: _inbox,
                    onSelected: (_) => setState(() {
                      _inbox = true;
                      _search.clear();
                    }),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => pushNu(
                      context,
                      CommunityUpdates(api: widget.api, rooms: groups),
                      introduction: guideForService('community-updates'),
                    ),
                    icon: const Icon(Icons.campaign_outlined),
                    label: const Text('Community posts'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => pushNu(context, CommunityStatusViews(api: widget.api, accountId: _account)),
                    icon: const Icon(Icons.donut_large_rounded),
                    label: const Text('Status Views'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _search,
                decoration: InputDecoration(
                  labelText: _inbox ? 'Find a private chat' : 'Find a group',
                  prefixIcon: const Icon(Icons.search),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              if (rooms.isEmpty)
                Text(
                  query.isNotEmpty
                      ? 'No chats match your search.'
                      : _inbox
                      ? 'To start a private chat, open a group and choose “Message privately” from a student’s message options.'
                      : 'No groups are available. Add your courses, study centre or programme to your student profile.',
                ),
              for (final room in rooms) _row(room),
              if (!_inbox && groups.length == 1)
                const Padding(
                  padding: EdgeInsets.fromLTRB(5, 8, 5, 0),
                  child: Text(
                    'Add courses, a study centre or programme to your student profile to see those groups.',
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
