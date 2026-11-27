import 'package:flutter/material.dart';
import '../core/api_client.dart';
import '../widgets/glass_components.dart';
import '../widgets/native_ui.dart';
import 'native_tools.dart';

class NativePastQuestions extends StatefulWidget {
  const NativePastQuestions({super.key, required this.api, this.course});
  final ApiClient api;
  final String? course;
  @override
  State<NativePastQuestions> createState() => _NativePastQuestionsState();
}

class _NativePastQuestionsState extends State<NativePastQuestions> {
  late final code = TextEditingController(text: widget.course ?? '');
  Future<Map<String, dynamic>>? _search;
  String? _error;
  @override
  void initState() {
    super.initState();
    if (widget.course != null) _search = _request();
  }

  @override
  void dispose() {
    code.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> _request() => widget.api
      .getJson(
          '/past-questions?q=${Uri.encodeQueryComponent(code.text.trim().toUpperCase())}')
      .then(unpack);
  void _submit() {
    if (!RegExp(r'^[A-Z0-9-]{3,20}$')
        .hasMatch(code.text.trim().toUpperCase())) {
      setState(() => _error = 'Enter a course code, such as GST101.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _search = _request();
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) => NuPage(
      title: 'Past Questions',
      child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 7, 14, 20),
          children: [
            const GlassHero(
                title: 'Past Questions',
                subtitle: 'Practise with published e-Exam and POP papers',
                icon: Icons.article_outlined,
                compact: true),
            const SizedBox(height: 12),
            TextField(
                controller: code,
                textCapitalization: TextCapitalization.characters,
                maxLength: 20,
                decoration: InputDecoration(
                    labelText: 'Course code',
                    hintText: 'e.g. GST101',
                    prefixIcon: const Icon(Icons.search),
                    counterText: '',
                    errorText: _error),
                onSubmitted: (_) => _submit()),
            const SizedBox(height: 8),
            GlassAction(label: 'Search Past Questions', onPressed: _submit),
            const SizedBox(height: 10),
            if (_search != null)
              FutureBuilder(
                  future: _search,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done)
                      return const LinearProgressIndicator();
                    if (snapshot.hasError)
                      return AsyncError(snapshot.error!, _submit);
                    final rows = records(snapshot.data?['items']);
                    if (rows.isEmpty)
                      return const NuPanel(
                          child: Text(
                              'No past questions have been published for this search yet.'));
                    return Column(children: [
                      for (final row in rows)
                        GlassRow(
                            icon: Icons.picture_as_pdf_outlined,
                            tone: nuRed,
                            title: '${row['title']}',
                            subtitle: [row['exam'], row['period']]
                                .where((v) => v != null && v != 'Not specified')
                                .join(' · '),
                            onTap: () => pushNu(
                                context,
                                NativePdf(
                                    api: widget.api,
                                    path: '${row['pdf_path']}',
                                    title: '${row['title']}'))),
                    ]);
                  }),
          ]));
}
