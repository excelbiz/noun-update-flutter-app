import 'package:flutter/material.dart';

import '../core/published_updates.dart';
import '../widgets/glass_components.dart';
import '../widgets/native_ui.dart';
import '../widgets/published_story.dart';
import 'native_timetable.dart';

/// An entry point to the app's study assistance, using each student's own timetable.
class ScholarStudy extends StatelessWidget {
  const ScholarStudy({
    super.key,
    required this.nextExam,
    required this.hasCourses,
    required this.onOpen,
    this.bottomInset = 0,
  });

  final TimetableEntry? nextExam;
  final bool hasCourses;
  final ValueChanged<String> onOpen;
  final double bottomInset;

  @override
  Widget build(BuildContext context) {
    final next = nextExam;
    final nextAction = switch (next?.category) {
      TimetableFormat.eExam => ('mock', 'Practise an E-Exam'),
      TimetableFormat.pop => ('pop-practice', 'Practise a written answer'),
      TimetableFormat.practical => ('courses', 'Review your course material'),
      _ => ('personalized-timetable', 'Open my timetable'),
    };
    return ListView(
      key: const PageStorageKey('scholar-study'),
      padding: EdgeInsets.fromLTRB(13, 10, 13, 18 + bottomInset),
      children: [
        const GlassHero(
          title: 'Your study assistant',
          subtitle: 'How can I help you study today?',
          icon: Icons.memory_rounded,
          compact: true,
        ),
        const NuTitle('Your next study step'),
        if (next != null)
          GlassRow(
            icon: Icons.event_available_outlined,
            title: [
              next.courseCode,
              next.courseTitle,
            ].where((part) => part.isNotEmpty).join(' – '),
            subtitle: [
              next.date,
              next.formatLabel,
              nextAction.$2,
            ].where((part) => part.isNotEmpty).join(' · '),
            onTap: () => onOpen(nextAction.$1),
            highlight: true,
          )
        else
          GlassRow(
            icon: Icons.calendar_month_outlined,
            title: hasCourses ? 'Plan your revision' : 'Add your courses',
            subtitle: hasCourses
                ? 'Set tasks for your next study session'
                : 'Use your courses and exam dates to choose what to study',
            onTap: () => onOpen(hasCourses ? 'study-hub' : 'my-courses'),
            highlight: true,
          ),
        const NuTitle('Study with AI'),
        GlassRow(
          icon: Icons.text_snippet_outlined,
          title: 'Smart Course Summary',
          subtitle: 'Get an explanation of a unit in your course material',
          onTap: () => onOpen('course-summary'),
        ),
        GlassRow(
          icon: Icons.edit_note_outlined,
          title: 'TMA Solver',
          subtitle: 'Work through a question and its explanation',
          onTap: () => onOpen('tma-solver'),
        ),
        const NuTitle('Practise for exams'),
        GlassRow(
          icon: Icons.laptop_mac_outlined,
          title: 'Mock E-Exam',
          subtitle: 'Practise timed objective questions',
          onTap: () => onOpen('mock'),
        ),
        GlassRow(
          icon: Icons.assignment_outlined,
          title: 'POP Exam Practice',
          subtitle: 'Write answers and review your feedback',
          onTap: () => onOpen('pop-practice'),
        ),
      ],
    );
  }
}

class ResultCheck extends StatelessWidget {
  const ResultCheck({
    super.key,
    required this.updates,
    required this.onRead,
    required this.onCgpa,
  });

  final PublishedUpdates updates;
  final ValueChanged<PublishedPost> onRead;
  final VoidCallback onCgpa;

  @override
  Widget build(BuildContext context) => NuPage(
    title: 'Result Check',
    child: ListenableBuilder(
      listenable: updates,
      builder: (context, _) {
        const sources = PublishedUpdates.homeSources;
        final notices = updates
            .posts(sources)
            .where((item) => item.notificationCategory == 'Results')
            .toList();
        return RefreshIndicator(
          onRefresh: () => updates.refresh(sources),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(13, 10, 13, 24),
            children: [
              const GlassHero(
                title: 'Result updates',
                subtitle: 'Personal results are available in your NOUN student portal.',
                icon: Icons.bar_chart_rounded,
              ),
              const SizedBox(height: 10),
              GlassRow(
                icon: Icons.calculate_outlined,
                title: 'Estimate your CGPA',
                subtitle: 'Enter your released grades and credit units',
                onTap: onCgpa,
              ),
              const NuTitle('Result announcements'),
              if (notices.isEmpty)
                const NuPanel(
                  child: Text('No result announcements in the latest updates.'),
                ),
              for (final notice in notices)
                Padding(
                  padding: const EdgeInsets.only(bottom: 7),
                  child: PublishedStoryCard(
                    post: notice,
                    onTap: () => onRead(notice),
                  ),
                ),
            ],
          ),
        );
      },
    ),
  );
}
