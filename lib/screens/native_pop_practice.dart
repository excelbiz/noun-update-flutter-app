import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api_client.dart';
import '../widgets/glass_components.dart';
import '../widgets/native_ui.dart';
import '../widgets/study_ui.dart';
import 'native_past_questions.dart';

const popTitle = 'POP Exam Practice';
const _difficulties = {'': 'Any difficulty', 'easy': 'Easy', 'moderate': 'Moderate', 'hard': 'Hard'};
final _paperId = RegExp(r'^[a-z0-9][a-z0-9-]{1,79}$');
final _courseCode = RegExp(r'^[A-Z]{2,5}[0-9]{3}$');

class NativePopPractice extends StatefulWidget {
  const NativePopPractice({super.key, required this.api, required this.scope, this.courses = const []});
  final ApiClient api;
  final String scope;
  final List<String> courses;

  @override
  State<NativePopPractice> createState() => _NativePopPracticeState();
}

class _NativePopPracticeState extends State<NativePopPractice> {
  final course = TextEditingController();
  String difficulty = '';
  late Future<List<Map<String, dynamic>>> papers;

  @override
  void initState() {
    super.initState();
    papers = _load('', '');
  }

  Future<List<Map<String, dynamic>>> _load(String code, String level) async {
    final query = Uri(queryParameters: {
      if (code.isNotEmpty) 'course': code,
      if (level.isNotEmpty) 'difficulty': level,
    }).query;
    try {
      final body = unpack(await widget.api.getJson('/pop-practice${query.isEmpty ? '' : '?$query'}'));
      return records(body['items']).where((row) {
        final level = row['level'];
        return _paperId.hasMatch('${row['id']}') && level is int && level >= 300;
      }).toList();
    } on ApiException catch (e) {
      if (e.statusCode == 404 || e.code == 'POP_NOT_PUBLISHED') {
        throw const ApiException('POP papers have not been published to the app yet.');
      }
      rethrow;
    }
  }

  void search() {
    final code = course.text.replaceAll(' ', '').toUpperCase();
    if (code.isNotEmpty && !_courseCode.hasMatch(code)) {
      nuMessage(context, 'Enter a course code such as MTH301.');
      return;
    }
    final next = _load(code, difficulty);
    setState(() { papers = next; });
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
      const GlassHero(title: 'Practise with pen and paper', subtitle: '300 level and above · Written answers',
        icon: Icons.edit_note_rounded),
      const NuTitle('Find a practice paper', subtitle: 'Choose a POP course and write your answers in your notebook.'),
      if (widget.courses.isNotEmpty)
        Wrap(spacing: 5, children: [
          for (final code in widget.courses.take(8))
            ActionChip(label: Text(code), onPressed: () { course.text = code; search(); }),
        ]),
      TextField(controller: course, textCapitalization: TextCapitalization.characters,
        maxLength: 9, textInputAction: TextInputAction.search, onSubmitted: (_) => search(),
        decoration: const InputDecoration(labelText: 'Course code', hintText: 'e.g. MTH301',
          counterText: '', prefixIcon: Icon(Icons.search_rounded))),
      const SizedBox(height: 9),
      DropdownButtonFormField<String>(
        initialValue: difficulty,
        decoration: const InputDecoration(labelText: 'Difficulty'),
        items: [for (final option in _difficulties.entries)
          DropdownMenuItem(value: option.key, child: Text(option.value))],
        onChanged: (value) { setState(() => difficulty = value ?? ''); search(); }),
      const SizedBox(height: 10),
      GlassAction(label: 'Find POP papers', icon: Icons.search, onPressed: search),
      const NuTitle('Published POP papers'),
      FutureBuilder<List<Map<String, dynamic>>>(future: papers, builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) return const LinearProgressIndicator();
        final rows = snapshot.data ?? [];
        if (snapshot.hasError || rows.isEmpty) return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (snapshot.hasError)
              StudyError(feature: popTitle, error: snapshot.error!, retry: search)
            else StudyNotice(
              title: 'No written practice papers found',
              message: course.text.trim().isEmpty && difficulty.isEmpty
                  ? 'The website has not published written practice papers to the app yet.'
                  : 'There are no published papers for these filters. Try a different course or difficulty.',
            ),
            const SizedBox(height: 8),
            GlassRow(
              icon: Icons.history_edu_outlined, title: 'Browse published Past Questions',
              subtitle: 'Find available exam papers while more written practice is published.',
              onTap: () => pushNu(context, NativePastQuestions(api: widget.api, course: course.text, courses: widget.courses)),
            ),
          ]);

        return Column(children: [
          for (final row in rows)
            GlassRow(icon: Icons.description_outlined,
              title: '${row['course_code']} · ${row['title']}',
              subtitle: '${_difficulties[row['difficulty']] ?? 'Practice'} · ${row['question_count']} written questions',
              onTap: () => pushNu(context, _PopPaper(api: widget.api, scope: widget.scope, id: row['id'] as String))),
        ]);
      }),
    ]),
  );
}

class _PopPaper extends StatefulWidget {
  const _PopPaper({required this.api, required this.scope, required this.id});
  final ApiClient api;
  final String scope, id;
  @override
  State<_PopPaper> createState() => _PopPaperState();
}

class _PopPaperState extends State<_PopPaper> {
  late Future<void> loading;
  late SharedPreferences storage;
  String title = '', instructions = '';
  List<Map<String, dynamic>> questions = [];
  Set<int> attempted = {};
  int page = 0;
  bool review = false, saveFailed = false;
  Future<void> _writes = Future<void>.value();
  String get key => 'nu_pop_paper_${widget.scope}_${widget.id}';

  @override
  void initState() { super.initState(); loading = load(); }

  Future<void> load() async {
    final p = unpack(await widget.api.getJson('/pop-practice/${widget.id}'));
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
