import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../widgets/glass_components.dart';
import '../../widgets/native_ui.dart';
import 'community_vault.dart';
import 'group_conversation.dart';

class StudentCommunity extends StatefulWidget {
  const StudentCommunity({
    super.key,
    required this.api,
    required this.accountId,
    required this.onSignIn,
  });

  final ApiClient api;
  final String? accountId;
  final Future<String?> Function() onSignIn;

  @override
  State<StudentCommunity> createState() => _StudentCommunityState();
}

class _StudentCommunityState extends State<StudentCommunity> {
  final _search = TextEditingController();
  late String? _account = widget.accountId;
  CommunityVault? _vault;
  Map<String, dynamic>? _directory;
  Object? _error;
  bool _loading = false;
  bool _offline = false;

  @override
  void initState() {
    super.initState();
    if (_account != null) unawaited(_load());
  }

  Future<void> _signIn() async {
    if (_loading) return;
    final account = await widget.onSignIn();
    if (account == null || !mounted) return;
    _account = account;
    await _load();
  }

  Future<void> _load() async {
    final account = _account;
    if (_loading || account == null) return;
    final session = widget.api.sessionGeneration;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final vault = _vault ??= await CommunityVault.open(account);
      final stored = await vault.directory();
      if (mounted && stored.isNotEmpty) setState(() => _directory = stored);
      final fresh = unpack(await widget.api.getJson('/community/rooms'));
      if (!mounted || session != widget.api.sessionGeneration) return;
      if (fresh['member_id'] != account)
        throw const ApiException('Your account changed. Open Community again.');
      await vault.saveDirectory(fresh);
      if (mounted)
        setState(() {
          _directory = fresh;
          _offline = false;
        });
    } catch (error) {
      if (!mounted || session != widget.api.sessionGeneration) return;
      setState(() {
        _error = error;
        _offline = true;
        if (error is ApiException &&
            (error.statusCode == 401 || error.statusCode == 403))
          _directory = null;
      });
    } finally {
      if (mounted) setState(() => _loading = false);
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
                              final revised = {...names}..remove(entry.key);
                              await vault.saveBlocks(revised);
                              if (context.mounted)
                                setDialogState(() => names.remove(entry.key));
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
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  IconData _icon(String kind) => switch (kind) {
    'course' => Icons.menu_book_outlined,
    'centre' => Icons.location_on_outlined,
    'programme' => Icons.school_outlined,
    _ => Icons.forum_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final directory = _directory;
    final accepted = directory?['accepted'] == true;
    final query = _search.text.trim().toLowerCase();
    final rooms = records(directory?['rooms']).where(
      (room) =>
          '${room['title']} ${room['subtitle']}'.toLowerCase().contains(query),
    );
    return NuPage(
      title: 'Student Community',
      actions: [
        if (directory != null)
          PopupMenuButton<String>(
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
              GlassSurface(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Sign in to join NOUN groups.'),
                    const SizedBox(height: 10),
                    GlassAction(label: 'Sign in', onPressed: _signIn),
                  ],
                ),
              )
            else if (_loading && directory == null)
              const Center(child: CircularProgressIndicator())
            else if (directory == null)
              AsyncError('${_error ?? 'The community could not load.'}', _load)
            else if (!accepted)
              GlassSurface(
                padding: const EdgeInsets.all(18),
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
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Offline groups and saved chats',
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                ),
              TextField(
                controller: _search,
                decoration: const InputDecoration(
                  hintText: 'Find a NOUN group',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 14),
              if (rooms.isEmpty) const Text('No groups match your search.'),
              for (final room in rooms)
                GlassRow(
                  icon: _icon('${room['kind']}'),
                  title: '${room['title']}',
                  subtitle: '${room['subtitle']}',
                  onTap: () {
                    final vault = _vault;
                    if (vault != null && _account != null) {
                      pushNu(
                        context,
                        GroupConversation(
                          api: widget.api,
                          vault: vault,
                          room: room,
                        ),
                      );
                    }
                  },
                ),
              if (records(directory['rooms']).length == 1)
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
