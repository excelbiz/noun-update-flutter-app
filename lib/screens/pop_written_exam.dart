import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api_client.dart';
import '../widgets/glass_components.dart';
import '../widgets/native_ui.dart';
import '../widgets/study_ui.dart';

String newPopRequestKey() {
  final random = Random.secure();
  return List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

class PopWrittenExam extends StatefulWidget {
  const PopWrittenExam({super.key, required this.api, required this.scope, required this.paper});
  final ApiClient api;
  final String scope;
  final Map<String, dynamic> paper;

  @override
  State<PopWrittenExam> createState() => _PopWrittenExamState();
}

class _PopWrittenExamState extends State<PopWrittenExam> {
  late final questions = records(widget.paper['questions']);
  late final loading = _restore();
  late final int session;
  SharedPreferences? preferences;
  Timer? clock;
  Timer? saveTimer;
  Future<void> writes = Future.value();
  List<String> answers = List.filled(6, '');
  int page = 0;
  int? deadline;
  String? requestKey;
  Map<String, dynamic>? result;
  Object? error;
  bool submitting = false;
  bool saveFailed = false;

  String get slot => "nu-pop-written-${widget.scope}-${widget.paper['revision']}";
  String get course => '${widget.paper['course_code']}';
  int get minutes => (widget.paper['duration_minutes'] as int?) ?? 90;
  int get remaining => ((deadline ?? 0) - DateTime.now().millisecondsSinceEpoch ~/ 1000).clamp(0, 14400);
  int get answered => answers.where((answer) => answer.trim().isNotEmpty).length;

  @override
  void initState() {
    super.initState();
    session = widget.api.sessionGeneration;
  }

  Future<void> _restore() async {
    preferences = await SharedPreferences.getInstance();
    final raw = preferences?.getString(slot);
    if (!mounted) return;
    if (raw != null) {
      try {
        final saved = jsonDecode(raw);
        final values = saved['answers'];
        if (values is List && values.length == 6 && values.every((value) => value is String)) {
          answers = List<String>.from(values);
          page = (saved['page'] as int? ?? 0).clamp(0, 5);
          deadline = saved['deadline'] as int?;
          requestKey = saved['request_key'] as String?;
          if (saved['result'] is Map) result = Map<String, dynamic>.from(saved['result'] as Map);
        }
      } on Object {
        // A partial or outdated draft can be replaced with a fresh attempt.
      }
    }
    _startClock();
  }

  void _startClock() {
    clock?.cancel();
    if (deadline == null || result != null || remaining == 0) return;
    clock = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (mounted) setState(() {});
      if (remaining == 0) timer.cancel();
    });
  }

  Future<void> _save() {
    final store = preferences;
    if (store == null || deadline == null) return Future.value();
    final state = jsonEncode({
      'answers': answers, 'page': page, 'deadline': deadline,
      'request_key': requestKey, 'result': result,
    });
    writes = writes.then((_) async {
      try {
        final ok = await store.setString(slot, state);
        if (mounted && saveFailed == ok) setState(() => saveFailed = !ok);
      } catch (_) {
        if (mounted && !saveFailed) setState(() => saveFailed = true);
      }
    });
    return writes;
  }

  void _start() {
    setState(() {
      answers = List.filled(6, '');
      page = 0;
      deadline = DateTime.now().millisecondsSinceEpoch ~/ 1000 + minutes * 60;
      requestKey = null;
      result = null;
      error = null;
    });
    _startClock();
    unawaited(_save());
  }

  Future<void> _grade() async {
    if (submitting || answered == 0) return;
    if (requestKey == null) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Submit your examination?'),
          content: Text('$answered of 6 answers entered. The website marks Question 1 and the first three optional questions you answered, out of 70 marks.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep writing')),
            FilledButton(key: const Key('confirm-pop-submit'),
              onPressed: () => Navigator.pop(context, true), child: const Text('Submit examination')),
          ],
        ),
      );
      if (confirmed != true || !mounted || submitting) return;
    }
    if (session != widget.api.sessionGeneration) {
      nuMessage(context, 'Your account changed. Reopen this practice paper.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      requestKey ??= newPopRequestKey();
      submitting = true;
      error = null;
    });
    saveTimer?.cancel();
    await _save();
    try {
      final data = unpack(await widget.api.postJson('/pop-bank/${widget.paper['id']}/grade',{
        'revision':widget.paper['revision'], 'request_key':requestKey, 'answers':answers,
      }));
      if (data['total_marks'] != 70 || data['score'] is! int || data['percentage'] is! int
          || records(data['questions']).length != 6) {
        throw const ApiException('The website returned an invalid result. Please retry.');
      }
      if (!mounted || session != widget.api.sessionGeneration) return;
      setState(() => result = data);
      clock?.cancel();
      unawaited(_save());
    } catch (exception) {
      if (mounted) setState(() => error = exception);
    } finally {
      if (mounted) setState(() => submitting = false);
    }
  }

  @override
  void dispose() {
    clock?.cancel();
    saveTimer?.cancel();
    unawaited(_save());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => NuPage(
    title: '$course POP Exam Practice',
    child: FutureBuilder<void>(
      future: loading,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError) return const Center(child: Text('The draft could not load on this device.'));
        final graded = result;
        if (graded != null) return _result(graded);
        if (deadline == null) return ListView(padding: const EdgeInsets.all(16), children: [
          GlassHero(title: '$course written examination', subtitle: '$minutes minutes · 70 marks', icon: Icons.edit_note_rounded),
          const SizedBox(height: 10),
          NuPanel(child: Text('${widget.paper['instructions']}')),
          GlassAction(label: 'Start examination', icon: Icons.play_arrow_rounded, onPressed: _start),
        ]);
        return _answerForm();
      },
    ),
  );

  Widget _answerForm() {
    final question = questions[page];
    final time = '${(remaining ~/ 60).toString().padLeft(2,'0')}:${(remaining % 60).toString().padLeft(2,'0')}';
    return ListView(padding: const EdgeInsets.all(16), children: [
      GlassHero(title: remaining == 0 ? 'Time is up' : time,
        subtitle: 'Question ${page + 1} of 6 · $answered entered', icon: Icons.timer_outlined, compact: true),
      const SizedBox(height: 8),
      Wrap(spacing: 7, children: [
        for (var i = 0; i < 6; i++)
          ChoiceChip(label: Text('${i+1}${answers[i].trim().isNotEmpty ? ' ✓' : ''}'),
            selected: page == i, onSelected: (_) { setState(() => page = i); unawaited(_save()); }),
      ]),
      NuPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(page == 0 ? 'Compulsory · 25 marks' : 'Optional · 15 marks'),
        const SizedBox(height: 8),
        Text('${question['prompt']}',style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 12),
        TextFormField(
          key: ValueKey(page), initialValue: answers[page],
          readOnly: submitting || remaining == 0, minLines: 6, maxLines: 12, maxLength: 4000,
          decoration: const InputDecoration(labelText: 'Your written answer', alignLabelWithHint: true),
          onChanged: (value) {
            setState(() { answers[page] = value; requestKey = null; error = null; });
            saveTimer?.cancel();
            saveTimer = Timer(const Duration(milliseconds: 350), () => unawaited(_save()));
          },
        ),
      ])),
      if (saveFailed) const Text('Your draft could not be saved on this device.'),
      if (submitting) const LinearProgressIndicator(),
      if (error != null) StudyError(feature: 'POP grading', error: error!, retry: _grade),
      if (remaining==0&&answered==0)
        OutlinedButton(onPressed:_start,child:const Text('Start a new attempt'))
      else if (error == null) GlassAction(label: submitting ? 'Grading your examination…' : 'Submit examination',
        icon: Icons.fact_check_outlined, onPressed: submitting || answered == 0 ? null : _grade),
    ]);
  }

  Widget _result(Map<String, dynamic> graded) {
    final theme = Theme.of(context);
    final marks = records(graded['questions']);
    return ListView(padding: const EdgeInsets.all(16),children: [
      NuPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Icon(Icons.check_circle_outline_rounded, color:theme.colorScheme.primary, size:45),
        const SizedBox(height: 8),
        Text('Examination Submitted',textAlign:TextAlign.center,style:theme.textTheme.titleLarge),
        const SizedBox(height: 4),
        const Text('Your practice score',textAlign:TextAlign.center),
        Text("${graded['percentage']}%",textAlign:TextAlign.center,
          style:theme.textTheme.displayMedium?.copyWith(color:theme.colorScheme.primary,fontWeight:FontWeight.w900)),
        Text("${graded['score']} / ${graded['total_marks']} Marks",textAlign:TextAlign.center),
        const SizedBox(height: 15),
        GlassAction(label:'Return to Practice Dashboard',onPressed:() => Navigator.pop(context,true)),
      ])),
      const NuTitle('Answer review'),
      for (var i=0; i<marks.length; i++)
        NuPanel(padding:0,child:ExpansionTile(
          title:Text('Question ${i+1}'),
          subtitle:Text(marks[i]['counted'] == true ? '${marks[i]['score']} / ${marks[i]['marks']} marks' : 'Not counted'),
          childrenPadding:const EdgeInsets.fromLTRB(16,0,16,16),
          expandedCrossAxisAlignment:CrossAxisAlignment.start,
          children:[
            SelectableText('${questions[i]['prompt']}'),
            if ('${marks[i]['feedback']}'.trim().isNotEmpty) ...[
              const SizedBox(height:8), SelectableText('${marks[i]['feedback']}'),
            ],
            if (answers[i].trim().isNotEmpty) ...[
              const SizedBox(height:8), const Text('Your answer'), SelectableText(answers[i]),
            ],
            const SizedBox(height:8), const Text('Model answer'), SelectableText('${questions[i]['model_answer']}'),
          ],
        )),
      if (graded['history_saved'] == false)
        const Text('This result is saved on this device. Website history uses your verified account email.'),
      OutlinedButton(onPressed:_start,child:const Text('Start a new attempt')),
    ]);
  }
}
