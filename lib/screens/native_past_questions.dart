import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../widgets/glass_components.dart';
import '../widgets/native_ui.dart';
import '../widgets/study_ui.dart';
import 'native_tools.dart';

class NativePastQuestions extends StatefulWidget {
  const NativePastQuestions(
      {super.key, required this.api, this.course, this.courses = const []});
  final ApiClient api;
  final String? course;
  final List<String> courses;
  @override
  State<NativePastQuestions> createState() => _NativePastQuestionsState();
}

class _NativePastQuestionsState extends State<NativePastQuestions> {
  late final controller = TextEditingController(text: widget.course ?? '');
  Future<Map<String, dynamic>>? search;
  String? validation;
  String query = '';
  String normalized(String value) =>
      value.replaceAll(RegExp(r'\s+'), '').toUpperCase();

  @override
  void initState() {
    super.initState();
    if (widget.course != null && valid(normalized(widget.course!))) {
      query = normalized(widget.course!);
      search = request(query);
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  bool valid(String value) => RegExp(r'^[A-Z0-9-]{3,20}$').hasMatch(value);
  Future<Map<String, dynamic>> request(String value) => widget.api
      .getJson(
        '/past-questions?q=${Uri.encodeQueryComponent(value)}',
      )
      .then(unpack);

  void submit(String value) {
    final course = normalized(value);
    if (!valid(course)) {
      setState(() => validation = 'Enter a course code like GST101.');
      return;
    }
    FocusScope.of(context).unfocus();
    controller.text = course;
    setState(() {
      query = course;
      validation = null;
      search = request(course);
    });
  }

  @override
  Widget build(BuildContext context) => NuPage(
        title: 'Past Questions',
        child: ListView(
            padding: const EdgeInsets.fromLTRB(13, 12, 13, 22),
            children: [
              const GlassHero(
                title: 'Get familiar with the paper',
                subtitle:
                    'Find published e-Exam and pen-on-paper questions. Open the PDF right here.',
                icon: Icons.history_edu_rounded,
              ),
              const SizedBox(height: 12),
              StudySearch(
                  hint: 'Enter a course code, e.g. GST101',
                  controller: controller,
                  onSubmit: submit),
              if (validation != null)
                Padding(
                  padding: const EdgeInsets.only(top: 5, left: 5),
                  child: Text(validation!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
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
                  label: 'Find past questions',
                  icon: Icons.search,
                  onPressed: () => submit(controller.text)),
              const SizedBox(height: 10),
              if (search == null)
                const StudyNotice(
                    title: 'Find a paper by course code',
                    message:
                        'Search the published catalogue to see the available exam periods and PDFs.',
                    icon: Icons.article_outlined)
              else
                FutureBuilder(
                  future: search,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done)
                      return const LinearProgressIndicator(minHeight: 2);
                    if (snapshot.hasError)
                      return StudyError(
                          feature: 'Past Questions',
                          error: snapshot.error!,
                          retry: () => submit(query));
                    final rows = records(snapshot.data?['items']);
                    if (rows.isEmpty)
                      return StudyNotice(
                          title: 'No papers for $query',
                          message:
                              'There are no published PDFs for this search. Try another course code.');
                    return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          NuTitle('$query past papers',
                              subtitle:
                                  '${rows.length} published PDF${rows.length == 1 ? '' : 's'}'),
                          for (final row in rows)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 7),
                              child: StudyFileRow(
                                  icon: const PdfFileBadge(),
                                  title: '${row['title']}',
                                  subtitle: ['PDF', row['exam'], row['period']]
                                      .where((v) =>
                                          v != null &&
                                          '$v'.isNotEmpty &&
                                          v != 'Not specified')
                                      .join('  ·  '),
                                  onTap: () => pushNu(
                                      context,
                                      NativePdf(
                                          api: widget.api,
                                          path: '${row['pdf_path']}',
                                          title: '${row['title']}'))),
                            ),
                        ]);
                  },
                ),
            ]),
      );
}
