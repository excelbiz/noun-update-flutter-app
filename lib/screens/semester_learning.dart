import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import '../core/app_support.dart';
import 'package:video_player/video_player.dart';
import '../core/api_client.dart';
import '../core/app_config.dart';
import '../core/semester_video_store.dart';
import '../core/study_coach_store.dart';
import '../widgets/native_ui.dart';
import 'study_arena.dart';
import 'free_lecture_centre.dart';

/// Quote and display only the current server-provided price.
String? semesterPriceLabel(Object? raw) {
  final kobo = raw is int ? raw : int.tryParse(raw?.toString() ?? '');
  if (kobo == null || kobo <= 0 || kobo % 100 != 0) return null;
  final digits = (kobo ~/ 100).toString();
  return '₦' + digits.replaceAllMapped(RegExp(r'(?<=\d)(?=(\d{3})+$)'), (_) => ',');
}

class SemesterLearningScreen extends StatefulWidget {
  const SemesterLearningScreen({super.key, required this.api, this.onSignIn, this.legacy, this.legacyBuilder, this.lectureOnly=false, this.onCourses, this.refreshCourses, this.currentCourses, this.currentSemester});
  final ApiClient api;
  final Future<bool> Function()? onSignIn;
  final Widget? legacy;
  final Widget Function(List<String>,String)? legacyBuilder;
  final Future<void> Function()? refreshCourses;
  final List<String>? Function()? currentCourses;
  final String? Function()? currentSemester;
  final bool lectureOnly;
  final Future<void> Function()? onCourses;
  @override
  State<SemesterLearningScreen> createState() => _SemesterLearningScreenState();
}
class _SemesterLearningScreenState extends State<SemesterLearningScreen>
    with WidgetsBindingObserver {
  final store = const SemesterVideoStore();
  Map<String, dynamic>? status;
  List<Map<String, dynamic>> lessons = [], downloads = [];
  String? error, downloading, libraryError;
  bool busy = false;
  Timer? _periodPoll;
  double? fraction;
  Map<String, dynamic> data(Map<String, dynamic> r) => Map<String, dynamic>.from(r['data'] as Map);
  List<Map<String, dynamic>> rows(Object? v) => v is List
      ? v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : [];
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    refresh();
    _periodPoll=Timer.periodic(const Duration(minutes:1),(_){if(WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed&&!busy&&downloading==null)refresh();});
  }
  @override
  void dispose() { _periodPoll?.cancel(); WidgetsBinding.instance.removeObserver(this); super.dispose(); }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !busy && downloading == null) refresh();
  }
  Future<List<Map<String, dynamic>>> savedVideos() async {
    try { return await store.list(); } catch (_) { return []; }
  }
  Future<void> loadSavedFor(Map<String, dynamic>? current) async {
    try {
      if (current != null) await store.rememberAccount(current['account_id'].toString());
      final saved = await savedVideos();
      if (!mounted || !identical(status, current)) return;
      setState(() {
        downloads = current == null ? saved.where((item)=>widget.currentSemester?.call()!=null&&item['semester']==widget.currentSemester?.call()&&(widget.currentCourses?.call()?.contains(item['course_code'])??false)).toList() : saved.where((item) =>
          current['active'] == true && item['semester'] == current['semester'] &&
          current['courses'] is List && (current['courses'] as List).contains(item['course_code'])).toList();
      });
    } catch (_) {
      // Offline storage cannot block the online lesson catalogue.
    }
  }
  Future<void> refresh() async {
    if (busy) return;
    setState(() { busy = true; error = null; libraryError = null; });
    try {
      try{await widget.refreshCourses?.call();}catch(_){}
      final current = data(await widget.api.getJson('/semester-learning/status'));
      final local=widget.currentCourses?.call();
      if(local!=null&&widget.currentSemester?.call()==current['semester']){current['courses']=(current['courses'] as List? ?? []).where((code)=>local.contains(code)).toList();}
      if (!mounted) return;
      // The subscription and course workspace remain usable even if the optional
      // private lecture list is temporarily unavailable. Free YouTube is separate.
      setState(() { status = current; lessons = []; downloads = []; });
      unawaited(loadSavedFor(current));
      if (current['active'] == true) {
        try {
          final library = data(await widget.api.getJson('/semester-learning/lessons?hosted=1'));
          if (!mounted) return;
          if (current['semester'] != library['semester']) {
            setState(() { status = null; downloads = []; error = 'The semester changed. Refresh to continue.'; });
            return;
          }
          setState(() { lessons = rows(library['items']); });
        } catch (_) {
          if (mounted) setState(() { libraryError = 'Private lectures could not load. Free YouTube lectures and other Study Hub tools remain available.'; });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() { status = null; lessons = []; downloads = []; error = studentMessage(e); });
        if(StudyCoachStore.temporary(e))unawaited(loadSavedFor(null));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
  Future<void> selectCourses() async {
    final current = status;
    if (current == null) return;
    if(widget.onCourses!=null){await widget.onCourses!();if(mounted)await refresh();return;}
    final saved = await pushNu<bool>(context, _CourseSelection(api: widget.api,
      semester: current['semester'].toString(), initial: List<String>.from(current['courses'] as List),
      onRequest: (code) => requestResource(code)));
    if (saved == true && mounted) await refresh();
  }
  Future<void> activateLearning() async {
    final current = status;
    if (current == null || busy || AppConfig.playStoreEdition) return;
    final price = semesterPriceLabel(current['price_kobo']);
    if (price == null) { nuMessage(context, 'The semester price could not be verified. Refresh and try again.'); return; }
    final confirm = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Activate Study Hub'),
      content: Text('Pay $price from your Central Wallet for ' + current['semester'].toString() +
          '? Access lasts while this semester is active. Free YouTube lectures do not require this payment.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text('Confirm $price')),
      ],
    ));
    if (confirm != true || !mounted || !identical(status,current) || busy) return;
    setState(() => busy = true);
    try {
      await widget.api.postJson('/semester-learning/activate', {
        'semester': current['semester'], 'price_kobo': int.parse(current['price_kobo'].toString()),
      }, idempotencyKey: coachRequestId());
    } catch (e) {
      if (mounted) nuMessage(context, studentMessage(e));
    } finally {
      if (mounted) { setState(() => busy = false); await refresh(); }
    }
  }
  Future<void> requestResource([String initial = '']) async {
    final current = status;
    if (current == null) return;
    final input = TextEditingController(text: initial);
    final code = await showDialog<String>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Request a lecture'),
      content: TextField(controller: input, textCapitalization: TextCapitalization.characters,
        decoration: const InputDecoration(labelText: 'Course code', hintText: 'PHS401')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, input.text.trim().toUpperCase()),
          child: const Text('Continue')),
      ],
    ));
    input.dispose();
    if (code == null || !mounted) return;
    if (!RegExp(r'^[A-Z]{2,8}[0-9]{3,4}$').hasMatch(code)) {
      nuMessage(context, 'Enter a valid course code.'); return;
    }
    try {
      await widget.api.postJson('/semester-learning/request', {'semester': current['semester'], 'course': code});
      if (!mounted) return;
      final contact = await SupportConfiguration.load(widget.api);
      if (!mounted) return;
      final opened = await contact.openWhatsApp(
        'Hello NOUN Update Support, I request a Study Hub lecture for ' + code +
            ' in ' + current['semester'].toString() + '. Request from NOUN Update Mobile App. Please let me know when it is available.');
      if (!opened && mounted) nuMessage(context, 'Request recorded. WhatsApp could not be opened.');
    } catch (e) {
      if (mounted) nuMessage(context, studentMessage(e));
    }
  }
  Future<void> saveVideo(Map<String, dynamic> lesson) async {
    final current = status;
    if (current == null || downloading != null) return;
    final expires = DateTime.tryParse(current['offline_until'].toString());
    if (expires == null) return;
    setState(() { downloading = lesson['id'].toString(); fraction = null; });
    try {
      await store.save(widget.api, current['account_id'].toString(), current['semester'].toString(),
        lesson, expires, (count, total) {
          if (mounted && total != null && total > 0) setState(() => fraction = count / total);
        });
      await loadSavedFor(current);
    } catch (e) {
      if (mounted) nuMessage(context, studentMessage(e, fallback: 'Download failed. Check connection and storage.'));
    } finally {
      if (mounted) setState(() { downloading = null; fraction = null; });
    }
  }
  Future<void> play(Map<String, dynamic> lesson, {bool offline = false}) async {
    await pushNu(context, _LecturePlayer(api: widget.api, lesson: lesson,
      semester: offline ? lesson['semester'].toString() : status?['semester'].toString() ?? '', offline: offline));
  }
  Future<void> openFreeLectures([String? code]) async {
    final codes = status?['courses'];
    await pushNu(context, FreeLectureCentre(api: widget.api, initialCourse: code,
      currentCourses: codes is List ? List<String>.from(codes) : const []));
  }
  Future<void> remove(Map<String, dynamic> item) async {
    await store.remove(item);
    await loadSavedFor(status);
  }
  @override
  Widget build(BuildContext context) {
    final current = status;
    final active = current?['active'] == true;
    final price = semesterPriceLabel(current?['price_kobo']);
    final chosen = current?['courses'] is List ? List<String>.from(current!['courses'] as List) : <String>[];
    return NuPage(title: widget.lectureOnly?'Lecture Centre':'Semester Study Hub', actions: [
      IconButton(onPressed: busy ? null : refresh, icon: const Icon(Icons.refresh), tooltip: 'Refresh'),
    ], child: ListView(padding: const EdgeInsets.all(16), children: [
      Text(widget.lectureOnly?'Your semester lecture library':'Learn your semester courses', style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 8),
      NuPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const NuTitle('Free lecture videos', subtitle: 'Learn with NOUN Update on YouTube. No Study Hub subscription needed. Internet required.'),
        FilledButton.tonalIcon(onPressed: () => openFreeLectures(),
          icon: const Icon(Icons.ondemand_video_outlined), label: const Text('Open Lecture Centre')),
      ])),
      if (busy) const LinearProgressIndicator(),
      if (error != null) ...[
        Text(error!),
        if (widget.onSignIn != null) TextButton(onPressed: () async {
          if (await widget.onSignIn!() && mounted) await refresh();
        }, child: const Text('Sign in')),
      ],
      if (current != null) ...[
        Text('Active semester · ' + current['semester'].toString()),
        const SizedBox(height: 12),
        FilledButton.tonalIcon(onPressed: selectCourses, icon: const Icon(Icons.school_outlined),
          label: Text('Select my courses (' + chosen.length.toString() + ')')),
        if (!active) ...[
          const SizedBox(height: 12),
          Text(price == null ? 'Refresh to check the semester activation price.' :
            'Activate Study Hub for $price per semester: course pathways, practice, flashcards, progress and Study Arena.'),
          if (!AppConfig.playStoreEdition)
            FilledButton(onPressed: busy || price == null ? null : activateLearning, child: Text(price == null ? 'Price unavailable' : 'Activate Study Hub · $price'))
          else const Text('Sign in with an account that already has semester access.'),
          if (chosen.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('Free lectures for my courses', style: Theme.of(context).textTheme.titleMedium),
            for (final code in chosen)
              ListTile(leading: const Icon(Icons.ondemand_video_outlined), title: Text(code),
                subtitle: const Text('Watch free course lectures'), trailing: const Icon(Icons.chevron_right),
                onTap: () => openFreeLectures(code)),
          ],
        ] else ...[
          const SizedBox(height: 14),
          if(!widget.lectureOnly && (widget.legacyBuilder!=null||widget.legacy!=null))
            NuPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              const NuTitle('Your learning journey',subtitle:'Follow a course pathway, practise with short activities and review your progress.'),
              FilledButton.icon(
                onPressed:chosen.isEmpty?null:()=>pushNu(context,widget.legacyBuilder?.call(chosen,'${current['semester']}')??widget.legacy!),
                icon:const Icon(Icons.school_rounded),label:const Text('Study Hub activities')),
            ])),
          if(!widget.lectureOnly&&chosen.isNotEmpty&&current['account_id']!=null)
            NuPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              const NuTitle('Study Arena',subtitle:'Challenge online course mates, climb 15 ranks and earn game XP.'),
              FilledButton.tonalIcon(icon:const Icon(Icons.sports_esports_rounded),label:const Text('Enter Study Arena'),
                onPressed:()=>pushNu(context,StudyArenaPage(api:widget.api,accountId:'${current['account_id']}',
                  semester:'${current['semester']}',courses:chosen))),
            ])),
          Text('My semester lectures', style: Theme.of(context).textTheme.titleLarge),
          if (libraryError != null) Text(libraryError!),
          if (chosen.isEmpty) const Text('Select your registered courses to see available lectures.'),
          for (final code in chosen) ...[
            Padding(padding: const EdgeInsets.only(top: 14, bottom: 4),
              child: Text(code, style: Theme.of(context).textTheme.titleMedium)),
            if(!widget.lectureOnly && widget.legacyBuilder!=null)
              OutlinedButton.icon(onPressed:()=>pushNu(context,widget.legacyBuilder!.call([code],'${current['semester']}')),
                icon:const Icon(Icons.route_outlined),label:Text('Learn and practise $code')),
            OutlinedButton.icon(onPressed: () => openFreeLectures(code),
              icon: const Icon(Icons.ondemand_video_outlined), label: Text('Watch $code on YouTube · Free')),
            if (!lessons.any((row) => row['course_code'] == code))
              TextButton.icon(onPressed:()=>requestResource(code),icon:const Icon(Icons.support_agent),
                label:const Text('Missing a lecture? Request this course')),
            for (final row in lessons.where((l) => l['course_code'] == code))
              ListTile(leading: const Icon(Icons.play_circle_outline),
                title: Text(row['title'].toString()),
                subtitle: Text('Module ' + row['module_number'].toString() + ' · Unit ' + row['unit_number'].toString() +
                  (row['provider']=='cloudflare' ? ' · Stream online' : '') +
                  (row['best_correct'].toString() == '1' ? ' · Knowledge check passed' : '')),
                onTap: () => play(row),
                trailing: row['provider'] != 'cloudflare' && row['offline_allowed'].toString() == '1'
                  ? IconButton(tooltip: 'Save offline', onPressed: downloading == null ? () => saveVideo(row) : null,
                    icon: const Icon(Icons.download_outlined)) : null),
          ],
        ],
        TextButton.icon(onPressed: requestResource, icon: const Icon(Icons.support_agent),
          label: const Text('Request a missing resource on WhatsApp')),
      ],
      if (downloading != null) ...[
        Text('Saving lecture ' + downloading!), LinearProgressIndicator(value: fraction),
      ],
      const Divider(height: 32),
      Text('Saved private lectures', style: Theme.of(context).textTheme.titleLarge),
      const Text('YouTube videos stream online; only supported private videos can be saved on this device.'),
      if (downloads.isEmpty) const Text('No offline lectures saved on this account.'),
      for (final item in downloads)
        ListTile(leading: const Icon(Icons.offline_pin_outlined), title: Text(item['title'].toString()),
          subtitle: Text(item['course_code'].toString() + ' · ' + item['semester'].toString()),
          onTap: () => play(item, offline: true),
          trailing: IconButton(tooltip: 'Remove download', icon: const Icon(Icons.delete_outline),
            onPressed: () => remove(item))),
    ]));
  }
}
class _CourseSelection extends StatefulWidget {
  const _CourseSelection({required this.api, required this.semester, required this.initial, required this.onRequest});
  final Future<void> Function(String) onRequest;
  final ApiClient api;
  final String semester;
  final List<String> initial;
  @override
  State<_CourseSelection> createState() => _CourseSelectionState();
}
class _CourseSelectionState extends State<_CourseSelection> {
  late final selected = widget.initial.toSet();
  final query = TextEditingController();
  List<Map<String, dynamic>> items = [];
  String? error;
  bool busy = false;
  int request = 0;
  @override
  void initState() { super.initState(); search(); }
  @override
  void dispose() { query.dispose(); super.dispose(); }
  Future<void> search() async {
    final generation = ++request;
    setState(() { busy = true; error = null; });
    try {
      final response = await widget.api.getJson('/semester-learning/catalogue?q=' + Uri.encodeQueryComponent(query.text.trim()));
      final data = response['data'] as Map;
      final found = (data['items'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      if (mounted && request == generation) setState(() => items = found);
    } catch (e) {
      if (mounted && request == generation) setState(() => error = studentMessage(e));
    } finally {
      if (mounted && request == generation) setState(() => busy = false);
    }
  }
  Future<void> save() async {
    setState(() { busy = true; error = null; });
    try {
      await widget.api.postJson('/semester-learning/enrol', {
        'semester': widget.semester, 'courses': selected.toList(),
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = studentMessage(e));
    } finally { if (mounted) setState(() => busy = false); }
  }
  @override
  Widget build(BuildContext context) => NuPage(title: 'My semester courses', child: Column(children: [
    Padding(padding: const EdgeInsets.all(12), child: TextField(controller: query,
      onSubmitted: (_) => search(), decoration: InputDecoration(labelText: 'Search course code or title',
        suffixIcon: IconButton(onPressed: search, icon: const Icon(Icons.search))))),
    if (busy) const LinearProgressIndicator(),
    if (error != null) Padding(padding: const EdgeInsets.all(8), child: Text(error!)),
    Expanded(child: ListView(children: [
      if (selected.isNotEmpty) Padding(padding: const EdgeInsets.all(12),
        child: Wrap(spacing: 6, children: [
          for (final code in selected) InputChip(label: Text(code), onDeleted: busy ? null : () => setState(() => selected.remove(code))),
        ])),
      for (final item in items) CheckboxListTile(title: Text(item['course_code'].toString()),
        subtitle: Text(item['title'].toString()), value: selected.contains(item['course_code']),
        onChanged: busy ? null : (checked) => setState(() {
          final code = item['course_code'].toString();
          if (checked == true && selected.length < 60) { selected.add(code); } else if (checked != true) { selected.remove(code); }
        })),
      if (!busy && items.isEmpty) ListTile(title: const Text('No matching courses.'),
        subtitle: const Text('Request this course on WhatsApp.'),
        onTap: () async {
          final code = query.text.trim().toUpperCase();
          if (RegExp(r'^[A-Z]{2,8}[0-9]{3,4}$').hasMatch(code)) {
            await widget.onRequest(code);
          } else {
            nuMessage(context, 'Enter the course code to request it.');
          }
        }),
    ])),
    SafeArea(child: Padding(padding: const EdgeInsets.all(12), child: FilledButton(
      onPressed: busy ? null : save, child: Text('Save ' + selected.length.toString() + ' courses · ' + widget.semester)))),
  ]));
}
class _LecturePlayer extends StatefulWidget {
  const _LecturePlayer({required this.api, required this.lesson, required this.semester, required this.offline});
  final ApiClient api;
  final Map<String, dynamic> lesson;
  final String semester;
  final bool offline;
  @override
  State<_LecturePlayer> createState() => _LecturePlayerState();
}
class _LecturePlayerState extends State<_LecturePlayer> {
  VideoPlayerController? controller;
  String? error;
  @override
  void initState() { super.initState(); open(); }
  Future<void> open() async {
    try {
      final VideoPlayerController next;
      if (widget.offline) {
        final expiry = DateTime.tryParse(widget.lesson['expires'].toString());
        if (expiry == null || !DateTime.now().toUtc().isBefore(expiry)) {
          throw const ApiException('Offline access has expired. Connect to refresh.');
        }
        next = VideoPlayerController.file(File(widget.lesson['path'].toString()));
      } else if (widget.lesson['provider']=='cloudflare') {
        final access=await widget.api.hostedSemesterVideoAccess(int.parse(widget.lesson['id'].toString()),widget.semester);
        // Never forward the central account bearer token to the streaming CDN.
        next=VideoPlayerController.networkUrl(access,formatHint:VideoFormat.hls);
      } else {
        final access = await widget.api.semesterVideoAccess(int.parse(widget.lesson['id'].toString()), widget.semester);
        next = VideoPlayerController.networkUrl(access.uri, httpHeaders: access.headers);
      }
      if (!mounted) { await next.dispose(); return; }
      controller = next;
      await next.initialize();
      if (!mounted) return;
      setState(() {});
      await next.play();
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) setState(() => error = studentMessage(e, fallback: 'Could not play this lecture.'));
    }
  }
  @override
  void dispose() { controller?.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final player = controller;
    return NuPage(title: widget.lesson['course_code'].toString() + ' lecture', child: ListView(
      padding: const EdgeInsets.all(16), children: [
        if (error != null) Text(error!)
        else if (player == null || !player.value.isInitialized) const LinearProgressIndicator()
        else ...[
          AspectRatio(aspectRatio: player.value.aspectRatio, child: VideoPlayer(player)),
          VideoProgressIndicator(player, allowScrubbing: true),
          IconButton(icon: Icon(player.value.isPlaying ? Icons.pause : Icons.play_arrow),
            onPressed: () async {
              if (player.value.isPlaying) { await player.pause(); } else { await player.play(); }
              if (mounted) setState(() {});
            }),
        ],
        Text(widget.lesson['title'].toString(), style: Theme.of(context).textTheme.titleLarge),
        Text('Module ' + widget.lesson['module_number'].toString() + ' · Unit ' + widget.lesson['unit_number'].toString()),
        if (!widget.offline) _LessonCheck(api: widget.api, id: widget.lesson['id'].toString(), semester: widget.semester),
      ]));
  }
}

class _LessonCheck extends StatefulWidget {
  const _LessonCheck({required this.api, required this.id, required this.semester});
  final ApiClient api;
  final String id, semester;
  @override
  State<_LessonCheck> createState() => _LessonCheckState();
}
class _LessonCheckState extends State<_LessonCheck> {
  Map<String, dynamic>? check, result;
  int? selected;
  bool busy = false;
  String? error;
  Future<void> load() async {
    setState(() { busy = true; error = null; });
    try {
      final response = await widget.api.getJson('/semester-learning/check/' + widget.id + '?semester=' + widget.semester);
      if (mounted) setState(() => check = Map<String, dynamic>.from(response['data'] as Map));
    } catch (e) {
      if (mounted) setState(() => error = studentMessage(e));
    } finally { if (mounted) setState(() => busy = false); }
  }
  Future<void> submit() async {
    if (selected == null) return;
    setState(() { busy = true; error = null; });
    try {
      final response = await widget.api.postJson('/semester-learning/check/' + widget.id,
        {'semester': widget.semester, 'answer': selected});
      if (mounted) setState(() => result = Map<String, dynamic>.from(response['data'] as Map));
    } catch (e) {
      if (mounted) setState(() => error = studentMessage(e));
    } finally { if (mounted) setState(() => busy = false); }
  }
  @override
  Widget build(BuildContext context) {
    final options = check?['options'];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Divider(),
      if (busy) const LinearProgressIndicator(),
      if (error != null) Text(error!),
      if (check == null) TextButton(onPressed: busy ? null : load, child: const Text('Load knowledge check')),
      if (check?['available'] == false) const Text('A knowledge check has not been published yet.'),
      if (options is List) ...[
        Text(check!['question'].toString(), style: Theme.of(context).textTheme.titleMedium),
        for (var i = 0; i < options.length; i++)
          RadioListTile<int>(value: i, groupValue: selected,
            onChanged: busy || result != null ? null : (value) => setState(() => selected = value),
            title: Text(options[i].toString())),
        if (result == null) FilledButton(onPressed: busy || selected == null ? null : submit, child: const Text('Check answer'))
        else ...[
          Text(result!['correct'] == true ? 'Correct' : 'Try again'),
          Text(result!['explanation'].toString()),
          TextButton(onPressed: () => setState(() { result = null; selected = null; }), child: const Text('Practice again')),
        ],
      ],
    ]);
  }
}
