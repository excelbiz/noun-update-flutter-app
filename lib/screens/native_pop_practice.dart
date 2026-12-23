import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api_client.dart';
import '../core/assessments.dart';
import '../widgets/glass_components.dart';
import '../widgets/native_ui.dart';
import '../widgets/study_ui.dart';
import 'native_past_questions.dart';
import 'pop_written_exam.dart';

const popTitle = 'POP Exam Practice';
const _difficulties = {'': 'Any difficulty', 'easy': 'Easy', 'moderate': 'Moderate', 'hard': 'Hard'};
final _paperId = RegExp(r'^[a-z0-9][a-z0-9_-]{1,79}$');
typedef _PopSearch = ({List<Map<String, dynamic>> items, String? mockCourse});
typedef _PopGeneration = ({String course, String difficulty, String requestKey, int session});

class NativePopPractice extends StatefulWidget {
  const NativePopPractice({super.key, required this.api, required this.scope, this.courses = const [], this.onSignIn, this.initialCourse, this.onMock});
  final ApiClient api;
  final String scope;
  final List<String> courses;
  final String? initialCourse;
  final Future<String?> Function()? onSignIn;
  final ValueChanged<String>? onMock;

  @override
  State<NativePopPractice> createState() => _NativePopPracticeState();
}

class _NativePopPracticeState extends State<NativePopPractice> {
  final course = TextEditingController();
  String difficulty = '', searchedCourse = '';
  late String scope;
  bool signingIn = false, preparing = false;
  Object? preparationError;
  _PopGeneration? pendingGeneration;
  bool get signedIn => RegExp(r'^\d+$').hasMatch(scope);
  late Future<_PopSearch> papers;

  @override
  void initState() {
    super.initState();
    scope = widget.scope;
    searchedCourse = exactCourseCode(widget.initialCourse) ?? '';
    course.text = searchedCourse;
    papers = _load(searchedCourse, '');
  }

  Future<_PopSearch> _load(String code, String level) async {
    if (signedIn && code.isEmpty) return (items: const <Map<String, dynamic>>[], mockCourse: null);
    final query = Uri(queryParameters: {
      if (code.isNotEmpty) 'course': code,
      if (level.isNotEmpty) 'difficulty': level,
    }).query;
    final suffix = query.isEmpty ? '' : '?$query';
    bool matches(Map<String, dynamic> row) => _paperId.hasMatch(
        row['id']?.toString() ?? '') && (code.isEmpty || exactCourseCode(row['course_code']) == code);
    ApiException? bankFailure;
    if (signedIn) {
      try {
        final bank = unpack(await widget.api.getJson('/pop-bank$suffix'));
        if (code.isNotEmpty && bank['exam_mode'] == 'e_exam') return (items: const <Map<String, dynamic>>[], mockCourse: code);
        final rows = records(bank['items']).where(matches).toList();
        if (rows.isNotEmpty) {
          return (items: [for (final row in rows) {...row, 'from_bank': true}], mockCourse: null);
        }
      } on ApiException catch (error) {
        if (error.code == 'POP_E_EXAM' && code.isNotEmpty) return (items: const <Map<String, dynamic>>[], mockCourse: code);
        if (error.statusCode == 503) { bankFailure = error; }
        else if (error.statusCode != 404 && error.code != 'NOT_AVAILABLE') { rethrow; }
      }
    }
    try {
      final body = unpack(await widget.api.getJson('/pop-practice$suffix'));
      final rows = records(body['items']).where(matches).toList();
      if (rows.isEmpty && bankFailure != null) throw bankFailure;
      return (items: rows, mockCourse: null);
    } on ApiException catch (error) {
      if (error.statusCode == 404 || error.code == 'POP_NOT_PUBLISHED') {
        if (bankFailure != null) throw bankFailure;
        return (items: const <Map<String, dynamic>>[], mockCourse: null);
      }
      rethrow;
    }
  }

  Future<void> signIn() async {
    final prompt = widget.onSignIn;
    if (signingIn || prompt == null) return;
    setState(() => signingIn = true);
    try {
      final account = await prompt();
      if (account == null || !mounted) return;
      setState(() => scope = account);
      search(requireCourse: false);
    } catch (error) {
      if (mounted) nuMessage(context, error);
    } finally {
      if (mounted) setState(() => signingIn = false);
    }
  }

  void search({bool requireCourse = true}) {
    final code = course.text.trim().isEmpty ? '' : exactCourseCode(course.text);
    if (code == null) {
      nuMessage(context, 'Enter a course code such as MTH301.');
      return;
    }
    if (code.isEmpty && signedIn && requireCourse) {
      nuMessage(context, 'Enter a course code to find saved POP papers.');
    }
    FocusManager.instance.primaryFocus?.unfocus();
    final next = _load(code, difficulty);
    setState(() { searchedCourse = code; papers = next; preparationError = null; });
  }

  Future<Map<String, dynamic>> _requestNewPaper(_PopGeneration request) async {
    try {
      return unpack(await widget.api.postJson('/pop-bank/generate', {
        'course_code': request.course, 'difficulty': request.difficulty, 'request_key': request.requestKey,
      }));
    } on ApiException catch (error) {
      final mayHaveFinished = const {'POP_PREPARING', 'POP_GENERATOR_TIMEOUT', 'NETWORK_UNAVAILABLE'}.contains(error.code)
          || (error.code == null && const {502, 503, 504}.contains(error.statusCode));
      if (!mayHaveFinished || !mounted || request.session != widget.api.sessionGeneration) rethrow;

      // A dropped response can be recovered by its request key, even when other papers are saved.
      try {
        final query = Uri(queryParameters: {
          'course': request.course, 'difficulty': request.difficulty, 'request_key': request.requestKey,
        }).query;
        return unpack(await widget.api.getJson('/pop-bank/generate?$query'));
      } on ApiException { /* Retain the original preparation error. */ }
      rethrow;
    }
  }

  Future<void> generatePaper() async {
    if (preparing) return;
    final code=exactCourseCode(course.text);
    if (code==null) {nuMessage(context,'Enter a course code such as MTH301.');return;}
    if (!signedIn) await signIn();
    if (!mounted || !signedIn || preparing) return;
    final session=widget.api.sessionGeneration;
    final level = difficulty.isEmpty ? 'moderate' : difficulty;
    final previous = pendingGeneration;
    final request = previous != null && previous.course == code && previous.difficulty == level && previous.session == session
        ? previous : (course: code, difficulty: level, requestKey: newPopRequestKey(), session: session);
    pendingGeneration = request;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {preparing=true;preparationError=null;});
    try {
      final data = await _requestNewPaper(request);
      if (!mounted || session!=widget.api.sessionGeneration) return;
      final id=data['id'], revision=data['revision'];
      if (id is! String || !id.startsWith('fresh-') || !_paperId.hasMatch(id)
          || exactCourseCode(data['course_code']) != code || data['difficulty'] != level
          || revision is! String || !_paperId.hasMatch(revision)
          || records(data['questions']).length!=6 || data['duration_minutes'] is! int) {
        throw const ApiException('The website did not return a complete new paper for this course.');
      }
      pendingGeneration = null;
      setState(()=>preparing=false);
      await pushNu(context,PopWrittenExam(api:widget.api,scope:scope,paper:data));
      if(mounted && session==widget.api.sessionGeneration) search();
    } catch (error) {
      if (mounted && session==widget.api.sessionGeneration) {
        setState(() {
          if (error is ApiException && error.code == 'POP_E_EXAM') {
            pendingGeneration = null;
            searchedCourse = code;
            papers = Future<_PopSearch>.value((items: const <Map<String, dynamic>>[], mockCourse: code));
          } else {
            preparationError = error;
          }
        });
      }
    } finally {
      if (mounted && preparing) setState(()=>preparing=false);
    }
  }

  @override
  void dispose() {
    course.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => NuPage(
    title: popTitle,
    child: ListView(padding: const EdgeInsets.fromLTRB(15, 10, 15, 28), children: [
      const GlassHero(title: 'Practise a written exam', subtitle: 'Prepare a paper, type answers and review your marks',
        icon: Icons.edit_note_rounded),
      const NuTitle('Choose a course', subtitle: 'Choose a difficulty and generate six new written questions.'),
      if (widget.courses.isNotEmpty)
        Wrap(spacing: 5, children: [
          for (final code in widget.courses.take(8))
            ActionChip(label: Text(code), onPressed: preparing ? null : () { course.text = code; search(); }),
        ]),
      TextField(controller: course, textCapitalization: TextCapitalization.characters,
        maxLength: 32, readOnly: preparing, textInputAction: TextInputAction.search, onSubmitted: (_) => search(),
        onChanged: (_) => setState(() => preparationError = null),
        decoration: const InputDecoration(labelText: 'Course code', hintText: 'e.g. MTH301',
          counterText: '', prefixIcon: Icon(Icons.search_rounded))),
      const SizedBox(height: 9),
      FutureBuilder<_PopSearch>(future: papers, builder: (context, snapshot) {
        final ready = snapshot.connectionState == ConnectionState.done;
        final mockCourse = snapshot.data?.mockCourse;
        if (ready && mockCourse != null && mockCourse == exactCourseCode(course.text)) {
          final openMock = widget.onMock;
          return StudyNotice(title: '$mockCourse is an e-exam course', message: 'Practise this course in Mock E-Exam.',
            action: openMock == null ? null : 'Open Mock E-Exam',
            onTap: openMock == null ? null : () => openMock(mockCourse));
        }
        final rows = snapshot.data?.items ?? [];
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DropdownButtonFormField<String>(
            initialValue: difficulty,
            decoration: const InputDecoration(labelText: 'Difficulty'),
            items: [for (final option in _difficulties.entries)
              DropdownMenuItem(value: option.key, child: Text(option.value))],
            onChanged: preparing ? null : (value) { setState(() => difficulty = value ?? ''); search(requireCourse: false); }),
          const SizedBox(height: 10),
          GlassAction(label: preparing ? 'Generating your paper…' : 'Generate new paper', icon: Icons.edit_note,
            onPressed: preparing || signingIn ? null : generatePaper),
          if (preparing) const LinearProgressIndicator(semanticsLabel: 'Generating POP practice paper'),
          if (preparationError != null) StudyError(feature: 'New practice paper', error: preparationError!, retry: generatePaper),
          TextButton.icon(onPressed: preparing ? null : search, icon: const Icon(Icons.search), label: const Text('Find saved POP papers')),
          const NuTitle('Saved POP papers'),
          if (!signedIn && widget.onSignIn != null)
            GlassAction(label: 'Sign in to find website practice papers', icon: Icons.login,
              onPressed: signingIn ? null : signIn),
          if (!ready) const LinearProgressIndicator()
          else if (snapshot.hasError || rows.isEmpty) ...[
            if (snapshot.hasError)
              StudyError(feature: popTitle, error: snapshot.error!, retry: search)
            else StudyNotice(
              title: signedIn && searchedCourse.isEmpty ? 'Choose a POP course' : 'No written practice papers found',
              message: signedIn
                  ? 'Choose a course to generate a paper in the app.'
                  : 'Sign in to use the POP question bank.',
            ),
            const SizedBox(height: 8),
            GlassRow(
              icon: Icons.history_edu_outlined, title: 'Browse published Past Questions',
              subtitle: 'Find available exam papers while more written practice is published.',
              onTap: () => pushNu(context, NativePastQuestions(api: widget.api, course: course.text, courses: widget.courses)),
            ),
          ] else for (final row in rows)
            GlassRow(icon: Icons.description_outlined,
              title: '${row['course_code']} · ${row['title']}',
              subtitle: '${_difficulties[row['difficulty']] ?? 'Practice'} · ${row['question_count']} written questions',
              onTap: () => pushNu(context, _PopPaper(api: widget.api, scope: scope, id: row['id'] as String, fromBank: row['from_bank'] == true))),
        ]);
      }),
    ]),
  );
}

class _PopPaper extends StatefulWidget {
  const _PopPaper({required this.api, required this.scope, required this.id, required this.fromBank});
  final ApiClient api;
  final String scope, id;
  final bool fromBank;
  @override
  State<_PopPaper> createState() => _PopPaperState();
}

class _PopPaperState extends State<_PopPaper> {
  late Future<void> loading;
  late SharedPreferences storage;
  String title = '', instructions = '';
  Map<String, dynamic>? gradedPaper;
  List<Map<String, dynamic>> questions = [];
  Set<int> attempted = {};
  int page = 0;
  bool review = false, saveFailed = false;
  Future<void> _writes = Future<void>.value();
  String revision = '';
  String get key => 'nu_pop_paper_${widget.scope}_${widget.id}$revision';

  @override
  void initState() { super.initState(); loading = load(); }

  Future<void> load() async {
    final endpoint = widget.fromBank ? '/pop-bank' : '/pop-practice';
    final p = unpack(await widget.api.getJson('$endpoint/${widget.id}'));
    final version = p['revision'];
    revision = version is String && _paperId.hasMatch(version) ? '_$version' : '';
    final items = records(p['questions']);
    if (p['id'] != widget.id || items.isEmpty || items.length > 30
        || items.any((row) => row['prompt'] is! String || (row['prompt'] as String).trim().isEmpty)) {
      throw const ApiException('This paper is temporarily unavailable.');
    }
    storage = await SharedPreferences.getInstance();
    final raw = storage.getString(key);
    Map saved = {};
    if (raw != null) {
      try { final parsed = jsonDecode(raw); if (parsed is Map) saved = parsed; } catch (_) {}
    }
    title = '${p['course_code']} · ${p['title']}';
    instructions = '${p['instructions'] ?? ''}';
    questions = items;
    gradedPaper = widget.fromBank && items.length == 6 && p['duration_minutes'] is int
        && version is String && _paperId.hasMatch(version) ? p : null;
    final oldPage = saved['page'];
    page = oldPage is int ? oldPage.clamp(0, items.length - 1).toInt() : 0;
    attempted = {for (final n in saved['attempted'] is List ? saved['attempted'] as List : [])
      if (n is int && n >= 0 && n < items.length) n};
    review = saved['review'] == true;
  }

  void change(VoidCallback update) {
    setState(update);
    final value = jsonEncode({'page':page,'attempted':attempted.toList(),'review':review});
    _writes = _writes.then((_) async {
      try {
        final ok = await storage.setString(key, value);
        if (mounted && saveFailed == ok) setState(() => saveFailed = !ok);
      } catch (_) {
        if (mounted && !saveFailed) setState(() => saveFailed = true);
      }
    });
  }

  @override
  Widget build(BuildContext context) => NuPage(title: 'POP practice paper',
    child: FutureBuilder<void>(future: loading, builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.hasError) {
        return ListView(children: [AsyncError(snapshot.error!, () {
          final next = load();
          setState(() { loading = next; });
        })]);
      }
      final item = questions[page];
      final marks = item['marks'];
      final model = '${item['model_answer'] ?? ''}'.trim();
      final scheme = Theme.of(context).colorScheme;
      return ListView(key: ValueKey((page,review)), padding: const EdgeInsets.fromLTRB(15, 10, 15, 24), children: [
        GlassHero(title: title, subtitle: review ? 'Compare your written answers' : 'Write your answers in your notebook',
          icon: review ? Icons.fact_check_outlined : Icons.edit_note_rounded),
        const SizedBox(height: 10),
        if (instructions.isNotEmpty && !review) NuPanel(child: Text(instructions)),
        if (!review && gradedPaper != null)
          GlassAction(label: 'Open graded practice', icon: Icons.edit_note_rounded, onPressed: () async {
            final finished = await pushNu<bool>(context, PopWrittenExam(api: widget.api,
              scope: widget.scope, paper: gradedPaper!));
            if (mounted && finished == true) Navigator.pop(this.context);
          }),
        if (saveFailed) const NuPanel(child: Text('Your progress could not be saved on this device.')),
        NuPanel(padding: 11, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Question ${page + 1} / ${questions.length} · ${attempted.length} attempted'),
          const SizedBox(height: 6),
          LinearProgressIndicator(value: attempted.length / questions.length, semanticsLabel: 'Questions attempted'),
          const SizedBox(height: 6),
          Wrap(spacing: 7, runSpacing: 4, children: [
            for (var i = 0; i < questions.length; i++)
              Semantics(selected: page == i, label: 'Question ${i + 1}${attempted.contains(i) ? ', attempted' : ''}',
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(46, 46), padding: EdgeInsets.zero,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    side: BorderSide(color: page == i ? scheme.primary : scheme.outlineVariant),
                    backgroundColor: page == i ? scheme.primaryContainer : attempted.contains(i)
                      ? Color.lerp(scheme.surface, scheme.primary, .16) : scheme.surface),
                  onPressed: () => change(() => page = i),
                  child: Text('${i + 1}'))),
          ]),
        ])),
        NuPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (marks is int) Text('$marks marks', style: TextStyle(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 4),
          Text(item['prompt'] as String, style: Theme.of(context).textTheme.titleMedium),
        ])),
        if (review)
          NuPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Model answer', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(model.isEmpty ? 'A model answer was not published for this question.' : model),
            const SizedBox(height: 8),
            const Text('Self-review only. No official score is assigned.'),
          ]))
        else
          NuPanel(padding: 0, child: CheckboxListTile(
            title: const Text('I attempted this question'),
            value: attempted.contains(page),
            onChanged: (v) => change(() { if (v == true) { attempted.add(page); } else { attempted.remove(page); } }))),
        Row(children: [
          Expanded(child: OutlinedButton(onPressed: page == 0 ? null : () => change(() => page--), child: const Text('Previous'))),
          const SizedBox(width: 8),
          Expanded(child: FilledButton(onPressed: page + 1 == questions.length ? null : () => change(() => page++), child: const Text('Next'))),
        ]),
        const SizedBox(height: 8),
        GlassAction(label: review ? 'Return to practice' : 'Review model answers',
          icon: review ? Icons.arrow_back : Icons.checklist_rounded,
          onPressed: () => change(() { review = !review; page = 0; })),
        const SizedBox(height: 7),
        const Text('Your progress is saved on this device.'),
      ]);
    }));
}
