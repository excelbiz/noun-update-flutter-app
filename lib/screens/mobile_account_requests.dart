import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../core/api_client.dart';
import '../widgets/native_ui.dart';

class ReferralPage extends StatefulWidget {
  const ReferralPage({super.key, required this.api});
  final ApiClient api;

  @override
  State<ReferralPage> createState() => _ReferralPageState();
}

class _ReferralPageState extends State<ReferralPage> {
  final _code = TextEditingController();
  late Future<Map<String, dynamic>> _status = _load();
  bool _busy = false;

  Future<Map<String, dynamic>> _load() => widget.api.getJson('/referrals').then(unpack);

  void _retry() {
    final request = _load();
    setState(() { _status = request; });
  }

  Future<void> _claim() async {
    final code = _code.text.trim().toUpperCase();
    if (!RegExp(r'^[A-F0-9]{12}$').hasMatch(code) || _busy) {
      nuMessage(context, 'Enter the 12-character code your inviter shared.');
      return;
    }
    setState(() => _busy = true);
    try {
      final data = unpack(await widget.api.postJson('/referrals/claim', {'code': code}));
      if (!mounted) return;
      setState(() => _status = Future.value(data));
      nuMessage(context, 'Invitation saved. The referral is awaiting review.');
    } catch (error) {
      if (mounted) nuMessage(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => NuPage(
    title: 'Refer & Earn',
    child: FutureBuilder<Map<String, dynamic>>(
      future: _status,
      builder: (context, snapshot) {
        if (snapshot.hasError) return Center(child: AsyncError(snapshot.error!, _retry));
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        final data = snapshot.data!;
        final invite = data['code'] as String;
        return RefreshIndicator(
          onRefresh: () async {
            final request = _load();
            setState(() => _status = request);
            try { await request; } catch (_) {}
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              const NuTitle('Invite a NOUN student'),
              NuPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Share your invite code. New students can enter it here during their first seven days. Approved rewards go to your Central Wallet.'),
                const SizedBox(height: 12),
                SelectableText(invite, style: Theme.of(context).textTheme.titleLarge),
                Wrap(spacing: 8, children: [
                  TextButton.icon(
                    icon: const Icon(Icons.copy), label: const Text('Copy code'),
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: invite));
                      if (context.mounted) nuMessage(context, 'Invite code copied.');
                    },
                  ),
                  FilledButton.icon(
                    icon: const Icon(Icons.share_outlined), label: const Text('Share invitation'),
                    onPressed: () => SharePlus.instance.share(ShareParams(
                      text: 'Join me on NOUN Update. After creating your account, open Refer & Earn and enter my invite code $invite.',
                    )),
                  ),
                ]),
              ])),
              const NuTitle('Referral activity'),
              NuPanel(child: Text('${data['invite_count'] ?? 0} invitations · ${naira(data['earned_kobo'])} credited')),
              for (final row in records(data['history']))
                ListTile(
                  leading: Icon(row['status'] == 'credited' ? Icons.verified_outlined : Icons.schedule),
                  title: Text(switch (row['status']) {
                    'credited' => '${naira(row['reward_minor'])} credited',
                    'approved' => 'Wallet credit pending',
                    'declined' => 'Referral declined',
                    _ => 'Awaiting review',
                  }),
                  subtitle: Text('${row['created_at'] ?? ''}'),
                ),
              const NuTitle('Have an invite code?'),
              if (data['claimed'] != null)
                const NuPanel(child: Text('An invitation is already attached to your account.'))
              else NuPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                TextField(
                  controller: _code, maxLength: 12, textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(labelText: 'Invite code'),
                ),
                OutlinedButton(onPressed: _busy ? null : _claim, child: const Text('Save invite code')),
              ])),
            ],
          ),
        );
      },
    ),
  );
}

class AccountDeletionPage extends StatefulWidget {
  const AccountDeletionPage({super.key, required this.api});
  final ApiClient api;

  @override
  State<AccountDeletionPage> createState() => _AccountDeletionPageState();
}

class _AccountDeletionPageState extends State<AccountDeletionPage> {
  static const _path = '/profile/deletion-request';
  late Future<Map<String, dynamic>> _request = _load();
  bool _sending = false;

  Future<Map<String, dynamic>> _load() => widget.api.getJson(_path).then(unpack);

  Future<void> _submit() async {
    final confirm = await showDialog<bool>(
      context: context, builder: (dialog) => AlertDialog(
        title: const Text('Request account deletion?'),
        content: const Text('NOUN Update will review your request. Deletion may remove access to your wallet, purchases, and saved work.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Submit request')),
        ],
      ),
    );
    if (!mounted || confirm != true || _sending) return;
    setState(() => _sending = true);
    try {
      final data = unpack(await widget.api.postJson(_path, {'confirm': true}));
      if (mounted) setState(() => _request = Future.value(data));
    } catch (error) {
      if (mounted) nuMessage(context, error);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => NuPage(
    title: 'Account deletion',
    child: FutureBuilder<Map<String, dynamic>>(
      future: _request,
      builder: (context, snapshot) {
        if (snapshot.hasError) return Center(child: AsyncError(snapshot.error!, () => setState(() => _request = _load())));
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        final row = snapshot.data!['request'];
        return ListView(padding: const EdgeInsets.all(16), children: [
          const NuPanel(child: Text('You can request deletion of your NOUN Update account and associated app data. NOUN Update may retain records needed for legal, accounting, or fraud-prevention purposes.')),
          const SizedBox(height: 12),
          if (row is Map)
            NuPanel(child: Text(switch (row['status']) {
              'processing' => 'NOUN Update is reviewing your request.',
              'completed' => 'Your deletion request was completed.',
              _ => 'Your deletion request was received.',
            }))
          else FilledButton(onPressed: _sending ? null : _submit, child: const Text('Request account deletion')),
        ]);
      },
    ),
  );
}
