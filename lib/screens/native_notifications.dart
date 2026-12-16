import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/notification_preferences.dart';
import '../core/notification_service.dart';
import '../core/published_updates.dart';
import '../widgets/glass_components.dart';
import '../widgets/native_ui.dart';
import '../widgets/published_story.dart';
import 'native_tools.dart';

class NotificationBell extends StatelessWidget {
  const NotificationBell(
      {super.key,
      required this.updates,
      required this.onTap,
      this.onDarkMasthead = false,
      this.compactDot = false});

  final PublishedUpdates updates;
  final VoidCallback onTap;
  final bool onDarkMasthead, compactDot;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: updates,
        builder: (context, _) {
          final count = updates.unreadCount;
          final theme = Theme.of(context);
          final scheme = theme.colorScheme;
          return Semantics(
            value: count == 0 ? 'No unread updates' : '$count unread updates',
            child: IconButton(
              tooltip: 'Notifications',
              onPressed: onTap,
              icon: AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                child: Badge(
                  key: ValueKey(count),
                  isLabelVisible: count > 0,
                  backgroundColor: compactDot ? scheme.error : scheme.errorContainer,
                  textColor: scheme.onErrorContainer,
                  textStyle: theme.textTheme.labelSmall
                      ?.copyWith(fontSize: 10, fontWeight: FontWeight.w800),
                  offset: const Offset(4, -4),
                  label: compactDot ? null : ExcludeSemantics(
                      child: Text(count > 99 ? '99+' : '$count')),
                  child: Icon(
                    count == 0 || compactDot
                        ? Icons.notifications_none_rounded
                        : Icons.notifications_rounded,
                    size: 23,
                    color: onDarkMasthead
                        ? (count == 0 ? Colors.white : const Color(0xffb5f9cd))
                        : (count == 0
                            ? scheme.onSurfaceVariant
                            : scheme.primary),
                  ),
                ),
              ),
            ),
          );
        },
      );
}

class NativeNotifications extends StatefulWidget {
  const NativeNotifications({
    super.key,
    required this.api,
    required this.onArticle,
    this.userId,
    this.updates,
  });

  final ApiClient api;
  final void Function(Map<String, dynamic>) onArticle;
  final String? userId;
  final PublishedUpdates? updates;

  @override
  State<NativeNotifications> createState() => _NativeNotificationsState();
}

class _NativeNotificationsState extends State<NativeNotifications> {
  String _filter = 'All';
  bool _unreadOnly = false;
  late final PublishedUpdates _updates;
  late final NotificationPreferences _preferences;

  @override
  void initState() {
    super.initState();
    _updates = widget.updates ??
        PublishedUpdates(api: widget.api, userId: widget.userId);
    // The portal already refreshes its shared inbox before opening this page.
    if (widget.updates == null) unawaited(_updates.refresh());
    _preferences =
        NotificationPreferences(api: widget.api, userId: widget.userId);
    unawaited(_preferences.load());
  }

  @override
  void dispose() {
    _preferences.dispose();
    if (widget.updates == null) _updates.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    await Future.wait([_updates.refresh(), _preferences.load()]);
  }

  Future<void> _changePreference(Future<void> Function() change) async {
    try {
      await change();
      if (mounted && _preferences.syncPending) {
        nuMessage(context,
            'Saved on this device. Notification choices will sync when you reconnect.');
      }
    } catch (_) {
      if (mounted) {
        nuMessage(
            context,
            _preferences.syncPending
                ? 'Saved on this device. Notification choices will sync when you reconnect.'
                : 'Notification preference could not be saved.');
      }
    }
  }

  Widget _preferencePanel() => ListenableBuilder(
        listenable: _preferences,
        builder: (context, _) {
          final preferences = _preferences;
          Widget setting(String title, String subtitle, bool value,
                  Future<void> Function(bool) change) =>
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(title),
                subtitle: Text(subtitle),
                value: value,
                onChanged: preferences.enabled
                    ? (v) => _changePreference(() => change(v))
                    : null,
              );
          return NuPanel(
              child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Push notification preferences',
                  style: Theme.of(context).textTheme.titleMedium),
              if (preferences.syncPending)
                const Text('Saved locally · account sync pending'),
              if (!NotificationService.pushAvailable)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                      'Study reminders can appear on this device. Remote announcements need a connected push service.'),
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Allow NOUN Update notifications'),
                subtitle: const Text('Master switch for the categories below.'),
                value: preferences.enabled,
                onChanged: (v) =>
                    _changePreference(() => preferences.change(enabled: v)),
              ),
              setting(
                  'TMA updates',
                  'TMA openings, deadlines and material changes',
                  preferences.tmas,
                  (v) => preferences.change(tmas: v)),
              setting(
                  'Examination updates',
                  'Timetable and examination notices',
                  preferences.exams,
                  (v) => preferences.change(exams: v)),
              setting('Result updates', 'Result-related notices',
                  preferences.results, (v) => preferences.change(results: v)),
              setting(
                  'Fees & registration',
                  'Fee, payment and registration notices',
                  preferences.fees,
                  (v) => preferences.change(fees: v)),
              setting(
                  'General updates',
                  'Other important NOUN Update announcements',
                  preferences.general,
                  (v) => preferences.change(general: v)),
              if (NotificationService.canRequestPermission)
                OutlinedButton.icon(
                  onPressed: !preferences.enabled
                      ? null
                      : () async {
                          final granted =
                              await NotificationService.requestPermission();
                          if (context.mounted) {
                            nuMessage(
                                context,
                                granted
                                    ? 'Device notifications are allowed.'
                                    : 'Notification permission was not granted. You can change it in device settings.');
                          }
                        },
                  icon: const Icon(Icons.notifications_active_outlined),
                  label: const Text('Allow on this device'),
                ),
              if (NotificationService.deviceAvailable)
                TextButton.icon(
                  onPressed: !preferences.enabled ? null : () async {
                    final shown = await NotificationService.testDevice();
                    if (context.mounted && !shown) {
                      nuMessage(context, 'Allow notifications for NOUN Update in your device settings.');
                    }
                  },
                  icon: const Icon(Icons.notifications_outlined),
                  label: const Text('Send a test notification'),
                ),
            ],
          ));
        },
      );

  void _openSettings() => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (context) => SafeArea(
            child: FractionallySizedBox(
          heightFactor: .84,
          child: ListView(
              padding: const EdgeInsets.all(14),
              children: [_preferencePanel()]),
        )),
      );

  String _group(PublishedPost post) {
    final date = post.publishedAt?.toLocal();
    if (date == null) return 'Earlier';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (!date.isBefore(today)) return 'Today';
    if (today.difference(date).inDays < 7) return 'This week';
    return 'Earlier';
  }

  Widget _notice(PublishedPost post) {
    final category = post.notificationCategory;
    final unread = _updates.isUnread(post);
    final scheme = Theme.of(context).colorScheme;
    final date = publishedDate(context, post.publishedAt);
    return GlassRow(
      key: ValueKey(post.key),
      icon: switch (category) {
        'Exams' => Icons.calendar_month_rounded,
        'TMAs' => Icons.assignment_outlined,
        'Results' => Icons.insights_rounded,
        'Fees' => Icons.receipt_long_outlined,
        _ => Icons.campaign_outlined,
      },
      tone: category == 'Exams' ? const Color(0xff9c6200) : null,
      title: post.title,
      subtitle: [
        if (post.excerpt.isNotEmpty) post.excerpt,
        if (date.isNotEmpty) date,
      ].join('\n'),
      end: unread
          ? Icon(Icons.circle,
              size: 8, color: scheme.primary, semanticLabel: 'Unread')
          : null,
      onTap: () {
        unawaited(_updates.markRead([post]));
        widget.onArticle(post.data);
      },
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _updates,
        builder: (context, _) {
          final rows = _updates.posts(PostSource.values);
          final shown = rows
              .where((post) =>
                  (_filter == 'All' || post.notificationCategory == _filter) &&
                  (!_unreadOnly || _updates.isUnread(post)))
              .toList();
          final unread = _updates.unreadCount;
          final loading = _updates.loading(PostSource.values);
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              key: const PageStorageKey('notifications'),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(15, 5, 15, 25),
              children: [
                Row(children: [
                  Expanded(
                      child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('$unread unread update${unread == 1 ? '' : 's'}',
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                      Text('Published updates from NOUN Update',
                          style: Theme.of(context).textTheme.bodySmall),
                    ],
                  )),
                  IconButton(
                      tooltip: 'Notification settings',
                      icon: const Icon(Icons.tune_rounded),
                      onPressed: _openSettings),
                ]),
                Wrap(spacing: 5, children: [
                  for (final category in [
                    'All',
                    'Exams',
                    'TMAs',
                    'Results',
                    'Fees',
                    'General'
                  ])
                    ChoiceChip(
                      showCheckmark: false,
                      label: Text(category),
                      selected: _filter == category,
                      onSelected: (_) => setState(() => _filter = category),
                    ),
                ]),
                Wrap(spacing: 6, children: [
                  FilterChip(
                    label: const Text('Unread only'),
                    selected: _unreadOnly,
                    onSelected: (value) => setState(() => _unreadOnly = value),
                  ),
                  TextButton(
                    onPressed:
                        unread == 0 ? null : () => _updates.markRead(rows),
                    child: const Text('Mark all read'),
                  ),
                ]),
                if (loading && rows.isEmpty)
                  const LinearProgressIndicator(minHeight: 2),
                if (_updates.failed(PostSource.values))
                  AsyncError('Some updates could not load.', _updates.refresh),
                if (!loading && shown.isEmpty)
                  NuPanel(
                      child: Text(_unreadOnly
                          ? 'You’re all caught up.'
                          : 'No published updates in this category yet.')),
                for (final group in ['Today', 'This week', 'Earlier'])
                  if (shown.any((post) => _group(post) == group)) ...[
                    Padding(
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        child: Text(group,
                            style: Theme.of(context).textTheme.labelLarge)),
                    for (final post
                        in shown.where((post) => _group(post) == group))
                      _notice(post),
                  ],
                const SizedBox(height: 8),
                GlassRow(
                  icon: Icons.calendar_month_outlined,
                  title: 'Academic dates & deadlines',
                  onTap: () => pushNu(context, NativeCalendar(widget.api)),
                ),
              ],
            ),
          );
        },
      );
}
