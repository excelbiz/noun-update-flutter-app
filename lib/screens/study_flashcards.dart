import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/study_coach_store.dart';
import '../widgets/native_ui.dart';
import '../widgets/study_flashcard_pamphlet.dart';
import '../widgets/study_sprint_reader.dart';
import '../widgets/study_sprint_ui.dart';

enum FlashcardReview {
  mixed('mixed', 'Mixed', 'Review due cards and learn new ones.'),
  due('due', 'Due now', 'Revisit cards that are scheduled for review.'),
  fresh('new', 'New cards', 'Work through cards you haven’t reviewed yet.'),
  weak('weak', 'Weak topics', 'Review due cards linked to mistakes in these topics.');

  const FlashcardReview(this.value, this.label, this.description);
  final String value, label, description;
}

const _ratings = {'again': 'Again', 'hard': 'Hard', 'good': 'Good', 'easy': 'Easy'};
final _courseCode = RegExp(r'^[A-Z]{2,8}[0-9]{3,4}$');
int _count(Object? value) => int.tryParse('${value ?? ''}') ?? 0;
String _text(Object? value) => value is String ? value.trim() : '';

class WebsiteFlashcards extends StatefulWidget {
  const WebsiteFlashcards({super.key, required this.api, this.course,
    this.courses = const {}, this.review = FlashcardReview.mixed});

  final ApiClient api;
  final String? course;
  final Map<String, String> courses;
  final FlashcardReview review;

  @override
  State<WebsiteFlashcards> createState() => _WebsiteFlashcardsState();
}

class _WebsiteFlashcardsState extends State<WebsiteFlashcards> {
  final _scroll = ScrollController();
  final _clock = Stopwatch();
  late final _offlineStore = StudyCoachStore.of(widget.api);
  late final int _account;
  late final Map<String, String> _courses;
  late FlashcardReview _review;
  String? _course, _error, _schedule;
  int _limit = 12;
  bool _busy = false, _answer = false, _hint = false;
  bool _offline = false;
  int _queuedReviews = 0;
  Map<String, dynamic>? _session, _pendingRating;
  String get _snapshot => 'cards_${_course ?? 'all'}_${_review.value}';

  @override
  void initState() {
    super.initState();
    _account = widget.api.sessionGeneration;
    _courses = {...widget.courses};
    _course = widget.course;
    _review = widget.review;
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _start() => _advance('/study-hub/flashcard-start', {
    'mode': _review.value,
    'resume_existing': true,
    'limit': _limit,
    if (_course != null) 'course_code': _course,
  });

  void _rate(Map<String, dynamic> session, Map<String, dynamic> card, String rating) {
    if (_busy || !_answer) return;
    _pendingRating ??= {
      'session_id': session['id'],
      'card_id': card['id'],
      'rating': rating,
      'request_id': coachRequestId(),
      'response_ms': _clock.elapsedMilliseconds,
    };
    _retryRating();
  }

  Future<void> _retryRating() => _advance('/study-hub/flashcard-rate', _pendingRating!);

  Future<void> _advance(String path, Map<String, dynamic> body) async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      if (_account != widget.api.sessionGeneration) {
        throw const ApiException('Your account changed. Reopen Study Flashcards to continue.');
      }
      final Map<String, dynamic> response;
      if (path.endsWith('/flashcard-rate')) {
        final saved = await _offlineStore.submitPractice(path, body, _snapshot);
        response = saved['pending'] == true
          ? await _offlineStore.offlinePractice(_snapshot) ??
            (throw const ApiException('Your rating is saved. Reconnect to sync it.')) : saved;
      } else {
        await _offlineStore.sync();
        response = await _startSession(path, body);
      }
      if (!mounted || _account != widget.api.sessionGeneration) return;
      _showSession(response);
    } catch (error) {
      if (mounted) setState(() => _error = studentMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<Map<String, dynamic>> _startSession(String path, Map<String, dynamic> body) async {
    try {
      final response = coachPayload(await widget.api.postJson(path, body));
      if (_account == widget.api.sessionGeneration && response['session'] is Map) {
        await _offlineStore.rememberPractice(_snapshot, response);
      }
      return response;
    } catch (error) {
      if (!StudyCoachStore.temporary(error)) rethrow;
      return await _offlineStore.offlinePractice(_snapshot) ??
        (throw const ApiException('Open this review while connected to save it for offline study.'));
    }
  }

  void _showSession(Map<String, dynamic> response) {
      final session = response['session'];
      if (session is! Map<String, dynamic> || _count(session['id']) < 1 || session['cards'] is! List) {
        throw const ApiException('This flashcard session could not be opened. Try again.');
      }
      final schedule = response['schedule'];
      final days = schedule is Map ? _count(schedule['interval_days']) : null;
      _clock..reset()..start();
      if (_scroll.hasClients) _scroll.jumpTo(0);
      setState(() {
        _session = session;
        _offline = response['offline'] == true;
        _queuedReviews = _count(response['pending_reviews']);
        _answer = false;
        _hint = false;
        _pendingRating = null;
        _schedule = switch (days) {
          null => null,
          0 => 'Previous card scheduled to come back soon.',
          1 => 'Previous card scheduled to come back in 1 day.',
          _ => 'Previous card scheduled to come back in $days days.',
        };
      });
  }

  Future<void> _syncReview() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _offlineStore.sync();
      final saved = await _offlineStore.offlinePractice(_snapshot);
      if (mounted && _account == widget.api.sessionGeneration && saved != null) _showSession(saved);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addCard() async {
    final saved = await pushNu<String>(context, _PersonalCardEditor(api: widget.api, course: _course));
    if (!mounted || saved == null || widget.api.sessionGeneration != _account) return;
    setState(() {
      _courses.putIfAbsent(saved, () => saved);
      _course = saved;
      _review = FlashcardReview.fresh;
      _error = null;
    });
    nuMessage(context, 'Card saved to your $saved deck.');
  }

  void _reset() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() { _session = null; _error = null; _pendingRating = null; });
  }

  Widget _setup() {
    final theme = Theme.of(context);
    return SprintPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(widget.course ?? 'Choose a review', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
      const SizedBox(height: 6),
      const Text('Try to recall the answer, then turn the card over. Your rating schedules the next review.'),
      if (widget.course == null && _courses.isNotEmpty) ...[
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          key: ValueKey(_course),
          initialValue: _course ?? '',
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Course'),
          items: [
            const DropdownMenuItem(value: '', child: Text('All courses')),
            for (final course in _courses.entries) DropdownMenuItem(value: course.key, child: Text(
              course.key == course.value || course.value.isEmpty ? course.key : '${course.key} · ${course.value}',
              maxLines: 1, overflow: TextOverflow.ellipsis,
            )),
          ],
          onChanged: _busy ? null : (value) => setState(() { _course = value == '' ? null : value; _error = null; }),
        ),
      ],
      const SizedBox(height: 16),
      Text('Review type', style: theme.textTheme.titleSmall),
      Wrap(spacing: 7, runSpacing: 3, children: [
        for (final review in FlashcardReview.values) ChoiceChip(
          label: Text(review.label), selected: _review == review,
          onSelected: _busy ? null : (_) => setState(() { _review = review; _error = null; }),
        ),
      ]),
      Text(_review.description, style: theme.textTheme.bodySmall),
      const SizedBox(height: 16),
      Text('Cards per new review', style: theme.textTheme.titleSmall),
      Wrap(spacing: 7, children: [
        for (final limit in [5, 12, 20]) ChoiceChip(
          label: Text('$limit cards'), selected: _limit == limit,
          onSelected: _busy ? null : (_) => setState(() { _limit = limit; _error = null; }),
        ),
      ]),
      const SizedBox(height: 10),
      FilledButton.icon(onPressed: _busy ? null : _start, icon: const Icon(Icons.style_outlined),
        label: const Text('Start or resume review')),
      OutlinedButton.icon(onPressed: _busy ? null : _addCard, icon: const Icon(Icons.add_rounded),
        label: const Text('Create a flashcard')),
      TextButton.icon(onPressed: _busy ? null : () => pushNu(context, _FlashcardLibrary(api: widget.api, course: _course)),
        icon: const Icon(Icons.search_rounded), label: const Text('Browse flashcard library')),
    ]));
  }

  Widget _recap(Map<String, dynamic> session) {
    final total = _count(session['reviewed_count']);
    final again = _count(session['again_count']);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SprintCelebration(title: 'Review complete',
        message: '$total ${total == 1 ? 'card' : 'cards'} reviewed. Your review schedule is up to date.',
        xp: _count(session['xp_awarded'])),
      const SizedBox(height: 10),
      if (_ratings.keys.any((rating) => session['${rating}_count'] != null))
        SprintPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Your ratings', style: Theme.of(context).textTheme.titleMedium),
          Wrap(spacing: 8, children: [
            for (final rating in _ratings.entries)
              if (session['${rating.key}_count'] != null)
                Chip(label: Text('${rating.value} ${_count(session['${rating.key}_count'])}')),
          ]),
          if (again > 0) Text('$again ${again == 1 ? 'card will' : 'cards will'} come back for another try.'),
        ])),
      const SizedBox(height: 10),
      FilledButton(onPressed: _reset, child: const Text('Choose another review')),
    ]);
  }

  Widget _reviewCard(Map<String, dynamic> session, Map<String, dynamic> card, int index, int total) {
    final code = _text(card['course_code']);
    final topic = _text(card['topic']);
    final hint = _text(card['hint']);
    final question = _text(card['front']);
    final answer = _text(card['back']);
    final canFlip = !_busy && _pendingRating == null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      NuTitle('Card ${index + 1} of $total'),
      if (_offline) const Text('Offline review · ratings sync when you reconnect.'),
      LinearProgressIndicator(value: index / total, borderRadius: BorderRadius.circular(5),
        semanticsLabel: 'Reviewed $index of $total flashcards'),
      if (_schedule != null && !_answer) Padding(padding: const EdgeInsets.only(top: 8),
        child: Text(_schedule!, style: Theme.of(context).textTheme.bodySmall)),
      const SizedBox(height: 14),
      StudyFlashcardPamphlet(key: ValueKey('${session['id']}-${card['id']}'),
        course: code.isEmpty ? (_course ?? 'Flashcard') : code,
        topic: topic.toLowerCase() == 'general' ? '' : topic,
        question: question, answer: answer, revealed: _answer,
        onFlip: canFlip ? () => setState(() => _answer = !_answer) : null),
      if (!_answer && hint.isNotEmpty) ...[
        TextButton.icon(onPressed: () => setState(() => _hint = !_hint),
          icon: const Icon(Icons.lightbulb_outline_rounded), label: Text(_hint ? 'Hide hint' : 'Show hint')),
        if (_hint) SprintPanel(child: Text(hint)),
      ],
      if (_answer) ...[
        if (studyVoiceSupported) SprintReader(text: answer, nigeriaOnly: true, showPassage: false),
        const NuTitle('How well did you remember?'),
        if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 8),
          child: Semantics(liveRegion: true, child: Text(_error!))),
        if (_pendingRating != null)
          FilledButton(onPressed: _busy ? null : _retryRating, child: Text(_busy ? 'Saving review…' : 'Retry saving rating'))
        else Wrap(spacing: 7, runSpacing: 4, children: [
          for (final rating in _ratings.entries) OutlinedButton(
            onPressed: () => _rate(session, card, rating.key), child: Text(rating.value),
          ),
        ]),
      ],
      if (!_busy) TextButton(onPressed: _reset, child: const Text('Return to review setup')),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final cards = (session?['cards'] as List? ?? []).whereType<Map<String, dynamic>>().toList();
    final index = _count(session?['current_position']).clamp(0, cards.length).toInt();
    return NuPage(title: 'Study Flashcards', child: Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 600),
      child: ListView(controller: _scroll, padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
        if (_busy) const LinearProgressIndicator(minHeight: 3, semanticsLabel: 'Saving or loading review'),
        if (session == null && _error != null) Padding(padding: const EdgeInsets.only(bottom: 10),
          child: SprintPanel(child: Semantics(liveRegion: true, child: Text(_error!)))),
        if (session == null) _setup()
        else if (_text(session['completed_at']).isNotEmpty) _recap(session)
        else if (index < cards.length) _reviewCard(session, cards[index], index, cards.length)
        else if (_queuedReviews > 0) SprintPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('$_queuedReviews ${_queuedReviews == 1 ? 'rating' : 'ratings'} saved on this device.'),
          const Text('Your review schedule and XP update after syncing.'),
          FilledButton(onPressed: _busy ? null : _syncReview, child: const Text('Sync review')),
          TextButton(onPressed: _busy ? null : _reset, child: const Text('Choose another review')),
        ]))
        else SprintPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('There are no more cards available in this review.'),
          TextButton(onPressed: _reset, child: const Text('Choose another review')),
        ])),
      ]),
    )));
  }
}

class _PersonalCardEditor extends StatefulWidget {
  const _PersonalCardEditor({required this.api, required this.course, this.existing});
  final ApiClient api;
  final String? course;
  final Map<String, dynamic>? existing;

  @override
  State<_PersonalCardEditor> createState() => _PersonalCardEditorState();
}

class _PersonalCardEditorState extends State<_PersonalCardEditor> {
  final _form = GlobalKey<FormState>();
  late final int _account;
  late final _course = TextEditingController(text: widget.course);
  late final _question = TextEditingController(text: _text(widget.existing?['front']));
  late final _answer = TextEditingController(text: _text(widget.existing?['back']));
  late final _topic = TextEditingController(text: _text(widget.existing?['topic']));
  late final _hint = TextEditingController(text: _text(widget.existing?['hint']));
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _account = widget.api.sessionGeneration;
  }

  @override
  void dispose() {
    for (final controller in [_course, _question, _answer, _topic, _hint]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    final course = _course.text.trim().toUpperCase();
    try {
      if (_account != widget.api.sessionGeneration) {
        throw const ApiException('Your account changed. Reopen the card editor to continue.');
      }
      final response = coachPayload(await widget.api.postJson('/study-hub/flashcard-save', {
        if (widget.existing case final existing?) ...{'id':existing['id'], 'deck_id':existing['deck_id']},
        'course_code': course,
        'front': _question.text.trim(),
        'back': _answer.text.trim(),
        'topic': _topic.text.trim(),
        'hint': _hint.text.trim(),
      }));
      if (!mounted || _account != widget.api.sessionGeneration) return;
      if (_count(response['id']) < 1) throw const ApiException('The card could not be saved. Try again.');
      Navigator.pop(context, course);
    } catch (error) {
      if (mounted) nuMessage(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String? _required(String? value) => _text(value).isEmpty ? 'Enter some text.' : null;

  @override
  Widget build(BuildContext context) => NuPage(title: widget.existing == null ? 'Create a flashcard' : 'Edit flashcard', child: Center(child: ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 600),
    child: Form(key: _form, child: ListView(padding: const EdgeInsets.all(16), children: [
      TextFormField(controller: _course, enabled: !_saving, readOnly: widget.course != null,
        decoration: const InputDecoration(labelText: 'Course code'), maxLength: 12,
        textCapitalization: TextCapitalization.characters,
        validator: (value) => _courseCode.hasMatch(_text(value).toUpperCase()) ? null : 'Enter a course code such as GST111.'),
      TextFormField(controller: _question, enabled: !_saving, decoration: const InputDecoration(labelText: 'Question'),
        maxLines: 3, maxLength: 500, validator: _required),
      TextFormField(controller: _answer, enabled: !_saving, decoration: const InputDecoration(labelText: 'Answer'),
        maxLines: 4, maxLength: 1000, validator: _required),
      TextFormField(controller: _topic, enabled: !_saving,
        decoration: const InputDecoration(labelText: 'Topic (optional)'), maxLength: 100),
      TextFormField(controller: _hint, enabled: !_saving,
        decoration: const InputDecoration(labelText: 'Hint (optional)'), maxLength: 160),
      FilledButton.icon(onPressed: _saving ? null : _save, icon: const Icon(Icons.check_rounded),
        label: Text(_saving ? 'Saving card…' : 'Save card')),
    ])),
  )));
}

class _FlashcardLibrary extends StatefulWidget {
  const _FlashcardLibrary({required this.api, this.course});
  final ApiClient api;
  final String? course;

  @override
  State<_FlashcardLibrary> createState() => _FlashcardLibraryState();
}

class _FlashcardLibraryState extends State<_FlashcardLibrary> {
  final _search = TextEditingController();
  Timer? _debounce;
  int _offset = 0;
  late Future<Map<String, dynamic>> _future = _load();

  Future<Map<String, dynamic>> _load() async {
    final query = Uri(queryParameters: {'search':_search.text.trim(), 'limit':'24', 'offset':'$_offset',
      if (widget.course != null) 'course_code':widget.course}).query;
    return coachPayload(await widget.api.getJson('/study-hub/flashcard-library?$query'));
  }

  void _page(int offset) => setState(() { _offset = offset; _future = _load(); });

  Future<void> _open(Map<String, dynamic> card) async {
    var revealed = false;
    await showModalBottomSheet<void>(context: context, isScrollControlled: true, useSafeArea: true,
      builder: (_) => StatefulBuilder(builder: (sheet, update) => SingleChildScrollView(
        padding: const EdgeInsets.all(18), child: StudyFlashcardPamphlet(course: _text(card['course_code']),
          topic: _text(card['topic']), question: _text(card['front']), answer: _text(card['back']),
          revealed: revealed, onFlip: () => update(() => revealed = !revealed)))));
  }

  @override
  void dispose() { _debounce?.cancel(); _search.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => NuPage(title: 'Flashcard library', child: Column(children: [
    Padding(padding: const EdgeInsets.all(16), child: TextField(controller: _search, maxLength: 120,
      decoration: const InputDecoration(labelText: 'Search cards or topics', prefixIcon: Icon(Icons.search_rounded), counterText: ''),
      onChanged: (_) { _debounce?.cancel(); _debounce = Timer(const Duration(milliseconds: 300), () => _page(0)); })),
    Expanded(child: FutureBuilder<Map<String, dynamic>>(future: _future, builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: AsyncError(snapshot.error!, () => _page(_offset)));
      final cards = records(snapshot.data?['items']);
      if (cards.isEmpty) return const Center(child: Text('No flashcards match this search.'));
      return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
        for (final card in cards) ListTile(title: Text(_text(card['front']), maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text([_text(card['course_code']),_text(card['topic'])].where((text) => text.isNotEmpty).join(' · ')),
          onTap: () => _open(card),
          trailing: card['source_type'] == 'manual' ? IconButton(tooltip: 'Edit personal card', icon: const Icon(Icons.edit_outlined),
            onPressed: () async {
              final saved = await pushNu<String>(context, _PersonalCardEditor(api: widget.api,
                course: _text(card['course_code']), existing: card));
              if (mounted && saved != null) _page(_offset);
            }) : null),
        Wrap(spacing: 8, children: [
          if (_offset > 0) TextButton(onPressed: () => _page(_offset - 24), child: const Text('Previous page')),
          if (_offset + 24 < _count(snapshot.data?['total'])) TextButton(onPressed: () => _page(_offset + 24), child: const Text('Next page')),
        ]),
      ]);
    })),
  ]));
}
