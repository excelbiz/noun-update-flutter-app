import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api_client.dart';
import '../core/app_config.dart';
import '../core/archive_catalogue.dart';
import '../widgets/glass_components.dart';
import '../widgets/native_ui.dart';
import '../widgets/study_ui.dart';

class NativeTmaSolver extends StatefulWidget {
  const NativeTmaSolver({
    super.key,
    required this.api,
    required this.signedIn,
    required this.onSignIn,
    this.course = '',
    this.onWallet,
    this.onAnswer,
  });
  final ApiClient api;
  final bool signedIn;
  final Future<bool> Function() onSignIn;
  final String course;
  final VoidCallback? onWallet;
  final VoidCallback? onAnswer;

  @override
  State<NativeTmaSolver> createState() => _NativeTmaSolverState();
}

class _NativeTmaSolverState extends State<NativeTmaSolver> {
  static final coursePattern = RegExp(r'^[A-Z]{2,8}[0-9]{3,4}$');
  static final blankPattern = RegExp(
      r'_{2,}|\.{3,}|…|\[\s*(?:_+|\.{2,})?\s*\]|\b(?:fill\s+in\s+the\s+(?:blank|gap)s?|complete\s+the\s+(?:sentence|statement))\b',
      caseSensitive: false);
  final form = GlobalKey<FormState>();
  late final course = TextEditingController(text: widget.course);
  final question = TextEditingController();
  final options = TextEditingController();
  final resultKey = GlobalKey();
  late bool signedIn = widget.signedIn;
  Future<int>? quote;
  bool blank = false, sending = false;
  String? tma;
  Object? failure;
  Map<String, dynamic>? result;

  @override
  void initState() {
    super.initState();
    if (signedIn && !AppConfig.playStoreEdition) quote = price();
  }

  Future<int> price() async {
    final data = unpack(await widget.api.getJson('/tma-solver/config'));
    final amount = data['amount_minor'];
    if (data['enabled'] != true ||
        data['currency'] != 'NGN' ||
        amount is! int ||
        amount <= 0) {
      throw const ApiException(
          'The TMA Solver is not available yet. The archive remains free.');
    }
    return amount;
  }

  Future<void> signIn() async {
    if (!await widget.onSignIn() || !mounted) return;
    setState(() {
      signedIn = true;
      if (!AppConfig.playStoreEdition) quote = price();
      failure = null;
    });
  }

  @override
  void dispose() {
    course.dispose();
    question.dispose();
    options.dispose();
    super.dispose();
  }

  Future<void> ask(int amount) async {
    if (sending || !(form.currentState?.validate() ?? false)) return;
    final session = widget.api.sessionGeneration;
    final code = normalizeArchiveCode(course.text);
    final fillIn = blank || hasAutomaticBlank;
    FocusScope.of(context).unfocus();
    final values = <String, dynamic>{
      'course_code': code,
      'question_type': fillIn ? 'fitg' : 'auto',
      'tma': tma,
      'question': question.text.trim(),
      'options': fillIn ? '' : options.text.trim(),
      'expected_price_minor': amount,
    };
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Check $code answer?'),
        content: Text(
            'A new successful answer costs ${naira(amount)} from your Central Wallet. A previously purchased answer retrieved by the solver costs nothing.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('Confirm · ${naira(amount)}')),
        ],
      ),
    );
    if (accepted != true ||
        !mounted ||
        sending ||
        session != widget.api.sessionGeneration) {
      return;
    }
    setState(() {
      sending = true;
      failure = null;
      result = null;
    });
    try {
      final data =
          unpack(await widget.api.postJson('/tma-solver/answer', values));
      if (!mounted || session != widget.api.sessionGeneration) return;
      setState(() => result = data);
      widget.onAnswer?.call();
      _scrollToAnswer();
    } catch (error) {
      if (mounted && session == widget.api.sessionGeneration) {
        setState(() {
          failure = error is ApiException
              ? error
              : const ApiException(
                  'The answer could not be confirmed. Check your wallet history before retrying the same question.',
                  code: 'TMA_CHECK_RESULT');
          if (error is ApiException && error.code == 'TMA_PRICE_CHANGED')
            quote = price();
        });
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  void _scrollToAnswer() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = resultKey.currentContext;
      if (target != null && mounted) {
        Scrollable.ensureVisible(target, duration: const Duration(milliseconds: 230));
      }
    });
  }

  Future<void> _savedAnswers() async {
    if (!signedIn) await signIn();
    if (!mounted || !signedIn) return;
    final session=widget.api.sessionGeneration;
    final id=await pushNu<int>(context,_SavedTmaAnswers(api:widget.api));
    if (!mounted || id==null || session!=widget.api.sessionGeneration) return;
    setState(() {sending=true;failure=null;});
    try {
      final saved=unpack(await widget.api.getJson('/tma-solver/history/$id'));
      if (!mounted || session!=widget.api.sessionGeneration) return;
      course.text='${saved['course_code']}';
      question.clear();
      options.clear();
      setState(() {tma='${saved['tma']}';blank=false;result=saved;});
      _scrollToAnswer();
    } catch (error) {
      if (mounted && session==widget.api.sessionGeneration) setState(()=>failure=error);
    } finally {
      if (mounted) setState(()=>sending=false);
    }
  }

  bool get hasAutomaticBlank =>
      options.text.trim().isEmpty && blankPattern.hasMatch(question.text);

  void nextQuestion() {
    question.clear();
    options.clear();
    setState(() {
      blank = false;
      failure = null;
      result = null;
    });
  }

  Widget answerPanel() {
    final payload = result!;
    final answer = _map(payload['answer']);
    String field(String key) => '${answer[key] ?? ''}'.trim();
    final label = field('answer_label');
    final evidence = field('evidence_quote');
    final reference = field('material_reference');
    final score = answer['confidence_score'];
    final confidence = field('confidence_label');
    final basis = field('confidence_basis');
    final page = answer['material_page'];
    final line = answer['material_line'];
    final source = switch (field('answer_source')) {
      'verified' => 'Matched to a verified answer',
      'ai' => 'AI-assisted explanation',
      _ => 'Saved study answer',
    };
    return GlassSurface(
      key: resultKey,
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(source, style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 7),
        SelectableText(
            '${label.isEmpty ? '' : '$label · '}${field('answer_text')}',
            style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        if (field('explanation').isNotEmpty)
          SelectableText(field('explanation'),
              style: const TextStyle(height: 1.45)),
        if (score is int && score >= 0 && score <= 100) ...[
          const SizedBox(height: 8),
          Text(
            'Estimated confidence $score%${confidence.isEmpty ? '' : ' · $confidence'}',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          if (basis.isNotEmpty) Text(basis),
        ],
        if (evidence.isNotEmpty) ...[
          const NuTitle('Course material'),
          SelectableText(evidence,
              style:
                  const TextStyle(fontStyle: FontStyle.italic, height: 1.45)),
        ],
        if (reference.isNotEmpty) SelectableText(reference),
        if (page is int || line is int)
          Text([
            if (page is int) 'Page $page',
            if (line is int) 'Line $line',
          ].join(' · ')),
        const SizedBox(height: 8),
        Text(payload['already_paid'] == true
            ? 'Previously purchased · No new charge'
            : '${naira(payload['charged_minor'])} charged to your Central Wallet'),
        const SizedBox(height: 8),
        TextButton(onPressed: nextQuestion, child: const Text('Next question')),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => AppConfig.playStoreEdition ? NuPage(
      title: 'Saved TMA Answers',
      child: ListView(padding: const EdgeInsets.all(16), children: [
        const GlassHero(title: 'Review your saved answers', subtitle: 'Open explanations already saved to your NOUN Update account.', icon: Icons.history),
        const SizedBox(height: 10),
        GlassAction(label: signedIn ? 'Find saved answers' : 'Sign in', onPressed: sending ? null : _savedAnswers),
        if (failure != null) AsyncError(failure!, _savedAnswers),
        if (result != null) answerPanel(),
      ]),
    ) : NuPage(
      title: 'TMA Solver',
      actions:[IconButton(tooltip:'Saved answers',onPressed:sending?null:_savedAnswers,icon:const Icon(Icons.history))],
      child: ListView(
        padding: const EdgeInsets.fromLTRB(13, 12, 13, 26),
        children: [
          const GlassHero(
            title: 'Work through a TMA question',
            subtitle:
                'Get an explanation to use alongside your course material.',
            icon: Icons.auto_awesome_outlined,
          ),
          const SizedBox(height: 11),
          if (!signedIn)
            StudyNotice(
              title: 'Sign in to use the solver',
              message:
                  'The solver uses your existing NOUN Update account and Central Wallet. The TMA Archive is available without signing in.',
              action: 'Sign in',
              onTap: signIn,
            )
          else
            FutureBuilder<int>(
                future: quote,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const LinearProgressIndicator(
                        minHeight: 2,
                        semanticsLabel: 'Checking the current solver price');
                  }
                  final amount = snapshot.data;
                  if (amount == null) {
                    return StudyError(
                      feature: 'TMA Solver',
                      error:
                          snapshot.error ?? 'The price could not be checked.',
                      retry: () => setState(() => quote = price()),
                      signIn: signIn,
                    );
                  }
                  return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        StudyNotice(
                          title: '${naira(amount)} per new successful answer',
                          message:
                              'The website solver checks for saved answers first. Use it to understand the question and verify the explanation in your course material. Do not paste student IDs or login details.',
                          icon: Icons.account_balance_wallet_outlined,
                        ),
                        const SizedBox(height: 10),
                        Form(
                            key: form,
                            child: GlassSurface(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    TextFormField(
                                      controller: course,
                                      enabled: !sending,
                                      textCapitalization:
                                          TextCapitalization.characters,
                                      inputFormatters: [
                                        LengthLimitingTextInputFormatter(16)
                                      ],
                                      decoration: const InputDecoration(
                                          labelText: 'Course code',
                                          hintText: 'GST101'),
                                      validator: (value) => coursePattern
                                              .hasMatch(normalizeArchiveCode(
                                                  value ?? ''))
                                          ? null
                                          : 'Enter a code like GST101.',
                                    ),
                                    const SizedBox(height: 9),
                                    DropdownButtonFormField<String>(
                                      initialValue: tma,
                                      decoration: const InputDecoration(
                                          labelText: 'Assignment'),
                                      items: [
                                        for (final n in ['1', '2', '3'])
                                          DropdownMenuItem(
                                              value: n, child: Text('TMA $n'))
                                      ],
                                      validator: (value) => value == null
                                          ? 'Select TMA 1, 2 or 3.'
                                          : null,
                                      onChanged: sending
                                          ? null
                                          : (value) =>
                                              setState(() => tma = value),
                                    ),
                                    const SizedBox(height: 7),
                                    Wrap(spacing: 8, children: [
                                      ChoiceChip(
                                          label: const Text('Multiple choice'),
                                          selected: !blank,
                                          onSelected: sending
                                              ? null
                                              : (_) => setState(
                                                  () => blank = false)),
                                      ChoiceChip(
                                          label:
                                              const Text('Fill in the blank'),
                                          selected: blank,
                                          onSelected: sending
                                              ? null
                                              : (_) =>
                                                  setState(() => blank = true)),
                                    ]),
                                    const SizedBox(height: 8),
                                    TextFormField(
                                      controller: question,
                                      enabled: !sending,
                                      minLines: 3,
                                      maxLines: 6,
                                      maxLength: 3200,
                                      decoration: const InputDecoration(
                                          labelText: 'Question',
                                          alignLabelWithHint: true),
                                      validator: (value) =>
                                          (value ?? '').trim().length < 12
                                              ? 'Paste the complete question.'
                                              : null,
                                    ),
                                    if (!blank)
                                      TextFormField(
                                        controller: options,
                                        enabled: !sending,
                                        minLines: 3,
                                        maxLines: 8,
                                        maxLength: 3200,
                                        decoration: const InputDecoration(
                                            labelText: 'Answer options',
                                            hintText: 'One option per line',
                                            helperText:
                                                'Leave empty for a question with a marked blank.',
                                            helperMaxLines: 2,
                                            alignLabelWithHint: true),
                                        validator: (value) {
                                          if (hasAutomaticBlank) return null;
                                          final lines = (value ?? '')
                                              .split(RegExp(r'\r?\n'))
                                              .where((line) =>
                                                  line.trim().isNotEmpty);
                                          return lines.length >= 2 &&
                                                  lines.length <= 8
                                              ? null
                                              : 'Enter two to eight options, one per line.';
                                        },
                                      ),
                                    if (sending)
                                      const LinearProgressIndicator(
                                          semanticsLabel:
                                              'Checking your question'),
                                    const SizedBox(height: 8),
                                    if (sending)
                                      const Padding(
                                          padding: EdgeInsets.all(8),
                                          child: Text(
                                              'Checking verified answers and course material…'))
                                    else
                                      GlassAction(
                                          label: 'Review and check answer',
                                          icon: Icons.auto_awesome_outlined,
                                          onPressed: () => ask(amount)),
                                  ],
                                ))),
                      ]);
                }),
          if (failure != null) ...[
            const SizedBox(height: 9),
            StudyNotice(
              title: 'Answer not ready',
              message: '$failure',
              action: failure is ApiException &&
                      ['TMA_CHECK_RESULT', 'TMA_WALLET_FUNDS']
                          .contains((failure as ApiException).code)
                  ? 'Open wallet'
                  : null,
              onTap: widget.onWallet,
            ),
          ],
          if (result != null) ...[const SizedBox(height: 10), answerPanel()],
          const SizedBox(height: 9),
          const Text(
              'Study guidance only. This tool does not submit assignments to NOUN.'),
        ],
      ));
}

class _SavedTmaAnswers extends StatefulWidget {
  const _SavedTmaAnswers({required this.api});
  final ApiClient api;
  @override
  State<_SavedTmaAnswers> createState()=>_SavedTmaAnswersState();
}

class _SavedTmaAnswersState extends State<_SavedTmaAnswers> {
  late var _answers=_load();
  Future<List<Map<String,dynamic>>> _load() async => records(unpack(await widget.api.getJson('/tma-solver/history'))['items']);

  @override
  Widget build(BuildContext context)=>NuPage(title:'Saved TMA answers',child:FutureBuilder(
    future:_answers,builder:(context,snapshot){
      if(snapshot.connectionState!=ConnectionState.done) return const Center(child:CircularProgressIndicator());
      if(snapshot.hasError)return Padding(padding:const EdgeInsets.all(14),child:StudyError(
        feature:'Saved answers',error:snapshot.error!,retry:()=>setState(()=>_answers=_load())));
      final rows=snapshot.data??[];
      return ListView(padding:const EdgeInsets.all(14),children:[
        if(rows.isEmpty)const StudyNotice(title:'No saved answers yet',message:'Your completed solver requests will appear here.'),
        for(final row in rows)GlassRow(icon:Icons.history_edu_outlined,title:"${row['course_code']} · TMA ${row['tma']}",
          subtitle:'${row['created_at']}',onTap:row['id'] is int?()=>Navigator.pop(context,row['id'] as int):null),
      ]);
    },
  ));
}

Map<String, dynamic> _map(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : const {};
