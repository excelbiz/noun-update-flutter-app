import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/study_coach_store.dart';
import '../widgets/glass_components.dart';
import '../widgets/native_ui.dart';
import '../widgets/study_answer_feedback.dart';
import '../widgets/study_review_turtle.dart';
import '../widgets/study_sprint_ui.dart';

class WebsiteMistakeNotebook extends StatefulWidget {
  const WebsiteMistakeNotebook({super.key, required this.api, this.course, this.dueOnly = false});
  final ApiClient api;
  final String? course;
  final bool dueOnly;
  @override
  State<WebsiteMistakeNotebook> createState() => _WebsiteMistakeNotebookState();
}

class _WebsiteMistakeNotebookState extends State<WebsiteMistakeNotebook> {
  late bool _dueOnly = widget.dueOnly;
  late Future<Map<String, dynamic>> _mistakes = _load();

  Future<Map<String, dynamic>> _load() {
    final query = Uri(queryParameters: {
      'limit': '40',
      if (widget.course != null) 'course_code': widget.course,
      if (_dueOnly) 'due': '1',
    }).query;
    return StudyCoachStore.of(widget.api).readPractice('/study-hub/mistakes?$query',
      'mistakes_${widget.course ?? 'all'}_${_dueOnly?'due':'active'}');
  }

  void _refresh() {
    final next = _load();
    setState(() { _mistakes = next; });
  }

  Future<void> _openRetry(Map<String, dynamic> row, bool offline) async {
    await pushNu(context, _RetryWebsiteMistake(api: widget.api, row: row, offline: offline));
    if (mounted) _refresh();
  }

  Widget _daraCard(Map<String, dynamic>? nextQuestion, bool offline) {
    final theme = Theme.of(context);
    final words = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Dara the turtle', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
      const SizedBox(height: 5),
      Text(nextQuestion != null
        ? 'Give one missed question another try. See what you remember before checking the answer.'
        : _dueOnly ? 'No missed questions are due for review right now.'
        : 'When you miss a Study Hub question, you can try it again here.'),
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
        FilledButton.icon(onPressed: () => _openRetry(nextQuestion,offline),
          icon: const Icon(Icons.replay_rounded), label: const Text('Try one with Dara')),
      ],
    ]));
  }

  @override
  Widget build(BuildContext context) => NuPage(
    title: 'Mistake Notebook',
    child: Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 0), child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (widget.course != null) Text(widget.course!, style: Theme.of(context).textTheme.titleSmall),
          FilterChip(label: const Text('Due now'), selected: _dueOnly, onSelected: (value) {
            setState(() { _dueOnly = value; _mistakes = _load(); });
          }),
        ]),
      )),
      Expanded(child: FutureBuilder<Map<String, dynamic>>(
      future: _mistakes,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError) return Center(child: AsyncError(snapshot.error!, _refresh));
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        final rows = records(snapshot.data!['items']);
        final offline = snapshot.data!['offline'] == true;
        final nextQuestion = rows.isEmpty ? null : rows.firstWhere((row) => row['due'] == true, orElse: () => rows.first);
        return ListView(padding: const EdgeInsets.all(16), children: [
          if (offline) const Padding(padding:EdgeInsets.only(bottom:8),child:Text('Saved mistakes · reconnect to update mastery.')),
          _daraCard(nextQuestion,offline),
          if (rows.isNotEmpty) const SizedBox(height: 10),
          for (final row in rows)
            GlassRow(icon: row['due'] == true ? Icons.schedule : Icons.quiz_outlined,
              title: '${row['topic'] ?? 'Review question'}',
              subtitle: [row['course_code'] ?? '', if (row['mastery_pct'] != null) '${row['mastery_pct']}% mastery'].join(' · '),
              onTap: () => _openRetry(row,offline)),
        ]);
      },
      )),
    ]),
  );
}

class _RetryWebsiteMistake extends StatefulWidget {
  const _RetryWebsiteMistake({required this.api, required this.row, required this.offline});
  final ApiClient api;
  final Map<String, dynamic> row;
  final bool offline;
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
    final choose = !widget.offline && row['has_options'] == true && options.length >= 2;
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
          if (widget.offline) const Text('Reconnect to record this attempt.')
          else ...[
            FilledButton(onPressed: _busy ? null : () => _rate(recalled: true), child: const Text('I remembered')),
            OutlinedButton(onPressed: _busy ? null : () => _rate(recalled: false), child: const Text('Review again')),
          ],
        ] else ...[
          if (result['correct'] == true)
            StudyAnswerFeedback(correct: true, title: 'Well remembered',
              message: result['mastery_pct'] == null ? 'Review progress synced' : '${result['mastery_pct']}% mastery · review progress synced')
          else if (result['correct'] == false)
            StudyAnswerFeedback(correct: false, title: 'Keep practising',
              message: 'Take your time with this one. You can come back to it in the notebook.',
              explanation: '${result['explanation'] ?? ''}'.trim())
          else NuTitle('Review saved', subtitle: result['mastery_pct'] == null ? 'Review progress synced' : '${result['mastery_pct']}% mastery · review progress synced'),
          if (result['correct'] != false && '${result['explanation'] ?? ''}'.trim().isNotEmpty)
            NuPanel(child: Text('${result['explanation']}')),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Back to notebook')),
        ],
      ]),
    );
  }
}
