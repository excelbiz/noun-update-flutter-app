import 'dart:math';

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/study_coach_store.dart';
import '../widgets/glass_components.dart';
import '../widgets/native_ui.dart';
import '../widgets/study_answer_feedback.dart';
import '../widgets/study_review_turtle.dart';
import '../widgets/study_sprint_ui.dart';

String _reviewKey() {
  final random = Random.secure();
  return List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

class WebsiteFlashcards extends StatefulWidget {
  const WebsiteFlashcards({super.key, required this.api, this.course});
  final ApiClient api;
  final String? course;
  @override
  State<WebsiteFlashcards> createState() => _WebsiteFlashcardsState();
}

class _WebsiteFlashcardsState extends State<WebsiteFlashcards> {
  Map<String, dynamic>? _session;
  String _mode = 'mixed';
  bool _busy = false, _revealed = false;
  DateTime _started = DateTime.now();
  String? _requestKey;

  Future<void> _start() => _update('/study-hub/flashcard-start', {
    'mode': _mode, 'resume_existing': true, 'limit': 12,
    if (widget.course != null) 'course_code': widget.course,
  });

  Future<void> _update(String path, Map<String, dynamic> body) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final response = await widget.api.postJson(path, body);
      if (!mounted) return;
      final first = response['session'];
      if (first is! Map) throw const ApiException('A flashcard session could not be loaded.');
      setState(() {
        _session = Map<String, dynamic>.from(first);
        _revealed = false;
        _requestKey = null;
        _started = DateTime.now();
      });
    } catch (error) {
      if (mounted) nuMessage(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final cards = records(session?['cards']);
    final position = int.tryParse('${session?['current_position']}') ?? 0;
    final done = session != null && (session['completed_at'] != null || position >= cards.length);
    final card = session != null && !done ? cards[position] : null;
    return NuPage(
      title: 'Study Flashcards',
      child: ListView(padding: const EdgeInsets.all(16), children: [
        const GlassHero(title: 'Recall, then reveal', subtitle: 'Reviews update the same spaced repetition schedule you use on the website.',
          icon: Icons.style_outlined, compact: true),
        if (_busy) const LinearProgressIndicator(minHeight: 2),
        if (session == null) ...[
          const NuTitle('Choose a review'),
          Wrap(spacing: 8, children: [
            for (final choice in const {'mixed':'Mixed','due':'Due now','weak':'Weak topics'}.entries)
              ChoiceChip(label: Text(choice.value), selected: _mode == choice.key,
                onSelected: _busy ? null : (_) => setState(() => _mode = choice.key)),
          ]),
          const SizedBox(height: 10),
          FilledButton(onPressed: _busy ? null : _start, child: const Text('Start or resume')),
        ] else if (done) ...[
          SprintCelebration(title:'Review complete',message:'${session['reviewed_count'] ?? 0} cards reviewed. Your review schedule is up to date.',
            xp:int.tryParse('${session['xp_awarded']}')??0),
          FilledButton(onPressed: () => setState(() { _session = null; _revealed = false; }),
            child: const Text('Choose another review')),
        ] else if (card != null) ...[
          Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: LinearProgressIndicator(
            value: position / cards.length, semanticsLabel: 'Completed $position of ${cards.length} flashcards',
          )),
          NuTitle('Card ${position + 1} of ${cards.length}', subtitle: '${card['course_code'] ?? ''}'),
          NuPanel(child: Text('${card['front'] ?? ''}', style: Theme.of(context).textTheme.titleLarge)),
          if (!_revealed)
            FilledButton(onPressed: () => setState(() => _revealed = true), child: const Text('Reveal answer'))
          else ...[
            NuPanel(child: Text('${card['back'] ?? ''}')),
            const NuTitle('How well did you remember?'),
            Wrap(spacing: 6, children: [
              for (final rating in const {'again':'Again','hard':'Hard','good':'Good','easy':'Easy'}.entries)
                OutlinedButton(
                  onPressed: _busy ? null : () {
                    _requestKey ??= _reviewKey();
                    _update('/study-hub/flashcard-rate', {
                      'session_id': session['id'], 'card_id': card['id'], 'rating': rating.key,
                      'request_id': _requestKey, 'response_ms': DateTime.now().difference(_started).inMilliseconds,
                    });
                  },
                  child: Text(rating.value),
                ),
            ]),
          ],
        ],
      ]),
    );
  }
}

class WebsiteMistakeNotebook extends StatefulWidget {
  const WebsiteMistakeNotebook({super.key, required this.api});
  final ApiClient api;
  @override
  State<WebsiteMistakeNotebook> createState() => _WebsiteMistakeNotebookState();
}

class _WebsiteMistakeNotebookState extends State<WebsiteMistakeNotebook> {
  late Future<List<Map<String, dynamic>>> _mistakes = _load();

  Future<List<Map<String, dynamic>>> _load() async =>
      records((await widget.api.getJson('/study-hub/mistakes?limit=40'))['items']);

  void _refresh() {
    final next = _load();
    setState(() { _mistakes = next; });
  }

  Future<void> _openRetry(Map<String, dynamic> row) async {
    await pushNu(context, _RetryWebsiteMistake(api: widget.api, row: row));
    if (mounted) _refresh();
  }

  Widget _daraCard(Map<String, dynamic>? nextQuestion) {
    final theme = Theme.of(context);
    final words = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Dara the turtle', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
      const SizedBox(height: 5),
      Text(nextQuestion == null
        ? 'When you miss a Study Hub question, you can try it again here.'
        : 'Give one missed question another try. See what you remember before checking the answer.'),
    ]);
    return SprintPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      LayoutBuilder(builder: (context, constraints) {
        const turtle = StudyReviewTurtle();
        if (constraints.maxWidth < 250 || MediaQuery.textScalerOf(context).scale(1) > 1.5) {
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [turtle, words]);
        }
        return Row(children: [turtle, const SizedBox(width: 10), Expanded(child: words)]);
      }),
      if (nextQuestion != null) ...[
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: () => _openRetry(nextQuestion),
          icon: const Icon(Icons.replay_rounded), label: const Text('Try one with Dara')),
      ],
    ]));
  }

  @override
  Widget build(BuildContext context) => NuPage(
    title: 'Mistake Notebook',
    child: FutureBuilder<List<Map<String, dynamic>>>(
      future: _mistakes,
      builder: (context, snapshot) {
        if (snapshot.hasError) return Center(child: AsyncError(snapshot.error!, _refresh));
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        final rows = snapshot.data!;
        final nextQuestion = rows.isEmpty ? null : rows.firstWhere((row) => row['due'] == true, orElse: () => rows.first);
        return ListView(padding: const EdgeInsets.all(16), children: [
          _daraCard(nextQuestion),
          if (rows.isNotEmpty) const SizedBox(height: 10),
          for (final row in rows)
            GlassRow(icon: row['due'] == true ? Icons.schedule : Icons.quiz_outlined,
              title: '${row['topic'] ?? 'Review question'}',
              subtitle: '${row['course_code'] ?? ''} · ${row['mastery_pct'] ?? 0}% mastery',
              onTap: () => _openRetry(row)),
        ]);
      },
    ),
  );
}

class _RetryWebsiteMistake extends StatefulWidget {
  const _RetryWebsiteMistake({required this.api, required this.row});
  final ApiClient api;
  final Map<String, dynamic> row;
  @override
  State<_RetryWebsiteMistake> createState() => _RetryWebsiteMistakeState();
}

class _RetryWebsiteMistakeState extends State<_RetryWebsiteMistake> {
  bool _busy = false, _revealed = false;
  Map<String, dynamic>? _result;

  Future<void> _rate({int? choice, bool? recalled}) async {
    if (_busy || _result != null) return;
    setState(() => _busy = true);
    try {
      final result = coachPayload(await widget.api.postJson(
        choice != null ? '/study-hub/mistake-retry' : '/study-hub/mistake-rate',
        {'id': widget.row['id'], if (choice != null) 'selected_index': choice else 'remembered': recalled == true},
      ));
      if (mounted) setState(() => _result = {
        ...result,
        if (result['correct'] == null && recalled != null) 'correct': recalled,
      });
    } catch (error) {
      if (mounted) nuMessage(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    final options = (row['options'] as List? ?? []).whereType<String>().toList();
    final choose = row['has_options'] == true && options.length >= 2;
    final result = _result;
    return NuPage(
      title: 'Revision retry',
      actions: const [StudySoundButton()],
      child: ListView(padding: const EdgeInsets.all(16), children: [
        NuTitle('${row['question'] ?? 'Review question'}'),
        if (_busy) const LinearProgressIndicator(minHeight: 2),
        if (result == null && choose)
          for (var index = 0; index < options.length; index++)
            OutlinedButton(onPressed: _busy ? null : () => _rate(choice: index), child: Text(options[index]))
        else if (result == null && !_revealed)
          FilledButton(onPressed: () => setState(() => _revealed = true), child: const Text('Reveal answer'))
        else if (result == null) ...[
          NuPanel(child: Text('${row['correct_answer'] ?? ''}')),
          FilledButton(onPressed: _busy ? null : () => _rate(recalled: true), child: const Text('I remembered')),
          OutlinedButton(onPressed: _busy ? null : () => _rate(recalled: false), child: const Text('Review again')),
        ] else ...[
          if (result['correct'] == true)
            StudyAnswerFeedback(correct: true, title: 'Well remembered',
              message: '${result['mastery_pct'] ?? 0}% mastery · review progress synced')
          else if (result['correct'] == false)
            StudyAnswerFeedback(correct: false, title: 'Keep practising',
              message: 'Take your time with this one. You can come back to it in the notebook.',
              explanation: '${result['explanation'] ?? ''}'.trim())
          else NuTitle('Review saved', subtitle: '${result['mastery_pct'] ?? 0}% mastery · review progress synced'),
          if (result['correct'] != false && '${result['explanation'] ?? ''}'.trim().isNotEmpty)
            NuPanel(child: Text('${result['explanation']}')),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Back to notebook')),
        ],
      ]),
    );
  }
}
