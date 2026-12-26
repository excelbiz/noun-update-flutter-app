import 'dart:async';
import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'dart:math' as math;
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api_client.dart';
import '../core/app_config.dart';
import '../core/assessments.dart';
import '../widgets/glass_components.dart';
import '../widgets/native_ui.dart';
import '../widgets/study_ui.dart';
import 'mock_dashboard.dart';

class NativeMockSetup extends StatefulWidget {
  const NativeMockSetup(
      {super.key,
      required this.api,
      required this.signedIn,
      required this.onLogin,
      this.onWallet,
      this.initialCourse});
  final ApiClient api;
  final bool signedIn;
  final String? initialCourse;
  final Future<bool> Function() onLogin;
  final VoidCallback? onWallet;
  @override
  State<NativeMockSetup> createState() => _NativeMockSetupState();
}

class _NativeMockSetupState extends State<NativeMockSetup> {
  late bool _signedIn = widget.signedIn;
  Map<String, dynamic>? _course, _active, _dashboard;
  String _mode = 'timed';
  Object? _error;
  bool _busy = false;
  bool _storageBlocked = false;
  bool _checkedInitialCourse = false;
  bool get _short => ((_course?['units'] as num?) ?? 2) <= 2;
  String get _courseTitle => _course == null
      ? 'Choose a course'
      : [
          '${_course!['code']}',
          if ('${_course!['title'] ?? ''}'.trim().isNotEmpty)
            '${_course!['title']}',
        ].join(' · ');

  @override
  void initState() {
    super.initState();
    if (_signedIn) _load();
  }

  Future<void> _load() async {
    final dashboardRequest = widget.api.getJson('/mock/dashboard').then(
      (raw) {
        final data = unpack(raw);
        return data['slot_limit'] is num ? data : null;
      },
      onError: (Object _) => null,
    );
    try {
      final data = unpack(await widget.api.getJson('/mock/active'));
      if (mounted)
        setState(() {
          _active = data['attempt'] is Map
              ? Map<String, dynamic>.from(data['attempt'] as Map)
              : null;
          _error = null;
          _storageBlocked = false;
        });
      if (mounted &&
          !_checkedInitialCourse &&
          widget.initialCourse != null &&
          _course == null) {
        final requested = exactCourseCode(widget.initialCourse);
        if (requested == null) return;
        final match = await _findCourse(requested);
        if (!mounted) return;
        setState(() {
          _checkedInitialCourse = true;
          _course ??= match;
          if (match == null && _course == null) {
            _error = ApiException(
              'No Mock E-Examination is available for $requested.',
            );
          }
        });
      }
    } catch (e) {
      if (mounted)
        setState(() {
          _error = e;
          _storageBlocked = e is ApiException && e.code == 'MOCK_STORAGE_SETUP';
        });
    }
    final dashboard = await dashboardRequest;
    if (mounted && dashboard != null) setState(() => _dashboard = dashboard);
  }

  Future<Map<String, dynamic>?> _findCourse(String code) async {
    final query = Uri(queryParameters: {'q': code}).query;
    final catalogue = unpack(await widget.api.getJson('/mock/courses?$query'));
    return records(catalogue['items'])
        .where((row) => exactCourseCode(row['code']) == code)
        .firstOrNull;
  }

  Future<void> _checkAccess() async {
    final selected = _course;
    final code = exactCourseCode(selected?['code']);
    if (code == null || _busy) return;
    setState(() => _busy = true);
    try {
      await _load();
      final updated = await _findCourse(code);
      if (mounted && identical(_course, selected)) {
        setState(() {
          _course = updated;
          _error = updated == null
              ? ApiException('This course is no longer listed for Mock e-Exam.')
              : null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _updateRegistration(String route, Map<String, dynamic> body) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = unpack(await widget.api.postJson(route, body));
      if (!mounted) return;
      final selected = _course;
      final code = exactCourseCode(selected?['code']);
      await _load();
      final refreshed = code == null ? null : await _findCourse(code);
      if (mounted && identical(_course, selected) && refreshed != null) {
        setState(() => _course = refreshed);
      }
      if (mounted && result['message'] is String) nuMessage(context, result['message']);
    } catch (error) {
      if (mounted) {
        setState(() => _error = error);
        nuMessage(context, error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _connect() async {
    if (_busy || !await _login() || !mounted) return;
    final password = await showDialog<String>(
      context: context,
      builder: (_) => const _MockConnectDialog(),
    );
    if (!mounted || password == null) return;
    await _updateRegistration('/mock/connect', {'password': password});
  }

  Future<void> _register() async {
    final course = _course;
    final semester = _dashboard?['semester'];
    if (_busy || course == null || semester is! String || semester.isEmpty) return;
    final yes = await _approve(
      'Register ${course['code']}?',
      'Use one of your course slots for the $semester Mock semester.',
      'Register course',
    );
    if (yes && mounted) {
      await _updateRegistration('/mock/register-course', {
        'course_id': course['id'],
        'semester': semester,
      });
    }
  }

  Future<void> _activate() async {
    final options = _dashboard?['payment'];
    final semester = _dashboard?['semester'];
    if (_busy || options is! Map || semester is! String || semester.isEmpty ||
        options['wallet_enabled'] != true || options['price_kobo'] is! int) return;
    final price = options['price_kobo'] as int;
    final balance = options['balance_kobo'];
    if (balance is num && balance < price && widget.onWallet != null) {
      widget.onWallet!();
      return;
    }
    final yes = await _approve(
      'Activate Mock e-Exam?',
      'Pay ${naira(price)} from your Central Wallet for $semester and register up to 13 courses.',
      'Activate with wallet',
    );
    if (yes && mounted) {
      await _updateRegistration('/mock/activate', {'semester': semester, 'price_kobo': price});
    }
  }

  Future<bool> _approve(String title, String message, String confirm) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(confirm)),
        ],
      ),
    ) ?? false;

  Future<void> _progress() async {
    if (!await _login() || !mounted) return;
    final chosen = await pushNu<Map<String, dynamic>>(
      context,
      MockDashboard(api: widget.api, onOpenHistory: _history),
    );
    if (chosen != null && mounted) setState(() => _course = chosen);
  }

  Widget _semesterCard() {
    final data = _dashboard!;
    final active = data['active'] == true;
    final linked = data['linked'] == true;
    final payment = data['payment'] as Map? ?? {};
    final price = payment['price_kobo'] ?? 150000;
    final balance = payment['balance_kobo'];
    final needsFunds = balance is num && price is num && balance < price && widget.onWallet != null;
    return Column(
      children: [
        GlassRow(
          icon: Icons.insights_outlined,
          title: 'Mock dashboard',
          subtitle: active
              ? '${data['slots_used']} / ${data['slot_limit']} courses · ${data['semester']}'
              : 'Registered courses, history and performance',
          onTap: _busy ? null : _progress,
        ),
        if (!linked)
          TextButton.icon(
            onPressed: _busy ? null : _connect,
            icon: const Icon(Icons.link_rounded),
            label: const Text('Connect website Mock account'),
          )
        else if (!active && !AppConfig.playStoreEdition && payment['wallet_enabled'] == true)
          GlassAction(
            label: needsFunds ? 'Fund wallet for Mock' : 'Activate for ${naira(price)}',
            icon: Icons.account_balance_wallet_outlined,
            onPressed: _busy ? null : _activate,
          )
        else if (!active && linked)
          Text(AppConfig.playStoreEdition ? 'No active Mock semester was found on your account.' : 'Semester activation is currently unavailable.'),
      ],
    );
  }

  Widget _lockedCourse() {
    final access = _course!['access'];
    final canPay = !AppConfig.playStoreEdition && (_dashboard?['payment'] as Map?)?['wallet_enabled'] == true;
    final (message, label, action) = switch (access) {
      'connect_mock_account' || 'verify_email' || 'match_mock_account' =>
        ('Connect the website Mock account that holds your course selections.', 'Connect website Mock account', _connect),
      'register_course' =>
        ('Register this departmental course using one of your semester slots.', 'Register course', _register),
      'course_limit' =>
        ('You have used all 13 slots for this semester. Open the dashboard to see your registered courses.', 'Open Mock dashboard', _progress),
      'activation_required' when canPay =>
        ('Activate this semester to register up to 13 courses.', 'Activate with wallet', _activate),
      'activation_unavailable' =>
        ('Mock e-Exam activation is temporarily unavailable. Check again shortly.', 'Check access again', _checkAccess),
      _ =>
        ('This course needs an active Mock semester and course registration.', 'Check access again', _checkAccess),
    };
    return StudyNotice(
      title: 'Course access required',
      message: message,
      icon: Icons.lock_outline,
      action: label,
      onTap: _busy ? null : action,
    );
  }

  Future<bool> _login() async {
    if (_signedIn) return true;
    final ok = await widget.onLogin();
    if (mounted && ok) {
      setState(() => _signedIn = true);
      await _load();
    }
    return mounted && ok;
  }

  Future<void> _choose() async {
    if (!await _login() || !mounted) return;
    final course = await pushNu<Map<String, dynamic>>(
      context,
      _MockCourseFinder(api: widget.api),
    );
    if (mounted && course != null) {
      setState(() {
        _course = course;
        if (!_storageBlocked) _error = null;
      });
    }
  }

  Future<void> _open(Map<String, dynamic> attempt) async {
    if (!mounted) return;
    if (attempt['status'] == 'finished') {
      await pushNu(context, MockResult(result: attempt));
    } else {
      final generation=widget.api.sessionGeneration;
      String? scope;
      try{scope=await widget.api.coachCacheScope(create:true);}catch(_){}
      if(!mounted||generation!=widget.api.sessionGeneration)return;
      await pushNu(context, MockQuestions(api: widget.api, attempt: attempt,draftScope:scope));
    }
    if (mounted) await _load();
  }

  Future<void> _resume() async {
    final id = _active?['id'];
    if (_busy || id is! String) return;
    setState(() => _busy = true);
    try {
      // The setup page may have been open for a while. Use the latest clock.
      final attempt = unpack(await widget.api.getJson('/mock/attempt/$id'));
      await _open(attempt);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _start() async {
    final selected = _course;
    if (_busy || selected == null || selected['available'] != true) return;
    final mode = _mode;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final attempt = unpack(
        await widget.api.postJson('/mock/start', {
          'course_id': selected['id'],
          'mode': mode,
        }),
      );
      if (!mounted) return;
      final expected = exactCourseCode(selected['code']);
      final actual = exactCourseCode(attempt['course_code']);
      if (attempt['status'] == 'active' &&
          ((expected != null && actual != expected) ||
              attempt['mode'] != mode)) {
        final existingMode = attempt['mode'] == 'timed' ? 'timed' : 'practice';
        setState(() {
          _active = attempt;
          _error = ApiException(
            'Resume and finish your ${attempt['course_code']} $existingMode attempt before starting a new exam.',
            code: 'MOCK_ACTIVE_ATTEMPT',
          );
        });
        return;
      }
      await _open(attempt);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _settings() => pushNu(
      context,
      NuPage(
          title: 'Exam settings',
          child: ListView(padding: const EdgeInsets.all(14), children: const [
            GlassRow(
                icon: Icons.timer_outlined,
                title: 'Timed exam mode',
                subtitle:
                    'Courses of 1–2 units: 70 questions in 60 minutes. Courses of 3 or more units: 100 questions in 90 minutes.'),
            GlassRow(
                icon: Icons.edit_note_rounded,
                title: 'Practice mode',
                subtitle:
                    'Work through available questions with no time limit.'),
            GlassRow(
                icon: Icons.save_outlined,
                title: 'Automatic saving',
                subtitle:
                    'Answers and your position are saved to your account while connected.'),
            GlassRow(
                icon: Icons.info_outline,
                title: 'Practice results',
                subtitle:
                    'This is independent revision practice, not an official NOUN examination.'),
          ])));
  Future<void> _history() async {
    if (!await _login() || !mounted) return;
    await pushNu(context, _MockHistory(api: widget.api, onOpen: _open));
  }

  @override
  Widget build(BuildContext context) => NuPage(
        title: 'Mock E-Exam',
        actions: [
          PopupMenuButton<String>(
            onSelected: (value) {
              switch (value) {
                case 'history':
                  unawaited(_history());
                case 'dashboard':
                  unawaited(_progress());
                default:
                  _settings();
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'dashboard', child: Text('Mock dashboard')),
              PopupMenuItem(value: 'settings', child: Text('Exam settings')),
              PopupMenuItem(value: 'history', child: Text('History')),
            ],
          ),
        ],
        child: ListView(
          padding: const EdgeInsets.fromLTRB(15, 8, 15, 24),
          children: [
            const GlassHero(
              title: 'NOUN Mock E-Exam',
              subtitle: 'Practice · Learn · Improve',
              artOnLeft: true,
              artwork: Icon(
                Icons.emoji_events_rounded,
                color: Color(0xffffd346),
                size: 52,
                shadows: [
                  Shadow(
                    color: Color(0x88012b16),
                    blurRadius: 4,
                    offset: Offset(0, 3),
                  ),
                ],
              ),
              compact: true,
            ),
            const SizedBox(height: 12),
            if (_active != null)
              GlassRow(
                icon: Icons.restore_rounded,
                title: _active!['status'] == 'active'
                    ? 'Resume your mock exam'
                    : 'View your latest result',
                subtitle: _active!['status'] == 'active'
                    ? '${_active!['course_code']} · ${_active!['mode'] == 'timed' ? 'Timed mode' : 'Practice mode'}'
                    : '${_active!['course_code']}',
                highlight: true,
                onTap: _busy ? null : _resume,
              ),
            if (_dashboard != null) _semesterCard(),
            if (_error != null) ...[
              StudyError(
                feature: 'Mock e-Exam',
                error: _error!,
                retry: _load,
                signIn: () async {
                  if (await widget.onLogin() && mounted) {
                    setState(() => _signedIn = true);
                    await _load();
                  }
                },
              ),
              if (_error is ApiException &&
                  (_error as ApiException).code == 'MOCK_BANK' &&
                  _mode == 'timed')
                TextButton(
                  onPressed: () => setState(() {
                    _mode = 'practice';
                    _error = null;
                  }),
                  child: const Text('Switch to Practice Mode'),
                ),
              const SizedBox(height: 9),
            ],
            const _MockLabel('Select Course'),
            GlassRow(
              icon: Icons.menu_book_outlined,
              title: _courseTitle,
              end: const Icon(Icons.expand_more_rounded),
              compact: true,
              onTap: _busy ? null : _choose,
            ),
            const SizedBox(height: 5),
            const _MockLabel('Mode'),
            _modeOption(
              'timed',
              'Timed (Exam Mode)',
              _course == null
                  ? '70 or 100 questions · time set by course units'
                  : _short
                      ? '70 questions · 60 minutes'
                      : '100 questions · 90 minutes',
            ),
            _modeOption(
              'practice',
              'Practice Mode',
              'No time limit · review answers at the end',
            ),
            const SizedBox(height: 10),
            if (_busy) const LinearProgressIndicator(),
            if (_course != null && _course!['available'] != true)
              _lockedCourse()
            else
              GlassAction(
                label: _busy ? 'Opening exam…' : 'Start Mock Exam',
                icon: Icons.play_arrow_rounded,
                onPressed:
                    _busy || _storageBlocked || _course?['available'] != true
                        ? null
                        : _start,
              ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _ExamShortcut(
                    Icons.settings_outlined,
                    'Settings',
                    _settings,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child:
                      _ExamShortcut(Icons.history_rounded, 'History', _history),
                ),
              ],
            ),
          ],
        ),
      );
  Widget _modeOption(String id, String title, String subtitle) {
    final selected = _mode == id;
    return Padding(
        padding: const EdgeInsets.only(bottom: 7),
        child: Semantics(
            selected: selected,
            child: GlassSurface(
                highlight: selected,
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
                onTap: _busy ? null : () => setState(() => _mode = id),
                child: Row(children: [
                  Icon(
                      selected
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      size: 23,
                      color: selected
                          ? const Color(0xff12a249)
                          : nuMuted(context)),
                  const SizedBox(width: 10),
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text(title,
                            style: const TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 14)),
                        Text(subtitle,
                            style: TextStyle(
                                color: nuMuted(context), fontSize: 12)),
                      ])),
                ]))));
  }
}

class _MockConnectDialog extends StatefulWidget {
  const _MockConnectDialog();

  @override
  State<_MockConnectDialog> createState() => _MockConnectDialogState();
}

class _MockConnectDialogState extends State<_MockConnectDialog> {
  final _password = TextEditingController();

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  void _submit() {
    if (_password.text.isNotEmpty) Navigator.pop(context, _password.text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Connect website Mock'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Enter the existing Mock password for the email on your NOUN Update account.'),
        const SizedBox(height: 10),
        TextField(
          controller: _password,
          obscureText: true,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submit(),
          decoration: const InputDecoration(labelText: 'Website Mock password'),
        ),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: _submit, child: const Text('Connect')),
    ],
  );
}

class _MockLabel extends StatelessWidget {
  const _MockLabel(this.label);
  final String label;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(label,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)));
}

class _ExamShortcut extends StatelessWidget {
  const _ExamShortcut(this.icon, this.label, this.onTap);
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => GlassSurface(
      onTap: onTap,
      radius: 10,
      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
      child: Column(children: [
        Icon(icon, color: Theme.of(context).colorScheme.primary, size: 24),
        const SizedBox(height: 4),
        Text(label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
      ]));
}

class _MockCourseFinder extends StatefulWidget {
  const _MockCourseFinder({required this.api});
  final ApiClient api;
  @override
  State<_MockCourseFinder> createState() => _MockCourseFinderState();
}

class _MockCourseFinderState extends State<_MockCourseFinder> {
  Timer? _debounce;
  String _query = '';
  late Future<Map<String, dynamic>> _data;
  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _data = widget.api
        .getJson('/mock/courses?q=${Uri.encodeQueryComponent(_query)}')
        .then(unpack);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => NuPage(
      title: 'Select Course',
      child: Column(children: [
        Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
            child: StudySearch(
                hint: 'Search course code or title',
                onChanged: (text) {
                  _query = text.trim();
                  _debounce?.cancel();
                  _debounce = Timer(const Duration(milliseconds: 320), () {
                    if (mounted) setState(_load);
                  });
                })),
        Expanded(
            child: FutureBuilder(
                future: _data,
                builder: (context, snap) {
                  if (snap.hasError)
                    return Center(
                        child: Padding(
                            padding: const EdgeInsets.all(13),
                            child: StudyError(
                                feature: 'Mock courses',
                                error: snap.error!,
                                retry: () => setState(_load))));
                  if (snap.connectionState != ConnectionState.done)
                    return const Center(child: CircularProgressIndicator());
                  final rows = records(snap.data?['items']);
                  if (rows.isEmpty)
                    return const Center(
                        child: Text('No mock courses match this search.'));
                  return ListView.builder(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 18),
                      itemCount: rows.length,
                      itemBuilder: (context, i) {
                        final row = rows[i];
                        return GlassRow(
                            icon: row['available'] == true
                                ? Icons.menu_book_outlined
                                : Icons.lock_outline,
                            title: '${row['code']}',
                            subtitle: [
                              if ('${row['title'] ?? ''}'.trim().isNotEmpty)
                                '${row['title']}',
                              if (row['available'] != true) 'Course locked',
                            ].join(' · '),
                            onTap: () => Navigator.pop(context, row));
                      });
                })),
      ]));
}

class _MockHistory extends StatelessWidget {
  const _MockHistory({required this.api, required this.onOpen});
  final ApiClient api;
  final Future<void> Function(Map<String, dynamic>) onOpen;
  @override
  Widget build(BuildContext context) => NuPage(
      title: 'Mock history',
      child: FutureBuilder(
          future: api.getJson('/mock/history').then(unpack),
          builder: (context, snap) {
            if (snap.hasError) return Center(child: Text('${snap.error}'));
            if (!snap.hasData)
              return const Center(child: CircularProgressIndicator());
            final rows = records(snap.data!['items']);
            if (rows.isEmpty)
              return const Center(child: Text('No completed Mock attempts yet.'));
            return ListView.builder(
                padding: const EdgeInsets.all(14),
                itemCount: rows.length,
                itemBuilder: (context, i) {
                  final row = rows[i];
                  final finished =
                      DateTime.tryParse('${row['finished_at']}')?.toLocal();
                  return GlassRow(
                      icon: Icons.assignment_turned_in_outlined,
                      title:
                          '${row['course_code']} · ${row['score']} / ${row['total']}',
                      subtitle: [
                        if (finished != null)
                          MaterialLocalizations.of(context)
                              .formatMediumDate(finished),
                        row['source'] == 'website' ? 'Website · ${row['mode']}' : '${row['mode']}'
                      ].join(' · '),
                      onTap: () async {
                        try {
                          final id = '${row['id']}';
                          final path = id.startsWith('site-')
                              ? '/mock/website-attempt/${id.substring(5)}'
                              : '/mock/attempt/$id';
                          await onOpen(unpack(await api.getJson(path)));
                        } catch (e) {
                          if (context.mounted) nuMessage(context, e);
                        }
                      });
                });
          }));
}

class MockQuestions extends StatefulWidget {
  const MockQuestions({super.key, required this.api, required this.attempt,this.draftScope});
  final String? draftScope;
  final ApiClient api;
  final Map<String, dynamic> attempt;
  @override
  State<MockQuestions> createState() => _MockQuestionsState();
}

class _MockQuestionsState extends State<MockQuestions> {
  late final _questions = records(widget.attempt['questions']);
  late final Map<int, String> _answers = {
    for (final e in (widget.attempt['answers'] as Map? ?? {}).entries)
      if (int.tryParse('${e.key}') != null) int.parse('${e.key}'): '${e.value}',
  };
  late final Set<int> _visited =
      (widget.attempt['visited'] as List? ?? [0]).whereType<int>().toSet();
  late int _index = (widget.attempt['current'] as int? ?? 0).clamp(
    0,
    math.max(_questions.length - 1, 0),
  );
  String? _error;
  late final _text = TextEditingController(text: _answers[_index] ?? '');
  final _remaining = ValueNotifier<int?>(null);
  Timer? _clock, _debounce;
  Future<void>? _autosave;
  bool _sending = false, _closing = false, _changed = false;
  static const _storage=FlutterSecureStorage();
  late final int _generation;
  StreamSubscription<List<ConnectivityResult>>? _connection;
  static Future<void> _disk=Future.value();
  bool _localFailure=false;
  String get _slot=>'nu_mock_${widget.draftScope}_${widget.attempt['id']}';
  void _storeDraft(String? value){
    if(widget.draftScope==null)return;
    final key=_slot;
    final payload=value==null?null:jsonEncode({'index':_index,'text':value,'base':_confirmed[_index]??''});
    _disk=_disk.then((_)=>payload==null?_storage.delete(key:key):_storage.write(key:key,value:payload))
      .catchError((Object e){if(mounted)setState(()=>_localFailure=true);});
  }
  late final Map<int,String> _confirmed;
  Future<void> _restore()async{
    try{
      await _disk;
      final raw=await _storage.read(key:_slot);
      if(!mounted||_generation!=widget.api.sessionGeneration||raw==null||_changed||_blocked||_closing)return;
      final draft=jsonDecode(raw) as Map;
      final index=draft['index'] as int;
      if(index!=_index||index>=_questions.length)return;
      final value=draft['text'] as String;
      if(value==(_answers[index]??'')){_storeDraft(null);return;}
      if(draft['base']!=(_answers[index]??'')){
        final use=await showDialog<bool>(context:context,builder:(dialog)=>AlertDialog(
          title:const Text('Two answers saved'),content:Text('Device: $value\nAccount: ${_answers[index]??''}'),
          actions:[TextButton(onPressed:()=>Navigator.pop(dialog,false),child:const Text('Keep account')),
            FilledButton(onPressed:()=>Navigator.pop(dialog,true),child:const Text('Use device'))]));
        if(!mounted||_changed||_blocked||index!=_index||_generation!=widget.api.sessionGeneration)return;
        if(use!=true){if(use==false)_storeDraft(null);return;}
      }
      setState((){_text.text=value;_setAnswer(value);});
    }catch(_){if(mounted)setState(()=>_localFailure=true);}
  }
  bool get _timed => widget.attempt['mode'] == 'timed';
  bool get _expired => _remaining.value == 0;
  bool get _blocked => _sending || _closing || _expired;
  String get _path => '/mock/attempt/${widget.attempt['id']}';
  @override
  void initState() {
    super.initState();
    _generation=widget.api.sessionGeneration;
    _confirmed=Map.of(_answers);
    if(widget.draftScope!=null){
      unawaited(_restore());
      _connection=Connectivity().onConnectivityChanged.listen((states){
        if(states.any((s)=>s!=ConnectivityResult.none)&&_changed&&_generation==widget.api.sessionGeneration)_scheduleSave();
      },onError:(Object _){});
    }
    if (!_timed) return;
    final deadline = int.tryParse('${widget.attempt['deadline']}');
    final serverNow = int.tryParse('${widget.attempt['server_now']}');
    if (deadline == null || serverNow == null) return;
    final duration = math.max(0, deadline - serverNow);
    _remaining.value = duration;
    _clock = Timer.periodic(const Duration(seconds: 1), (timer) {
      _remaining.value = math.max(0, duration - timer.tick);
      if (_expired && !_sending && !_closing) {
        timer.cancel();
        unawaited(_send(finish: true));
      }
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    _debounce?.cancel();
    _connection?.cancel();
    _remaining.dispose();
    _text.dispose();
    super.dispose();
  }

  void _setAnswer(String value) {
    if (_blocked) return;
    if (value.trim().isEmpty) {
      _answers.remove(_index);
    } else {
      _answers[_index] = value;
    }
    _changed = true;
    _storeDraft(value);
    _scheduleSave();
  }

  void _scheduleSave() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 650), _saveInBackground);
  }

  void _saveInBackground() {
    if (!mounted || _blocked || !_changed || _autosave != null) return;
    _autosave = _writeAnswer().then((saved) {
      _autosave = null;
      if (saved && mounted && !_blocked && _changed) _scheduleSave();
    });
  }

  Future<bool> _writeAnswer({int? next, bool finish = false}) async {
    if(_generation!=widget.api.sessionGeneration)return false;
    final index = _index, answer = _answers[_index] ?? '';
    try {
      final result = unpack(
        await widget.api.postJson('$_path/${finish ? 'finish' : 'save'}', {
          if (_changed && !_expired) ...{'index': index, 'answer': answer},
          if (next != null && !_expired) 'next': next,
        }),
      );
      if (!mounted) return false;
      if (result['status'] == 'finished') {
        _showResult(result);
        return true;
      }
      if (result['status'] != 'active') {
        throw const ApiException(
          'Mock e-Exam did not confirm that the answer was saved. Try again.',
        );
      }
      _confirmed[index]=answer;
      if ((_answers[index] ?? '') == answer) {
        _changed = false;
        _storeDraft(null);
      }else{_storeDraft(_answers[index]??'');}
      if (next != null || _error != null) {
        setState(() {
          _error = null;
          if (next != null && !_expired) {
            _index = next;
            _visited.add(next);
            _text.text = _answers[next] ?? '';
          }
        });
      }
      return true;
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is ApiException
              ? e.message
              : 'Could not save to your account. Reconnect and try again.',
        );
      }
      return false;
    }
  }

  void _showResult(Map<String, dynamic> result) {
    _clock?.cancel();
    _debounce?.cancel();
    setState(() => _closing = true);
    _storeDraft(null);
    final navigator = Navigator.of(context);
    final examRoute = ModalRoute.of(context);
    if (examRoute != null && !examRoute.isCurrent) {
      navigator.popUntil((route) => route == examRoute);
    }
    unawaited(
      navigator.pushReplacement<void, void>(
        MaterialPageRoute(builder: (_) => MockResult(result: result)),
      ),
    );
  }

  Future<void> _send({
    int? next,
    bool finish = false,
    bool leave = false,
  }) async {
    if (_sending || _closing) return;
    _debounce?.cancel();
    setState(() => _sending = true);
    try {
      // Finish any queued request before sending the latest edit or navigation.
      await _autosave;
      if (!mounted || _closing) return;
      final finished = finish || _expired;
      final saved = await _writeAnswer(next: next, finish: finished);
      if (mounted && !_closing && leave && saved) {
        setState(() => _closing = true);
        Navigator.pop(context);
      }
    } finally {
      if (mounted && !_closing) setState(() => _sending = false);
    }
  }

  Future<void> _navigator() async {
    if (_blocked) return;
    final next = await pushNu<int>(
      context,
      MockQuestionNavigator(
        count: _questions.length,
        current: _index,
        visited: _visited,
        answered: _answers.keys.toSet(),
      ),
    );
    if (next != null && mounted && !_closing) await _send(next: next);
  }

  Future<void> _confirm(bool leave) async {
    if (_sending || _closing) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(leave ? 'Leave this attempt?' : 'Submit your answers?'),
        content: Text(
          leave
              ? (!_timed
                  ? 'Your latest answer will be saved to your account.'
                  : 'Your answer will be saved. The countdown keeps running while you are away.')
              : 'Your server-saved answers will be marked and you can review each question.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep practising'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(leave ? 'Save & leave' : 'Submit exam'),
          ),
        ],
      ),
    );
    if (mounted && ok == true) await _send(leave: leave, finish: !leave);
  }

  String _timer(int seconds) {
    String pad(int n) => n.toString().padLeft(2, '0');
    return '${pad(seconds ~/ 3600)}:${pad(seconds ~/ 60 % 60)}:${pad(seconds % 60)}';
  }

  @override
  Widget build(BuildContext context) {
    if (_questions.isEmpty || (_timed && _remaining.value == null)) {
      return NuPage(
          title: 'Mock E-Exam',
          child: Center(
              child: Text(_questions.isEmpty
                  ? 'No questions were returned. Reopen the attempt.'
                  : 'The timed attempt has no server deadline. Reopen it from Mock e-Exam.')));
    }
    final q = _questions[_index],
        value = _answers[_index],
        scheme = Theme.of(context).colorScheme;
    final options = (q['options'] as List? ?? []).whereType<String>().toList();
    return PopScope(
        canPop: _closing,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _confirm(true);
        },
        child: NuPage(
            title: '${widget.attempt['course_code']} Mock Exam',
            actions: [
              PopupMenuButton<String>(
                  onSelected: (value) => value == 'navigator'
                      ? unawaited(_navigator())
                      : unawaited(_confirm(value == 'leave')),
                  itemBuilder: (_) => const [
                        PopupMenuItem(
                            value: 'navigator',
                            child: Text('Question Navigator')),
                        PopupMenuItem(
                            value: 'leave', child: Text('Save & leave')),
                        PopupMenuItem(
                            value: 'submit', child: Text('Submit exam'))
                      ]),
            ],
            child: Column(children: [
              Padding(
                  padding: const EdgeInsets.fromLTRB(13, 6, 13, 5),
                  child: GlassSurface(
                      highlight: true,
                      padding: const EdgeInsets.only(left: 10, right: 2),
                      child: Row(children: [
                        Icon(Icons.timer_outlined,
                            color: scheme.primary, size: 18),
                        const SizedBox(width: 6),
                        Expanded(
                            child: ValueListenableBuilder<int?>(
                                valueListenable: _remaining,
                                builder: (context, seconds, _) => Text(
                                    seconds == null
                                        ? 'Practice mode'
                                        : 'Time left ${_timer(seconds)}',
                                    style: TextStyle(
                                        color: seconds != null && seconds <= 60
                                            ? scheme.error
                                            : scheme.primary,
                                        fontWeight: FontWeight.w800,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures()
                                        ])))),
                        Text('${_index + 1} / ${_questions.length}',
                            style:
                                const TextStyle(fontWeight: FontWeight.w800)),
                        IconButton(
                            tooltip: 'Question Navigator',
                            onPressed: _blocked ? null : _navigator,
                            icon: const Icon(Icons.grid_on_rounded, size: 19)),
                      ]))),
              Expanded(
                  child: ListView(
                      key: ValueKey(_index),
                      padding: const EdgeInsets.fromLTRB(13, 4, 13, 12),
                      children: [
                    GlassSurface(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _MockLabel('Question ${_index + 1}'),
                              SelectableText('${q['text']}',
                                  style: const TextStyle(
                                      fontSize: 16, height: 1.23)),
                            ])),
                    const SizedBox(height: 8),
                    if (q['type'] == 'fill-in')
                      TextField(
                          controller: _text,
                          readOnly: _blocked,
                          inputFormatters: [
                            LengthLimitingTextInputFormatter(450)
                          ],
                          minLines: 2,
                          maxLines: 4,
                          onChanged: _setAnswer,
                          decoration: const InputDecoration(
                              labelText: 'Type your answer'))
                    else
                      for (var i = 0; i < options.length; i++)
                        Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Semantics(
                                selected: value == String.fromCharCode(97 + i),
                                child: GlassSurface(
                                    highlight:
                                        value == String.fromCharCode(97 + i),
                                    onTap: _blocked
                                        ? null
                                        : () => setState(() => _setAnswer(
                                            String.fromCharCode(97 + i))),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 10),
                                    child: Row(children: [
                                      Icon(
                                          value == String.fromCharCode(97 + i)
                                              ? Icons.check_circle_rounded
                                              : Icons.radio_button_off,
                                          size: 21,
                                          color: value ==
                                                  String.fromCharCode(97 + i)
                                              ? scheme.primary
                                              : scheme.onSurfaceVariant),
                                      const SizedBox(width: 9),
                                      Expanded(
                          child: Text(
                                              '${String.fromCharCode(65 + i)}. ${options[i]}',
                                              style: const TextStyle(
                                                  fontSize: 14))),
                                    ])))),
                    if (_error != null)
                      AsyncError(
                          _error!,
                          () => _send(finish: _expired)),
                  ])),
              if(_localFailure)const Text('Device backup unavailable. Confirm your save before leaving.'),
              if (_sending) const LinearProgressIndicator(minHeight: 2),
              Padding(
                  padding: const EdgeInsets.fromLTRB(13, 5, 13, 12),
                  child: Row(children: [
                    Expanded(
                        child: OutlinedButton.icon(
                            onPressed: _blocked || _index == 0
                                ? null
                                : () => _send(next: _index - 1),
                            icon: const Icon(Icons.chevron_left_rounded),
                            label: const Text('Prev'))),
                    const SizedBox(width: 10),
                    Expanded(
                        child: GlassAction(
                            label: _index + 1 == _questions.length
                                ? 'Finish'
                                : 'Next',
                            icon: _index + 1 == _questions.length
                                ? Icons.check
                                : Icons.chevron_right_rounded,
                            onPressed: _blocked
                                ? null
                                : () => _index + 1 == _questions.length
                                    ? _confirm(false)
                                    : _send(next: _index + 1))),
                  ])),
            ])));
  }
}

class MockQuestionNavigator extends StatelessWidget {
  const MockQuestionNavigator(
      {super.key,
      required this.count,
      required this.current,
      required this.visited,
      required this.answered});
  final int count, current;
  final Set<int> visited, answered;
  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final skipped = visited.difference(answered)..remove(current);
    final colours = [
      s.primaryContainer,
      const Color(0xff006e36),
      s.errorContainer,
      s.surface
    ];
    final names = ['Answered', 'Current', 'Skipped', 'Unopened'];
    final counts = [answered.length, 1, skipped.length, count - visited.length];
    return NuPage(
        title: 'Question Navigator',
        child: Column(children: [
          Padding(
              padding: const EdgeInsets.fromLTRB(13, 7, 13, 9),
              child: GlassSurface(
                  padding: const EdgeInsets.all(9),
                  child: Wrap(spacing: 16, runSpacing: 8, children: [
                    for (var i = 0; i < names.length; i++)
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        Container(
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(5),
                                color: colours[i],
                                border: Border.all(color: s.outlineVariant))),
                        const SizedBox(width: 5),
                        Text('${names[i]} (${counts[i]})',
                            style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w700)),
                      ]),
                  ]))),
          Expanded(
              child: GridView.builder(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 13, vertical: 3),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 5,
                      crossAxisSpacing: 6,
                      mainAxisSpacing: 6,
                      mainAxisExtent: 46),
                  itemCount: count,
                  itemBuilder: (context, i) {
                    final kind = i == current
                        ? 1
                        : answered.contains(i)
                            ? 0
                            : skipped.contains(i)
                                ? 2
                                : 3;
                    return Semantics(
                        label: 'Question ${i + 1}, ${names[kind]}',
                        selected: i == current,
                        child: ExcludeSemantics(
                            child: Material(
                                color: colours[kind],
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    side: BorderSide(color: s.outlineVariant)),
                                child: InkWell(
                                    borderRadius: BorderRadius.circular(10),
                                    onTap: () => Navigator.pop(context, i),
                                    child: Center(
                                        child: Text('${i + 1}',
                                            style: TextStyle(
                                                fontWeight: FontWeight.w800,
                                                color: kind == 1
                                                    ? Colors.white
                                                    : kind == 2
                                                        ? s.onErrorContainer
                                                        : s.onSurface)))))));
                  })),
          Padding(
              padding: const EdgeInsets.fromLTRB(13, 8, 13, 12),
              child: GlassAction(
                  label: 'Close', onPressed: () => Navigator.pop(context))),
        ]));
  }
}

class MockResult extends StatelessWidget {
  const MockResult({super.key, required this.result});
  final Map<String, dynamic> result;
  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final total = (result['total'] as num?)?.toInt() ?? 0,
        score = (result['score'] as num?)?.toInt() ?? 0,
        skipped = (result['skipped'] as num?)?.toInt() ?? 0;
    final wrong = math.max(0, total - score - skipped),
        ratio = total == 0 ? 0.0 : (score / total).clamp(0.0, 1.0);
    return NuPage(
        title: 'Mock Result',
        child: ListView(
            padding: const EdgeInsets.fromLTRB(13, 7, 13, 18),
            children: [
              GlassSurface(
                  highlight: true,
                  padding: const EdgeInsets.all(12),
                  child: Column(children: [
                    Semantics(
                        label:
                            '${(ratio * 100).round()} percent, $score of $total correct',
                        child: ExcludeSemantics(
                            child: SizedBox.square(
                                dimension: 166,
                                child: Stack(
                                    alignment: Alignment.center,
                                    children: [
                                      TweenAnimationBuilder<double>(
                                          tween: Tween(begin: 0, end: ratio),
                                          duration:
                                              MediaQuery.disableAnimationsOf(
                                                      context)
                                                  ? Duration.zero
                                                  : const Duration(
                                                      milliseconds: 450),
                                          builder: (context, value, _) =>
                                              SizedBox.expand(
                                                  child: CustomPaint(
                                                      painter: _ScoreRing(value,
                                                          s.outlineVariant)))),
                                      Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text('${(ratio * 100).round()}%',
                                                style: TextStyle(
                                                    fontSize: 42,
                                                    fontWeight: FontWeight.w800,
                                                    color: s.onPrimaryContainer,
                                                    height: 1)),
                                            Text('$score / $total',
                                                style: const TextStyle(
                                                    fontSize: 15,
                                                    fontWeight:
                                                        FontWeight.w700)),
                                          ]),
                                    ])))),
                    const SizedBox(height: 10),
                    if (result['website_saved'] is bool)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text(
                          result['website_saved'] == true
                              ? 'Saved to your website Mock dashboard.'
                              : 'Saved in the app. Website sync could not finish.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: nuMuted(context)),
                        ),
                      ),
                    GlassSurface(
                        padding: const EdgeInsets.all(11),
                        child: Column(children: [
                          Text(
                              ratio >= .8
                                  ? 'Excellent!'
                                  : ratio >= .5
                                      ? 'Keep building your confidence'
                                      : 'Every attempt is progress',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  fontSize: 17, fontWeight: FontWeight.w800)),
                          Text(
                              ratio >= .8
                                  ? 'You have a strong understanding of this course.'
                                  : 'Review the explanations and practise the topics you found difficult.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  color: nuMuted(context), fontSize: 13)),
                        ])),
                  ])),
              const SizedBox(height: 8),
              Row(children: [
                for (final item in [
                  (
                    'Correct',
                    score,
                    Icons.check_box_rounded,
                    const Color(0xff198c43)
                  ),
                  ('Wrong', wrong, Icons.cancel_rounded, s.error),
                  (
                    'Skipped',
                    skipped,
                    Icons.more_horiz_rounded,
                    const Color(0xffb98205)
                  )
                ])
                  Expanded(
                      child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: GlassSurface(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 4, vertical: 7),
                              child: Column(children: [
                                Icon(item.$3, color: item.$4, size: 22),
                                Text(item.$1,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(fontSize: 11)),
                                Text('${item.$2}',
                                    style: const TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w800)),
                              ])))),
              ]),
              const SizedBox(height: 10),
              GlassAction(
                  label: 'Review Answers',
                  onPressed: () => pushNu(
                      context, MockReview(review: records(result['review'])))),
              const SizedBox(height: 5),
              OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Retake Exam')),
            ]));
  }
}

class _ScoreRing extends CustomPainter {
  const _ScoreRing(this.value, this.track);
  final double value;
  final Color track;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(8);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 9
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(rect.center, rect.width / 2, p..color = track);
    canvas.drawArc(
        rect,
        -math.pi / 2,
        value * 2 * math.pi,
        false,
        p
          ..shader = const SweepGradient(
              transform: GradientRotation(-math.pi / 2),
              colors: [
                Color(0xff005631),
                Color(0xff17a450),
                Color(0xffe9c43a),
                Color(0xffb4d05a)
              ],
              stops: [
                0,
                .52,
                .77,
                1
              ]).createShader(rect));
  }

  @override
  bool shouldRepaint(_ScoreRing oldDelegate) =>
      oldDelegate.value != value || oldDelegate.track != track;
}

class MockReview extends StatefulWidget {
  const MockReview({super.key, required this.review});
  final List<Map<String, dynamic>> review;
  @override
  State<MockReview> createState() => _MockReviewState();
}

class _MockReviewState extends State<MockReview> {
  int _filter = 0;
  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final sets = ['', 'correct', 'incorrect', 'unanswered'];
    final rows = widget.review
        .where((q) => _filter == 0 || q['status'] == sets[_filter])
        .toList();
    return NuPage(
        title: 'Answer Review',
        child: Column(children: [
          Padding(
              padding: const EdgeInsets.fromLTRB(13, 6, 13, 8),
              child: GlassSegments(
                  labels: [
                    'All (${widget.review.length})',
                    for (final (i, label) in [
                      (1, 'Correct'),
                      (2, 'Wrong'),
                      (3, 'Skipped')
                    ])
                      '$label (${widget.review.where((q) => q['status'] == sets[i]).length})',
                  ],
                  selected: _filter,
                  onSelected: (i) => setState(() => _filter = i))),
          Expanded(
              child: rows.isEmpty
                  ? const Center(child: Text('No questions in this category.'))
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(13, 0, 13, 18),
                      itemCount: rows.length,
                      itemBuilder: (context, i) {
                        final q = rows[i], status = '${rows[i]['status']}';
                        final correct = status == 'correct',
                            skip = status == 'unanswered';
                        final tone = correct
                            ? s.primary
                            : skip
                                ? s.onSurfaceVariant
                                : s.error;
                        return Padding(
                            padding: const EdgeInsets.only(bottom: 9),
                            child: GlassSurface(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(children: [
                                        Expanded(
                                            child: Text('Q${q['number']}',
                                                style: const TextStyle(
                                                    fontSize: 16,
                                                    fontWeight:
                                                        FontWeight.w800))),
                                        Icon(
                                            correct
                                                ? Icons.check_circle_rounded
                                                : skip
                                                    ? Icons
                                                        .remove_circle_outline
                                                    : Icons.cancel_outlined,
                                            color: tone,
                                            size: 17),
                                        const SizedBox(width: 5),
                                        Text(
                                            correct
                                                ? 'Correct'
                                                : skip
                                                    ? 'Skipped'
                                                    : 'Wrong',
                                            style: TextStyle(
                                                color: tone,
                                                fontWeight: FontWeight.w800))
                                      ]),
                                      const SizedBox(height: 5),
                                      SelectableText('${q['text']}'),
                                      const SizedBox(height: 9),
                                      Text(
                                          'Your answer: ${skip ? 'No answer' : q['answer']}',
                                          style: TextStyle(
                                              color: tone,
                                              fontWeight: FontWeight.w700)),
                                      Text(
                                          'Correct answer: ${q['correct_answer']}',
                                          style: TextStyle(
                                              color: s.primary,
                                              fontWeight: FontWeight.w700)),
                                      if ('${q['explanation'] ?? ''}'
                                          .trim()
                                          .isNotEmpty) ...[
                                        const SizedBox(height: 9),
                                        GlassSurface(
                                            highlight: true,
                                            padding: const EdgeInsets.all(9),
                                            child: Row(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  const Icon(
                                                      Icons.lightbulb_rounded,
                                                      color: Color(0xffb58009),
                                                      size: 19),
                                                  const SizedBox(width: 7),
                                                  Expanded(
                                                      child: Column(
                                                          crossAxisAlignment:
                                                              CrossAxisAlignment
                                                                  .start,
                                                          children: [
                                                        const Text(
                                                            'Explanation',
                                                            style: TextStyle(
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w800)),
                                                        SelectableText(
                                                            '${q['explanation']}'),
                                                      ])),
                                                ])),
                                      ],
                                    ])));
                      })),
        ]));
  }
}
