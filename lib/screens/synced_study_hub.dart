import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api_client.dart';
import '../core/app_config.dart';
import '../core/appearance.dart';
import '../core/study_coach_store.dart';
import '../widgets/glass_components.dart';
import '../widgets/native_ui.dart';
import '../widgets/study_ui.dart';
import 'study_review.dart';
import 'study_coach_lesson.dart';

const _studyAudio = MethodChannel('nounupdate/study_audio');
bool get _supportsAudio => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

String _requestId() {
  final random = Random.secure();
  return List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

Map<String, dynamic> _payload(Map<String, dynamic> response) =>
    response['data'] is Map ? unpack(response) : response;

String _courseQuery(String code) => Uri(queryParameters: {'code': code}).query;

class SyncedStudyHub extends StatefulWidget {
  const SyncedStudyHub({
    super.key, required this.api, required this.onSignIn, required this.signedIn,
    required this.courses, required this.onFreeTools, required this.onCourses,
  });
  final ApiClient api;
  final Future<bool> Function() onSignIn;
  final bool signedIn;
  final List<String> courses;
  final VoidCallback onFreeTools, onCourses;

  @override
  State<SyncedStudyHub> createState() => _SyncedStudyHubState();
}

class _SyncedStudyHubState extends State<SyncedStudyHub> {
  late bool _signedIn = widget.signedIn;
  late final _coach = StudyCoachStore.of(widget.api);
  late Future<Map<String, dynamic>> _account = _fetch();
  bool _busy = false;
  String? _purchaseKey;

  Future<Map<String, dynamic>> _fetch() async {
    if (!_signedIn) return {};
    final generation = widget.api.sessionGeneration;
    try {
      final account = _payload(await widget.api.getJson('/study-hub/status'));
      if (generation != widget.api.sessionGeneration) return {};
      if (account['active'] == true) {
        final data = _payload(await widget.api.getJson('/study-hub/courses'));
        if (generation != widget.api.sessionGeneration) return {};
        account['courses'] = data['items'];
        account['next'] = data['next'];
      }
      await _coach.rememberHome(account);
      return generation == widget.api.sessionGeneration ? account : {};
    } catch (error) {
      if (generation == widget.api.sessionGeneration && StudyCoachStore.temporary(error)) {
        final saved = await _coach.offlineHome();
        if (saved != null && generation == widget.api.sessionGeneration) return saved;
      }
      rethrow;
    }
  }

  Future<void> _openActivity(Map row, {bool sample = false, bool coached = false}) async {
    final module = int.tryParse('${row['module']}');
    if (module == null || module < 1) return;
    await pushNu(context, coached || row['coach_revision'] != null || sample
      ? StudyCoachLessonScreen(store: _coach, target: CoachTarget(module, sample: sample))
      : _StudyModule(api: widget.api, id: module));
    if (mounted) await _refresh();
  }

  Future<void> _refresh() async {
    final next = _fetch();
    setState(() => _account = next);
    try { await next; } catch (_) {}
  }

  Future<void> _signIn() async {
    if (await widget.onSignIn() && mounted) {
      _signedIn = true;
      await _refresh();
    }
  }

  Future<void> _connect({bool create = false}) async {
    String? password;
    if (!create) {
      password = await showDialog<String>(
        context: context, builder: (_) => const _StudyHubPassword(),
      );
      if (password == null || !mounted) return;
    }
    await _send('/study-hub/connect', {
      if (create) 'create': true else 'password': password,
    });
  }

  Future<void> _subscribe(int amount) async {
    if (AppConfig.playStoreEdition || _busy) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Activate Study Hub'),
        content: Text('Use ${naira(amount)} from your Central Wallet for 30 days of access. Renewal is manual.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: Text('Confirm ${naira(amount)}')),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    _purchaseKey ??= _requestId();
    await _send('/study-hub/subscribe', {'expected_price_kobo': amount}, key: _purchaseKey);
  }

  Future<void> _send(String path, Map<String, dynamic> data, {String? key}) async {
    if (_busy || !mounted) return;
    setState(() => _busy = true);
    final session = widget.api.sessionGeneration;
    try {
      await widget.api.postJson(path, data, idempotencyKey: key);
      if (!mounted || session != widget.api.sessionGeneration) return;
      if (key != null) _purchaseKey = null;
      await _refresh();
    } catch (error) {
      if (mounted) nuMessage(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => NuPage(
    title: 'Study Hub',
    actions: [IconButton(
      tooltip: 'Sync website Study Hub', onPressed: _busy ? null : _refresh,
      icon: const Icon(Icons.sync_rounded),
    )],
    child: FutureBuilder<Map<String, dynamic>>(
      future: _account,
      builder: (context, snapshot) {
        final ready = snapshot.connectionState == ConnectionState.done;
        final status = snapshot.data ?? {};
        final active = status['active'] == true;
        final linked = status['linked'] == true;
        final offline = status['offline'] == true;
        final sample = status['coach_sample'];
        final next = status['next'];
        final expires = DateTime.tryParse('${status['expires_at'] ?? ''}');
        final courses = <String, Map<String, dynamic>>{
          for (final code in widget.courses.where((code) => RegExp(r'^[A-Z]{2,8}[0-9]{3,4}$').hasMatch(code))) code: {},
          for (final row in records(status['courses'])) if (row['course_code'] is String)
            row['course_code'] as String: row,
        };
        final amount = status['amount_kobo'];
        return RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              const GlassHero(
                title: 'Your learning path',
                subtitle: 'Listen to a lesson, practise what you learned, and keep progressing on any device.',
                icon: Icons.route_outlined,
              ),
              if (!ready || _busy) const LinearProgressIndicator(minHeight: 2),
              if (ready && !offline && active && next is Map)
                GlassRow(icon: Icons.play_circle_outline, title: 'Continue studying',
                  subtitle: '${next['course']} · ${next['title']}', highlight: true, onTap: () => _openActivity(next)),
              if (ready && !offline && !active && sample is Map)
                GlassRow(icon: Icons.record_voice_over_outlined, title: 'Try the free Study Coach lesson',
                  subtitle: '${sample['course']} · ${sample['title']}', highlight: true,
                  onTap: () => _openActivity(sample, sample: true)),
              if (offline) ...[
                const NuTitle('Continue studying', subtitle: 'Downloaded lessons are available while your offline access lasts.'),
                for (final lesson in records(status['offline_lessons']))
                  GlassRow(icon: Icons.offline_pin_outlined, title: '${lesson['title']}', subtitle: '${lesson['course']}',
                    onTap: () => _openActivity(lesson, coached: true, sample: lesson['sample'] == true)),
                if (records(status['offline_lessons']).isEmpty)
                  const NuPanel(child: Text('Connect to open a coached lesson and keep it available offline.')),
              ],
              if (snapshot.hasError) AsyncError(snapshot.error!, _refresh)
              else if (offline) const SizedBox.shrink()
              else if (ready && !_signedIn)
                StudyNotice(title: 'Sign in to Study Hub', message: 'Use your NOUN Update account to continue your website lessons and progress.',
                  action: 'Sign in', onTap: _signIn)
              else if (ready && !linked && status['can_connect'] == false)
                StudyNotice(title: 'Add an account email', message: 'Your NOUN Update account needs an email address to connect a Study Hub profile.',
                  action: 'Refresh access', onTap: _refresh)
              else if (ready && !linked)
                NuPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Text('You’re signed in to NOUN Update. Connect your existing Study Hub profile once to bring over your membership and progress.'),
                  FilledButton(onPressed: _busy ? null : _connect, child: const Text('Connect existing profile')),
                  TextButton(onPressed: _busy ? null : () => _connect(create: true), child: const Text('Create Study Hub profile')),
                ]))
              else if (ready && !active)
                NuPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Text('An active Study Hub membership opens the interactive lessons, voice playback, and knowledge checks.'),
                  if (!AppConfig.playStoreEdition && status['wallet_ready'] == true && amount is int)
                    FilledButton.icon(onPressed: _busy ? null : () => _subscribe(amount),
                      icon: const Icon(Icons.account_balance_wallet_outlined), label: Text('${naira(amount)} for 30 days')),
                  TextButton(onPressed: _busy ? null : _refresh, child: const Text('Check my membership')),
                ]))
              else if (active) ...[
                if (expires != null)
                  GlassRow(icon: Icons.verified_outlined, title: 'Study Hub membership active',
                    subtitle: 'Access until ${MaterialLocalizations.of(context).formatMediumDate(expires.toLocal())}'),
                NuTitle('My learning paths',
                  trailing: TextButton(onPressed: widget.onCourses, child: const Text('My Courses'))),
                if (courses.isEmpty) const NuPanel(child: Text('Add a registered course to start a learning path.')),
                for (final course in courses.entries)
                  GlassRow(
                    icon: Icons.school_outlined, title: course.key,
                    subtitle: course.value.isEmpty ? 'Continue with the published course path'
                        : '${course.value['completed']} of ${course.value['total']} activities completed',
                    onTap: () async {
                      await pushNu(context, _StudyCoursePath(api: widget.api, course: course.key));
                      if (mounted) await _refresh();
                    },
                  ),
                GlassRow(icon: Icons.insights_outlined, title: 'Study Hub analytics', onTap: () =>
                  pushNu(context, _StudyHubAnalytics(api: widget.api))),
                GlassRow(icon: Icons.style_outlined, title: 'Flashcards and spaced review',
                  onTap: () => pushNu(context, WebsiteFlashcards(api: widget.api))),
                GlassRow(icon: Icons.replay_rounded, title: 'Mistake Notebook',
                  onTap: () => pushNu(context, WebsiteMistakeNotebook(api: widget.api))),
              ],
              const SizedBox(height: 10),
              if (sample is Map)
                TextButton.icon(onPressed: () async {
                  try {
                    await _coach.clearAudio();
                    if (context.mounted) nuMessage(context, 'Downloaded coach audio cleared.');
                  } catch (error) {
                    if (context.mounted) nuMessage(context, error);
                  }
                }, icon: const Icon(Icons.delete_outline), label: const Text('Clear downloaded coach audio')),
              GlassRow(icon: Icons.checklist_rounded, title: 'Daily Study Tools',
                subtitle: 'Use your daily study plan, recall notes, and revision shortcuts', onTap: widget.onFreeTools),
            ],
          ),
        );
      },
    ),
  );
}

class _StudyHubPassword extends StatefulWidget {
  const _StudyHubPassword();
  @override
  State<_StudyHubPassword> createState() => _StudyHubPasswordState();
}

class _StudyHubPasswordState extends State<_StudyHubPassword> {
  final _password = TextEditingController();
  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Connect Study Hub'),
    content: TextField(controller: _password, autofocus: true, obscureText: true,
      decoration: const InputDecoration(labelText: 'Website Study Hub password'),
      onSubmitted: (value) { if (value.isNotEmpty) Navigator.pop(context, value); }),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: () {
        if (_password.text.isNotEmpty) Navigator.pop(context, _password.text);
      }, child: const Text('Connect')),
    ],
  );
}

class _StudyCoursePath extends StatefulWidget {
  const _StudyCoursePath({required this.api, required this.course});
  final ApiClient api;
  final String course;
  @override
  State<_StudyCoursePath> createState() => _StudyCoursePathState();
}

class _StudyCoursePathState extends State<_StudyCoursePath> {
  late Future<Map<String, dynamic>> _path = _load();
  bool _generating = false;
  String get _query => _courseQuery(widget.course);

  Future<Map<String, dynamic>> _load() async =>
      _payload(await widget.api.getJson('/study-hub/path?$_query'));

  Future<void> _generate() async {
    if (_generating) return;
    setState(() => _generating = true);
    try {
      final response = await widget.api.postJson('/study-hub/generate?$_query', {});
      if (!mounted) return;
      if (response['generation_complete'] == true) nuMessage(context, 'You have reached the end of the available course path.');
      setState(() => _path = _load());
    } catch (error) {
      if (mounted) nuMessage(context, error);
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  @override
  Widget build(BuildContext context) => NuPage(
    title: '${widget.course} Learning Path',
    actions: [IconButton(tooltip: 'Review course flashcards', icon: const Icon(Icons.style_outlined),
      onPressed: () => pushNu(context, WebsiteFlashcards(api: widget.api, course: widget.course)))],
    child: FutureBuilder<Map<String, dynamic>>(
      future: _path,
      builder: (context, snapshot) {
        if (snapshot.hasError) return Center(child: AsyncError(snapshot.error!, () => setState(() => _path = _load())));
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        final data = snapshot.data!;
        final game = data['game'] as Map? ?? {};
        final activities = records(data['modules']);
        bool complete(Map<String, dynamic> row) => row['complete'] == 1 || row['complete'] == true || row['complete'] == '1';
        final next = activities.indexWhere((activity) => !complete(activity));
        final completed = activities.where(complete).length;
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 26),
          itemCount: activities.length + 2,
          itemBuilder: (context, index) {
            if (index == 0) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              GlassHero(title: '${game['title'] ?? 'Keep learning'}',
                subtitle: 'Level ${game['level'] ?? 1} · ${game['total_xp'] ?? 0} XP · ${data['streak'] ?? 0} day streak',
                icon: Icons.emoji_events_outlined, compact: true),
              Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: LinearProgressIndicator(
                value: activities.isEmpty ? 0 : completed / activities.length,
                semanticsLabel: '$completed of ${activities.length} activities completed',
              )),
            ]);
            if (index == activities.length + 1) return Column(children: [
              if (activities.isEmpty) const NuPanel(child: Text('This course has no published learning activities yet.')),
              if (next < 0) OutlinedButton.icon(onPressed: _generating ? null : _generate,
                icon: const Icon(Icons.auto_stories_outlined),
                label: Text(_generating ? 'Preparing lessons…' : activities.isEmpty ? 'Prepare course lessons' : 'Prepare next lessons')),
            ]);
            final activity = activities[index - 1];
            final done = complete(activity), available = done || next == index - 1;
            final quiz = activity['type'] == 'quiz';
            final coached = activity['coach_revision'] != null;
            final id = int.tryParse('${activity['id']}');
            return Padding(
              padding: EdgeInsetsDirectional.only(start: (index % 2) * 14, bottom: 8),
              child: GlassRow(
                icon: done ? Icons.check_circle_outline : available
                    ? quiz ? Icons.psychology_outlined : Icons.play_lesson_outlined : Icons.lock_outline,
                title: '${activity['title'] ?? (quiz ? 'Knowledge check' : 'Lesson')}',
                subtitle: done ? 'Completed' : quiz ? 'Knowledge check' : coached ? 'Coached lesson' : 'Listen or read',
                highlight: available && !done,
                onTap: !available || id == null ? null : () async {
                  await pushNu(context, coached
                    ? StudyCoachLessonScreen(store: StudyCoachStore.of(widget.api), target: CoachTarget(id))
                    : _StudyModule(api: widget.api, id: id));
                  if (mounted) setState(() => _path = _load());
                },
              ),
            );
          },
        );
      },
    ),
  );
}

class _StudyModule extends StatefulWidget {
  const _StudyModule({required this.api, required this.id});
  final ApiClient api;
  final int id;
  @override
  State<_StudyModule> createState() => _StudyModuleState();
}

class _StudyModuleState extends State<_StudyModule> {
  late Future<Map<String, dynamic>> _module = _load();
  bool _sounds = false, _busy = false;
  String? _selected, _key;
  Map<String, dynamic>? _result;

  Future<Map<String, dynamic>> _load() async =>
      _payload(await widget.api.getJson('/study-hub/module?module=${widget.id}'));

  @override
  void initState() {
    super.initState();
    unawaited(_loadSound());
  }

  Future<void> _loadSound() async {
    try {
      final saved = (await SharedPreferences.getInstance()).getBool('nu-learning-sounds') ?? true;
      if (mounted) setState(() => _sounds = saved);
    } catch (_) {}
  }

  Future<void> _toggleSound() async {
    final active = !_sounds;
    setState(() => _sounds = active);
    await (await SharedPreferences.getInstance()).setBool('nu-learning-sounds', active);
  }

  Future<void> _say(String text) async {
    try {
      final ready = await _studyAudio.invokeMethod<bool>('speak', text);
      if (ready != true && mounted) nuMessage(context, 'Install an offline English voice in Android Text-to-speech settings.');
    } catch (_) {
      if (mounted) nuMessage(context, 'Voice playback is unavailable on this device.');
    }
  }

  Future<void> _stopSpeech() async {
    if (!_supportsAudio) return;
    try { await _studyAudio.invokeMethod<void>('stop'); } catch (_) {}
  }

  Future<void> _finish({String? answer}) async {
    if (_busy || _result?['completed'] == true) return;
    if (_selected != answer) _key = null;
    setState(() { _busy = true; _selected = answer; _key ??= _requestId(); });
    try {
      final response = await widget.api.postJson('/study-hub/complete?module=${widget.id}',
          {'request_id': _key, if (answer != null) 'answer': answer});
      if (!mounted) return;
      final result = _payload(response);
      setState(() { _result = result; _key = null; });
      if (_supportsAudio && _sounds) {
        await _studyAudio.invokeMethod<void>('cue', result['correct'] != false);
      }
      if (result['completed'] == true && Appearance.instance.hapticFeedback) {
        unawaited(HapticFeedback.lightImpact());
      }
    } catch (error) {
      if (mounted) nuMessage(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    unawaited(_stopSpeech());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => NuPage(
    title: 'Learning activity',
    actions: [
      if (_supportsAudio) IconButton(tooltip: _sounds ? 'Mute learning sounds' : 'Enable learning sounds',
        onPressed: _toggleSound, icon: Icon(_sounds ? Icons.volume_up_outlined : Icons.volume_off_outlined)),
    ],
    child: FutureBuilder<Map<String, dynamic>>(
      future: _module,
      builder: (context, snapshot) {
        if (snapshot.hasError) return Center(child: AsyncError(snapshot.error!, () => setState(() => _module = _load())));
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        final module = snapshot.data!;
        final quiz = module['type'] == 'quiz';
        final lesson = module['lesson'] as Map? ?? {};
        final copy = '${lesson['explanation'] ?? lesson['summary'] ?? lesson['text'] ?? ''}'.trim();
        final done = _result?['completed'] == true || module['completed'] == true;
        final title = '${module['title'] ?? 'Learning activity'}';
        final narration = quiz ? '${module['question'] ?? ''}' : '$title. $copy';
        final highlights = lesson['key_points'] as List? ?? [];
        return ListView(padding: const EdgeInsets.fromLTRB(16, 10, 16, 26), children: [
          GlassHero(title: title, subtitle: quiz ? 'Knowledge check' : 'Course lesson',
            icon: quiz ? Icons.psychology_outlined : Icons.auto_stories_outlined, compact: true),
          if (_supportsAudio && narration.trim().isNotEmpty)
            Wrap(children: [
              TextButton.icon(onPressed: () => _say(narration), icon: const Icon(Icons.play_arrow_rounded), label: const Text('Listen')),
              TextButton.icon(onPressed: _stopSpeech, icon: const Icon(Icons.stop), label: const Text('Stop voice')),
            ]),
          if (quiz) ...[
            NuTitle('${module['question'] ?? 'Question unavailable'}'),
            for (final option in (module['options'] as List? ?? []).whereType<String>())
              Padding(padding: const EdgeInsets.only(bottom: 7), child: OutlinedButton(
                onPressed: _busy || _result?['completed'] == true ? null : () => _finish(answer: option),
                child: Align(alignment: AlignmentDirectional.centerStart, child: Text(option)),
              )),
          ] else ...[
            if (copy.isNotEmpty) NuPanel(child: Text(copy, style: const TextStyle(height: 1.55))),
            if (highlights.isNotEmpty)
              NuPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const NuTitle('Key points'),
                for (final point in highlights.whereType<String>()) Text('• $point'),
              ])),
            for (final section in const {
              'why_it_matters': 'Why it matters', 'example': 'Example', 'exam_tip': 'Exam focus',
              'takeaway': 'Key takeaway', 'quick_recall': 'Pause and recall',
            }.entries)
              if (lesson[section.key] case final String value when value.trim().isNotEmpty)
                NuPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [NuTitle(section.value), Text(value)])),
            if (!done && copy.isNotEmpty)
              FilledButton(onPressed: _busy ? null : _finish, child: const Text('Complete lesson')),
          ],
          if (_busy) const LinearProgressIndicator(minHeight: 2),
          if (_result != null)
            GlassRow(
              icon: _result!['correct'] == false ? Icons.replay_rounded : Icons.verified_outlined,
              title: _result!['correct'] == false ? 'Try another answer' :
                _result!['points_awarded'] == 15 ? 'Activity completed · +15 XP' : 'Activity completed',
              subtitle: '${_result!['explanation'] ?? ''}'.trim().isNotEmpty
                  ? '${_result!['explanation']}' : 'Progress synced with your Study Hub account.',
            ),
          if (done)
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Back to learning path')),
        ]);
      },
    ),
  );
}

class _StudyHubAnalytics extends StatefulWidget {
  const _StudyHubAnalytics({required this.api});
  final ApiClient api;
  @override
  State<_StudyHubAnalytics> createState() => _StudyHubAnalyticsState();
}

class _StudyHubAnalyticsState extends State<_StudyHubAnalytics> {
  late Future<Map<String, dynamic>> _analytics = _load();
  Future<Map<String, dynamic>> _load() => widget.api.getJson('/study-hub/analytics');

  @override
  Widget build(BuildContext context) => NuPage(
    title: 'Study Hub analytics',
    child: FutureBuilder<Map<String, dynamic>>(
      future: _analytics,
      builder: (context, snapshot) {
        if (snapshot.hasError) return Center(child: AsyncError(snapshot.error!, () => setState(() => _analytics = _load())));
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        final data = snapshot.data!['analytics'] as Map? ?? {};
        final rows = records(data['performance_by_course']);
        return ListView(padding: const EdgeInsets.all(16), children: [
          const NuTitle('Progress by course'),
          if (rows.isEmpty) const NuPanel(child: Text('Complete a lesson or knowledge check to see your progress here.')),
          for (final item in rows) GlassRow(
            icon: Icons.insights_outlined, title: '${item['course_code']}',
            subtitle: '${item['modules_completed']} activities · ${item['quizzes_completed']} knowledge checks',
          ),
        ]);
      },
    ),
  );
}
