import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/study_activity.dart';
import '../core/study_state_store.dart';
import '../widgets/glass_components.dart';
import '../widgets/native_ui.dart';

typedef _StudySuggestion = ({
  StudyActivity activity,
  String course,
  double? progress,
});

class StudyToday extends StatefulWidget {
  const StudyToday({
    super.key,
    required this.api,
    required this.scope,
    required this.courses,
    required this.nextExamCode,
    required this.revision,
    required this.onOpen,
  });

  final ApiClient api;
  final String scope;
  final List<String> courses;
  final String? nextExamCode;
  final int revision;
  final ValueChanged<String> onOpen;

  @override
  State<StudyToday> createState() => _StudyTodayState();
}

class _StudyTodayState extends State<StudyToday> {
  late Future<_StudySuggestion?> _suggestion = _load();

  @override
  void didUpdateWidget(StudyToday old) {
    super.didUpdateWidget(old);
    if (old.scope != widget.scope ||
        old.revision != widget.revision ||
        old.nextExamCode != widget.nextExamCode ||
        old.courses.join(',') != widget.courses.join(',')) {
      _suggestion = _load();
    }
  }

  Future<_StudySuggestion?> _load() async {
    if (widget.courses.isEmpty) return null;
    final courses = widget.courses;
    final scope = widget.scope;
    final nextExam = widget.nextExamCode;
    final api = widget.api;
    final activity = await StudyActivity.read(scope);
    final recent = activity.course;
    final course = recent != null && courses.contains(recent)
        ? recent
        : nextExam != null && courses.contains(nextExam)
        ? nextExam
        : courses.first;
    double? progress;
    try {
      progress = await StudyStateStore(
        api: api,
        courseCode: course,
        userId: scope == 'guest' ? null : scope,
      ).cachedProgress();
    } catch (_) {
      // The recommendation remains available without cached progress.
    }
    return (activity: activity, course: course, progress: progress);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_StudySuggestion?>(
    key: ValueKey(widget.scope),
    future: _suggestion,
    builder: (context, snapshot) {
      final suggestion = snapshot.data;
      if (suggestion == null || !widget.courses.contains(suggestion.course)) {
        return const SizedBox.shrink();
      }
      final streak = suggestion.activity.streak(DateTime.now());
      final recent = suggestion.course == suggestion.activity.course;
      final progress = suggestion.progress;
      final theme = Theme.of(context);
      final color = theme.colorScheme;
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: GlassSurface(
          onTap: () => widget.onOpen(suggestion.course),
          padding: const EdgeInsets.fromLTRB(11, 9, 10, 9),
          child: Row(
            children: [
              Icon(Icons.menu_book_outlined, color: color.primary, size: 22),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      recent
                          ? 'Continue ${suggestion.course}'
                          : 'Revise ${suggestion.course}',
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (progress != null)
                          '${(progress * 100).round()}% read'
                        else
                          'Start with 15 minutes',
                        if (streak > 0) '$streak-day study streak',
                      ].join(' · '),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: color.onSurfaceVariant,
                      ),
                    ),
                    if (progress != null) ...[
                      const SizedBox(height: 5),
                      TweenAnimationBuilder<double>(
                        tween: Tween(end: progress),
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        builder: (context, value, _) => LinearProgressIndicator(
                          minHeight: 3,
                          borderRadius: BorderRadius.circular(3),
                          value: value,
                          semanticsLabel: 'Course units read',
                          semanticsValue: '${(progress * 100).round()}%',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: color.primary),
            ],
          ),
        ),
      );
    },
  );
}

class StudyRewards extends StatelessWidget {
  const StudyRewards({super.key, required this.activity});
  final Future<StudyActivity> activity;

  @override
  Widget build(BuildContext context) => NuPage(
    title: 'Rewards',
    child: ListView(
      padding: const EdgeInsets.all(14),
      children: [
        FutureBuilder<StudyActivity>(
          future: activity,
          builder: (context, snapshot) {
            final days = snapshot.data?.streak(DateTime.now());
            return GlassHero(
              title: days == null
                  ? 'Study streak'
                  : days == 0
                  ? 'Start your study streak'
                  : '$days-day study streak',
              subtitle: 'Mark a course unit as read to record a study day.',
              icon: Icons.local_fire_department_outlined,
              compact: true,
            );
          },
        ),
        const NuTitle('Coming Soon'),
        GlassRow(
          icon: Icons.person_add_alt_outlined,
          title: 'Refer & Earn',
          subtitle: 'Invite students and track eligible referral rewards.',
          onTap: () => pushNu(
            context,
            const NuPage(
              title: 'Refer & Earn',
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: GlassHero(
                    title: 'Coming Soon',
                    subtitle: 'Referral codes and rewards will appear here when the programme opens.',
                    icon: Icons.person_add_alt_outlined,
                    compact: true,
                  ),
                ),
              ),
            ),
          ),
        ),
        const GlassRow(
          icon: Icons.redeem_outlined,
          title: 'App offers',
          subtitle:
              'See eligible offers and campaign dates here when available.',
        ),
      ],
    ),
  );
}
