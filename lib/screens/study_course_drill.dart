import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/study_coach_store.dart';
import '../widgets/native_ui.dart';
import '../widgets/study_sprint_ui.dart';

class StudyCourseDrill extends StatefulWidget {
  const StudyCourseDrill({super.key, required this.api, required this.course, required this.modules});

  final ApiClient api;
  final String course;
  final List<int> modules;

  @override
  State<StudyCourseDrill> createState() => _StudyCourseDrillState();
}

class _StudyCourseDrillState extends State<StudyCourseDrill> {
  late Future<List<Map<String, dynamic>>> _questions = _load();
  final _clock = Stopwatch();
  Timer? _ticker;
  var _remaining = 0;
  var _index = 0;
  var _correct = 0;
  var _answered = 0;
  String? _selection, _request, _error;
  Map<String, dynamic>? _result;
  bool _started = false, _finished = false, _saving = false;

  Future<List<Map<String, dynamic>>> _load() async {
    final candidates = await Future.wait(widget.modules.take(5).map((id) async =>
      coachPayload(await widget.api.getJson('/study-hub/module?module=$id'))));
    return candidates.where((row) => row['completed'] == true && row['needs_review'] != true &&
      row['type'] == 'quiz' && row['course'] == widget.course && row['question'] is String &&
      row['options'] is List && (row['options'] as List).whereType<String>().length >= 2).toList();
  }

  void _start(int count) {
    final seconds = count * 45;
    setState(() { _started = true; _remaining = seconds; });
    _clock..reset()..start();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _remaining = (seconds - _clock.elapsed.inSeconds).clamp(0, seconds).toInt());
      if (_remaining == 0) _finish();
    });
  }

  void _finish() {
    _ticker?.cancel();
    _clock.stop();
    setState(() => _finished = true);
  }

  Future<void> _submit(Map<String, dynamic> question) async {
    if (_selection == null || _saving || _result != null || _finished) return;
    _request ??= coachRequestId();
    setState(() { _saving = true; _error = null; });
    try {
      final result = coachPayload(await widget.api.postJson('/study-hub/complete?module=${question['id']}',
        {'request_id':_request,'answer':_selection}));
      if (!mounted || _finished) return;
      if (result['correct'] is! bool) throw const ApiException('The server did not return a marked answer.');
      setState(() {
        _result = result;
        _answered++;
        if (result['correct'] == true) _correct++;
      });
    } catch (error) {
      if (mounted) setState(() => _error = studentMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _next(int count) {
    if (_index + 1 == count) { _finish(); return; }
    setState(() { _index++; _selection = null; _result = null; _request = null; _error = null; });
  }

  @override
  void dispose() { _ticker?.cancel(); _clock.stop(); super.dispose(); }

  @override
  Widget build(BuildContext context) => NuPage(title: '${widget.course} timed drill', child: FutureBuilder(
    future: _questions, builder: (context, snapshot) {
      if (snapshot.hasError) return Center(child: AsyncError(snapshot.error!, () => setState(() => _questions = _load())));
      if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
      final questions = snapshot.data!;
      if (questions.isEmpty) return const Center(child: Padding(padding: EdgeInsets.all(16),
        child: Text('Complete a knowledge check in this course to unlock timed revision.')));
      final current = questions[_index];
      final options = (current['options'] as List).whereType<String>();
      final result = _result;
      return ListView(padding: const EdgeInsets.all(16), children: [
        if (!_started) ...[
          SprintHero(title: 'Practise under time', kicker: widget.course,
            message: '${questions.length} completed knowledge ${questions.length == 1 ? 'check' : 'checks'}. You have 45 seconds per question in one shared timer.'),
          FilledButton(onPressed: () => _start(questions.length), child: const Text('Start timed drill')),
        ] else if (_finished) ...[
          NuTitle(_remaining == 0 ? 'Time is up' : 'Drill complete'),
          SprintPanel(child: Text('$_correct of ${questions.length} correct · $_answered answered')),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Back to course')),
        ] else ...[
          NuTitle('Question ${_index + 1} of ${questions.length}',
            subtitle: '${_remaining ~/ 60}:${(_remaining % 60).toString().padLeft(2, '0')} remaining'),
          SprintPanel(child: Text('${current['question']}')),
          if (result == null) ...[
            for (final option in options) Padding(padding: const EdgeInsets.only(top: 5), child: OutlinedButton(
              onPressed: _saving ? null : () => setState(() {
                if (_selection != option) _request = null;
                _selection = option;
              }),
              style: _selection == option ? OutlinedButton.styleFrom(backgroundColor:Theme.of(context).colorScheme.primaryContainer) : null,
              child: Text(option),
            )),
            if (_error != null) Text(_error!),
            FilledButton(onPressed: _saving || _selection == null ? null : () => _submit(current),
              child: Text(_saving ? 'Checking answer…' : 'Check answer')),
          ] else ...[
            NuTitle(result['correct']==true?'Correct':'Review the answer'),
            if (result['explanation'] case final String text when text.isNotEmpty) SprintPanel(child: Text(text))
            else if (result['correct_answer'] case final String answer) SprintPanel(child: Text(answer)),
            FilledButton(onPressed: () => _next(questions.length), child: Text(_index + 1 == questions.length?'See result':'Next question')),
          ],
        ],
      ]);
    },
  ));
}
