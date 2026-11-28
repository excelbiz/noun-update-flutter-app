import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/archive_catalogue.dart';
import '../widgets/glass_components.dart';
import '../widgets/native_ui.dart';
import '../widgets/study_ui.dart';
import 'native_tools.dart';

class NativePastQuestions extends StatefulWidget {
  const NativePastQuestions({
    super.key,
    required this.api,
    this.course,
    this.courses = const [],
    this.kind = ArchiveKind.past,
    this.onSolver,
  });
  final ApiClient api;
  final String? course;
  final List<String> courses;
  final ArchiveKind kind;
  final ValueChanged<String>? onSolver;

  @override
  State<NativePastQuestions> createState() => _NativePastQuestionsState();
}

class _NativePastQuestionsState extends State<NativePastQuestions> {
  late final controller = TextEditingController(text: widget.course ?? '');
  Future<List<ArchiveDocument>>? search;
  Timer? debounce;
  String? validation;
  String query = '';
  bool get tma => widget.kind == ArchiveKind.tma;
  String get title => tma ? 'TMA Archive' : 'Past Questions';

  @override
  void initState() {
    super.initState();
    final course = normalizeArchiveCode(controller.text);
    if (validArchiveCode(course)) {
      query = course;
      search = widget.api.archiveSearch(widget.kind, course);
    }
  }

  @override
  void dispose() {
    debounce?.cancel();
    controller.dispose();
    super.dispose();
  }

  void submit(String value, {bool edit = false}) {
    debounce?.cancel();
    final course = normalizeArchiveCode(value);
    if (!validArchiveCode(course)) {
      setState(() => validation = 'Enter a course code like GST101.');
      return;
    }
    if (!edit) {
      FocusScope.of(context).unfocus();
      controller.text = course;
    }
    setState(() {
      query = course;
      validation = null;
      search = widget.api.archiveSearch(widget.kind, course);
    });
  }

  void autoSearch(String value) {
    debounce?.cancel();
    if (!validArchiveCode(normalizeArchiveCode(value))) {
      if (query.isNotEmpty)
        setState(() {
          query = '';
          search = null;
        });
      return;
    }
    debounce = Timer(
        const Duration(milliseconds: 370), () => submit(value, edit: true));
  }

  void open(ArchiveDocument document) => pushNu(
      context,
      document.format == 'pdf'
          ? NativePdf(
              api: widget.api, path: document.path, title: document.title)
          : NativeArchiveText(api: widget.api, document: document));

  @override
  Widget build(BuildContext context) => NuPage(
        title: title,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(13, 12, 13, 22),
          children: [
            GlassHero(
              title: tma
                  ? 'Practise with past TMAs'
                  : 'Get familiar with the paper',
              subtitle: tma
                  ? 'Find past Tutor-Marked Assignments by course code. The archive is free.'
                  : 'Search published e-Exam and pen-on-paper questions and read them here.',
              icon: tma ? Icons.assignment_outlined : Icons.history_edu_rounded,
            ),
            const SizedBox(height: 11),
            if (widget.onSolver != null) ...[
              GlassRow(
                icon: Icons.auto_awesome_outlined,
                title: 'TMA Solver',
                subtitle:
                    'Paste a question and options to get an explained answer',
                onTap: () =>
                    widget.onSolver!(normalizeArchiveCode(controller.text)),
              ),
              const SizedBox(height: 8),
            ],
            StudySearch(
              hint: 'Enter a course code, e.g. GST101',
              controller: controller,
              onChanged: tma ? autoSearch : null,
              onSubmit: submit,
            ),
            if (validation != null)
              Padding(
                padding: const EdgeInsets.only(top: 5, left: 5),
                child: Text(validation!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            if (widget.courses.isNotEmpty) ...[
              const NuTitle('Your registered courses'),
              Wrap(spacing: 6, children: [
                for (final course in widget.courses.take(6))
                  ChoiceChip(
                      label: Text(course),
                      selected: query == course,
                      onSelected: (_) => submit(course)),
              ]),
            ],
            const SizedBox(height: 9),
            GlassAction(
              label: tma ? 'Search TMA archive' : 'Find past questions',
              icon: Icons.search,
              onPressed: () => submit(controller.text),
            ),
            const SizedBox(height: 10),
            if (search == null)
              StudyNotice(
                title: tma
                    ? 'Search the free archive'
                    : 'Find a paper by course code',
                message: tma
                    ? 'Past assignments help with revision. They may differ from your current TMA.'
                    : 'Search the published catalogue to see available exam periods and papers.',
                icon: Icons.article_outlined,
              )
            else
              FutureBuilder(
                future: search,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const LinearProgressIndicator(minHeight: 2);
                  }
                  if (snapshot.hasError) {
                    return StudyError(
                        feature: title,
                        error: snapshot.error!,
                        retry: () => submit(query));
                  }
                  final rows = snapshot.data ?? const <ArchiveDocument>[];
                  if (rows.isEmpty) {
                    return StudyNotice(
                      title: 'No papers for $query',
                      message:
                          'There are no published files for this search. Try another course code.',
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      NuTitle(
                          tma ? '$query archived TMAs' : '$query past papers',
                          subtitle:
                              '${rows.length} published file${rows.length == 1 ? '' : 's'}'),
                      for (final row in rows)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 7),
                          child: StudyFileRow(
                            icon: row.format == 'pdf'
                                ? const PdfFileBadge()
                                : const GlassLineIcon(
                                    Icons.description_outlined,
                                    size: 40),
                            title: row.title,
                            subtitle: [
                              row.format.toUpperCase(),
                              if (row.details.isNotEmpty) row.details
                            ].join('  ·  '),
                            onTap: () => open(row),
                          ),
                        ),
                    ],
                  );
                },
              ),
          ],
        ),
      );
}

class NativeArchiveText extends StatefulWidget {
  const NativeArchiveText(
      {super.key, required this.api, required this.document});
  final ApiClient api;
  final ArchiveDocument document;

  @override
  State<NativeArchiveText> createState() => _NativeArchiveTextState();
}

class _NativeArchiveTextState extends State<NativeArchiveText> {
  late var text = load();

  Future<String> load() async {
    final doc = widget.document;
    final bytes = await widget.api.getArchiveDocument(doc);
    try {
      final result = await compute(
          (payload) => decodeArchiveText(payload.$1, payload.$2),
          (bytes, doc.format));
      if (result.isNotEmpty) return result;
    } catch (_) {
      // The file may be corrupt, use an older encoding or contain images only.
    }
    throw const ApiException(
        'This archive file does not have a readable text preview.');
  }

  @override
  Widget build(BuildContext context) => NuPage(
        title: widget.document.title,
        child: FutureBuilder(
          future: text,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return ListView(padding: const EdgeInsets.all(13), children: [
                StudyError(
                    feature: 'Archive document',
                    error: snapshot.error!,
                    retry: () => setState(() => text = load())),
              ]);
            }
            if (!snapshot.hasData)
              return const Center(child: CircularProgressIndicator());
            return ListView(padding: const EdgeInsets.all(13), children: [
              if (widget.document.format != 'txt')
                const Padding(
                  padding: EdgeInsets.only(bottom: 10),
                  child: Text(
                      'Text preview. Original layout and some illustrations may be missing.'),
                ),
              GlassSurface(
                  padding: const EdgeInsets.all(14),
                  child: SelectableText(snapshot.data!,
                      style: const TextStyle(height: 1.55))),
            ]);
          },
        ),
      );
}
