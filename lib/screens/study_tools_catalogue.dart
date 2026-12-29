import 'package:flutter/material.dart';

import '../core/native_routes.dart';
import '../core/feature_help.dart';
import '../widgets/glass_components.dart';
import '../widgets/native_ui.dart';
import '../widgets/study_ui.dart';

class StudyToolsCatalogue extends StatefulWidget {
  const StudyToolsCatalogue(
      {super.key,
      required this.services,
      required this.pins,
      required this.onOpen,
      required this.onPin,
      this.bottomInset = 0});
  final List<Map<String, dynamic>> services;
  final Set<String> pins;
  final double bottomInset;
  final ValueChanged<Map<String, dynamic>> onOpen;
  final ValueChanged<String> onPin;
  @override
  State<StudyToolsCatalogue> createState() => _StudyToolsCatalogueState();
}

class _StudyToolsCatalogueState extends State<StudyToolsCatalogue> {
  final search = TextEditingController();
  String query = '', tab = 'All';
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  String group(StudentRoute route) => switch (route) {
        StudentRoute.mock ||
        StudentRoute.pastQuestions ||
        StudentRoute.tmaArchive ||
        StudentRoute.tmaSolver ||
        StudentRoute.courseSummary ||
        StudentRoute.examSummary ||
        StudentRoute.popPractice =>
          'Exam prep',
        StudentRoute.materials ||
        StudentRoute.courses ||
        StudentRoute.studyHub ||
        StudentRoute.lectures ||
        StudentRoute.voiceReader ||
        StudentRoute.growth ||
        StudentRoute.community =>
          'Study',
        StudentRoute.timetable ||
        StudentRoute.calendar ||
        StudentRoute.fees ||
        StudentRoute.cgpa =>
          'Planning',
        _ => 'Account & help',
      };

  @override
  Widget build(BuildContext context) {
    const groups = ['Exam prep', 'Study', 'Planning', 'Account & help'];
    const tabs = ['All', 'Pinned', ...groups];
    final unique = <StudentRoute, Map<String, dynamic>>{};
    for (final service in widget.services) {
      final route = studentRoute('${service['id']}');
      if (route != null &&
          ![
            StudentRoute.home,
            StudentRoute.tools,
            StudentRoute.feed,
            StudentRoute.account,
          ].contains(route)) {
        // Some genuinely different information pages share a route.
        if (route != StudentRoute.info)
          unique.putIfAbsent(route, () => service);
      }
    }
    final menu = <Map<String, dynamic>>[
      ...unique.values,
      ...widget.services
          .where((s) => studentRoute('${s['id']}') == StudentRoute.info),
    ];
    String describe(String id) => guideForService(id)?.purpose ?? serviceCaption(id);
    final shown = menu.where((s) {
      final id = '${s['id']}', route = studentRoute('${s['id']}')!;
      if (tab == 'Pinned' && !widget.pins.contains(id)) return false;
      if (groups.contains(tab) && group(route) != tab) return false;
      return '${serviceLabel(id, '${s['label']}')} ${describe(id)} ${group(route)}'
          .toLowerCase()
          .contains(query);
    }).toList();
    return CustomScrollView(
      key: const PageStorageKey('all-tools'),
      slivers: [
        SliverPadding(
            padding: const EdgeInsets.fromLTRB(13, 12, 13, 8),
            sliver: SliverList.list(children: [
              const GlassHero(
                  title: 'All Tools',
                  subtitle:
                      'Everything you need for study, revision and planning.',
                  icon: Icons.apps_rounded),
              const SizedBox(height: 12),
              StudySearch(
                  hint: 'Find a tool',
                  controller: search,
                  onChanged: (value) =>
                      setState(() => query = value.trim().toLowerCase())),
              const SizedBox(height: 8),
              SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [
                    for (final name in tabs)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                            label: Text(name),
                            showCheckmark: false,
                            selected: tab == name,
                            onSelected: (_) => setState(() => tab = name)),
                      ),
                  ])),
              if (shown.isEmpty) ...[
                const SizedBox(height: 12),
                StudyNotice(
                    title: tab == 'Pinned' && query.isEmpty
                        ? 'Your shortcuts go here'
                        : 'No tools found',
                    message: tab == 'Pinned' && query.isEmpty
                        ? 'Pin a tool to keep it within easy reach.'
                        : 'Try another search or choose All.'),
              ],
            ])),
        for (final section in groups)
          if (shown
              .any((s) => group(studentRoute('${s['id']}')!) == section)) ...[
            SliverToBoxAdapter(
                child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13),
              child: NuTitle(section),
            )),
            SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 13),
                sliver: SliverList.list(
                  children: [
                    for (final s in shown.where(
                        (s) => group(studentRoute('${s['id']}')!) == section))
                      Padding(
                          padding: const EdgeInsets.only(bottom: 7),
                          child: StudyFileRow(
                            icon: GlassLineIcon(serviceIcon('${s['id']}'),
                                tone: serviceColour('${s['id']}'), size: 40),
                            title: serviceLabel('${s['id']}', '${s['label']}'),
                            subtitle: describe('${s['id']}'),
                            onTap: () => widget.onOpen(s),
                            trailing: IconButton(
                              tooltip: widget.pins.contains(s['id'])
                                  ? 'Unpin tool'
                                  : 'Pin tool',
                              icon: Icon(
                                  widget.pins.contains(s['id'])
                                      ? Icons.push_pin_rounded
                                      : Icons.push_pin_outlined,
                                  size: 17),
                              color: Theme.of(context).colorScheme.primary,
                              onPressed: () => widget.onPin('${s['id']}'),
                            ),
                          )),
                  ],
                )),
          ],
        SliverToBoxAdapter(child: SizedBox(height: 22 + widget.bottomInset)),
      ],
    );
  }
}
