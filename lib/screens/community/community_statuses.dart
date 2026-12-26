import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_client.dart';
import '../../core/website_statuses.dart';
import '../../widgets/native_ui.dart';
import '../../widgets/status_updates.dart';
import 'community_text.dart';
import 'community_updates.dart';

class CommunityStatusViews extends StatefulWidget {
  const CommunityStatusViews({super.key, required this.api, this.accountId,
    this.official, this.onSignIn, this.onCommunity, this.officialFirst = false});

  final ApiClient api;
  final String? accountId;
  final Future<List<WebsiteStatus>>? official;
  final Future<String?> Function()? onSignIn;
  final Future<void> Function()? onCommunity;
  final bool officialFirst;

  @override
  State<CommunityStatusViews> createState() => _CommunityStatusViewsState();
}

class _CommunityStatusViewsState extends State<CommunityStatusViews> {
  late String? _account = widget.accountId;
  late int _generation = widget.api.sessionGeneration;
  late Future<List<WebsiteStatus>> _official = widget.official ?? widget.api.getWebsiteStatuses();
  Future<Map<String, dynamic>>? _community;
  final _seen = <String>{};
  String _audience = '';

  @override
  void initState() {
    super.initState();
    _generation = widget.api.sessionGeneration;
    if (_account != null) _prepareCommunity();
    unawaited(_official.then<void>((_) {}, onError: (Object _, StackTrace __) {}));
  }

  void _prepareCommunity() {
    final account = _account!;
    unawaited(_readSeen(account));
    final next = _fetch();
    _community = next;
    unawaited(next.then<void>((_) {}, onError: (Object _, StackTrace __) {}));
  }

  void _requireCurrent() {
    if (_generation != widget.api.sessionGeneration) {
      throw const ApiException('Reopen Status Views for your current account.');
    }
  }

  Future<Map<String, dynamic>> _fetch() async {
    _requireCurrent();
    final result = unpack(await widget.api.getJson('/community/statuses'));
    _requireCurrent();
    return result;
  }

  Future<void> _refreshCommunity() async {
    if (!mounted || _account == null) return;
    final next = _fetch();
    setState(() => _community = next);
    try { await next; } catch (_) { /* The pane displays the error. */ }
  }

  Future<void> _refreshOfficial() async {
    final next = widget.api.getWebsiteStatuses();
    setState(() => _official = next);
    try { await next; } catch (_) { /* The public feed displays the error. */ }
  }

  Future<void> _signIn() async {
    final id = await widget.onSignIn?.call();
    if (id == null || !mounted) return;
    setState(() {
      _account = id;
      _generation = widget.api.sessionGeneration;
      _seen.clear();
      _prepareCommunity();
    });
  }

  String _seenKey(String account) => 'community-status-viewed-$account';

  Future<void> _readSeen(String account) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      if (mounted && _account == account) {
        setState(() => _seen.addAll(preferences.getStringList(_seenKey(account)) ?? []));
      }
    } catch (_) { /* Viewing does not require device preferences. */ }
  }

  void _markSeen(WebsiteStatus status) {
    final account = _account;
    if (!mounted || account == null || !_seen.add(status.id)) return;
    setState(() {});
    unawaited(_saveSeen(account));
  }

  Future<void> _saveSeen(String account) async {
    try {
      final recent = _seen.toList().reversed.take(160).toList();
      await (await SharedPreferences.getInstance()).setStringList(_seenKey(account), recent);
    } catch (_) { /* The viewed ring remains accurate while this page is open. */ }
  }

  Future<void> _compose(List<Map<String, dynamic>> audiences) async {
    final posted = await pushNu<bool>(context, CommunityUpdateComposer(api: widget.api,
      rooms: audiences, status: true));
    if (posted == true) await _refreshCommunity();
  }

  WebsiteStatus _asStatus(Map<String, dynamic> item) {
    final posted = DateTime.fromMillisecondsSinceEpoch((item['time'] as int) * 1000, isUtc: true);
    return WebsiteStatus(id: item['id'] as String, title: item['mine'] == true ? 'My status' : '${item['sender']}',
      caption: item['text'] as String? ?? '', postedAt: posted.toIso8601String(),
      audience: item['audience'] as String?, expiresAt: posted.add(const Duration(hours: 24)),
      kind: switch (item['kind']) { 'image' => StatusMedia.image, 'video' => StatusMedia.video, _ => StatusMedia.text });
  }

  Future<void> _open(List<Map<String, dynamic>> group) async {
    final entries = {for (final item in group) item['id'] as String: item};
    final items = group.reversed.map(_asStatus).where((item) => item.activeAt(DateTime.now())).toList();
    if (items.isEmpty) { await _refreshCommunity(); return; }
    final unread = items.indexWhere((item) => !_seen.contains(item.id));
    String room(WebsiteStatus item) => entries[item.id]!['room'] as String;
    Future<WebsiteStatus> authorize(WebsiteStatus item) async {
      _requireCurrent();
      final live = unpack(await widget.api.getJson('/community/rooms/${room(item)}/status/${item.id}'));
      _requireCurrent();
      if (live['id'] != item.id || live['room'] != room(item)) throw const ApiException('This status is unavailable.');
      return _asStatus(live);
    }
    Future<Uint8List> attachment(WebsiteStatus item) async {
      _requireCurrent();
      return widget.api.getCommunityAttachment(room(item), item.id);
    }
    await Navigator.of(context).push<void>(MaterialPageRoute(fullscreenDialog: true, builder: (viewer) =>
      StatusViewer(items: items, start: unread < 0 ? 0 : unread, onView: _markSeen,
        authorize: authorize, attachment: attachment, onManage: (item) => _manage(viewer, entries[item.id]!),
        manageLabel: group.first['mine'] == true ? 'Delete my status' : 'Report status')));
    if (mounted && _generation == widget.api.sessionGeneration) await _refreshCommunity();
  }

  Future<bool> _manage(BuildContext viewer, Map<String, dynamic> item) async {
    final path = '/community/rooms/${item['room']}';
    try {
      _requireCurrent();
      if (item['mine'] == true) {
        final confirmed = await showDialog<bool>(context: viewer, builder: (dialog) => AlertDialog(
          title: const Text('Delete this status?'),
          content: const Text('The group will no longer be able to open this update.'),
          actions: [TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Delete'))],
        ));
        if (confirmed != true) return false;
        _requireCurrent();
        await widget.api.postJson('$path/status-delete/${item['id']}', {});
        return true;
      }
      final reason = await askCommunityReport(viewer);
      if (reason == null) return false;
      _requireCurrent();
      await widget.api.postJson('$path/report/${item['id']}', {'reason': reason});
      if (viewer.mounted) nuMessage(viewer, 'Report sent to the moderation team.');
    } catch (error) {
      if (viewer.mounted) nuMessage(viewer, error);
    }
    return false;
  }

  Widget _ring(List<Map<String, dynamic>> group) {
    final row = group.first;
    final scheme = Theme.of(context).colorScheme;
    final name = row['mine'] == true ? 'My status' : '${row['sender']}';
    final unread = group.where((row) => !_seen.contains(row['id'])).length;
    final mine = row['mine'] == true;
    return ListTile(
      minTileHeight: 66,
      leading: Container(padding: const EdgeInsets.all(3), decoration: BoxDecoration(
        shape: BoxShape.circle, border: Border.all(color: unread > 0 && !mine ? scheme.primary : scheme.outlineVariant, width: 2),
      ), child: CircleAvatar(backgroundColor: scheme.primaryContainer, foregroundColor: scheme.onPrimaryContainer,
        child: mine ? const Icon(Icons.person_outline) : Text(name.isEmpty ? 'N' : String.fromCharCode(name.runes.first).toUpperCase())),
      ),
      title: Text(name),
      subtitle: Text('${row['audience']} · ${group.length} ${group.length == 1 ? 'status' : 'updates'}'),
      trailing: !mine && unread > 0 ? Text('$unread new', style: TextStyle(color: scheme.primary)) : null,
      onTap: () => _open(group),
    );
  }

  Widget _communityPane() => RefreshIndicator(onRefresh: _refreshCommunity,
    child: FutureBuilder<Map<String, dynamic>>(future: _community, builder: (context, snapshot) {
      final data = snapshot.data;
      final audiences = records(data?['audiences']);
      final choice = audiences.any((room) => room['id'] == _audience) ? _audience : '';
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final groups = <(String,String), List<Map<String, dynamic>>>{};
      if (!snapshot.hasError && _generation == widget.api.sessionGeneration) {
        for (final row in records(data?['items'])) {
          if (row['id'] is! String || row['time'] is! int || row['expires_at'] is! int || (row['expires_at'] as int) <= now) continue;
          if (choice.isNotEmpty && row['room'] != choice) continue;
          groups.putIfAbsent(('${row['room']}','${row['sender_id']}'), () => []).add(row);
        }
      }
      final ready = snapshot.connectionState == ConnectionState.done && !snapshot.hasError;
      final error = snapshot.error;
      return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        physics: const AlwaysScrollableScrollPhysics(), children: [
          if (_account == null) NuPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Sign in to see updates from your course, study centre and programme groups.'),
            if (widget.onSignIn != null) FilledButton(onPressed: _signIn, child: const Text('Sign in')),
          ]))
          else if (error is ApiException && error.code == 'COMMUNITY_RULES') NuPanel(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('Join the Student Community to view your group statuses.'),
              if (widget.onCommunity != null) FilledButton(onPressed: () async {
                await widget.onCommunity!(); await _refreshCommunity();
              }, child: const Text('Open Student Community')),
            ]))
          else if (error != null) AsyncError(error, _refreshCommunity)
          else if (!ready) const LinearProgressIndicator(semanticsLabel: 'Checking group membership')
          else ...[
            if (audiences.isEmpty) const NuPanel(child: Text('Add a course, study centre or programme to your profile to share statuses with that group.'))
            else ...[
              if(data?['posting_enabled']==false)const Text('Sharing is paused while moderation is unavailable.')
              else FilledButton.icon(onPressed: () => _compose(audiences), icon: const Icon(Icons.add_circle_outline), label: const Text('Share a status')),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(key: ValueKey(choice), initialValue: choice, isExpanded: true,
                decoration: const InputDecoration(labelText: 'Show statuses from'),
                items: [const DropdownMenuItem(value: '', child: Text('All my groups')),
                  for (final room in audiences) DropdownMenuItem(value: room['id'] as String,
                    child: Text('${room['title']}', maxLines: 1, overflow: TextOverflow.ellipsis))],
                onChanged: (value) => setState(() => _audience = value ?? '')),
            ],
            const SizedBox(height: 8),
            for (final group in groups.values.where((group) => group.first['mine'] == true)) _ring(group),
            if (groups.values.any((group) => group.first['mine'] != true && group.any((row) => !_seen.contains(row['id'])))) ...[
              const NuTitle('New statuses'),
              for (final group in groups.values.where((group) => group.first['mine'] != true && group.any((row) => !_seen.contains(row['id'])))) _ring(group),
            ],
            if (groups.values.any((group) => group.first['mine'] != true && group.every((row) => _seen.contains(row['id'])))) ...[
              const NuTitle('Viewed'),
              for (final group in groups.values.where((group) => group.first['mine'] != true && group.every((row) => _seen.contains(row['id'])))) _ring(group),
            ],
            if (groups.isEmpty && audiences.isNotEmpty) const Text('No active statuses from these groups.'),
          ],
        ]);
    }));

  @override
  Widget build(BuildContext context) => DefaultTabController(length: 2,
    initialIndex: widget.officialFirst || _account == null ? 1 : 0,
    child: NuPage(title: 'Status Views', child: Column(children: [
      const TabBar(tabs: [Tab(text: 'Community'), Tab(text: 'NOUN Update')]),
      Expanded(child: TabBarView(children: [
        _communityPane(),
        RefreshIndicator(onRefresh: _refreshOfficial, child: ListView(padding: const EdgeInsets.all(16),
          physics: const AlwaysScrollableScrollPhysics(), children: [
            StatusUpdates(feed: _official, refresh: _refreshOfficial, showLoading: true),
          ])),
      ])),
    ])));
}
