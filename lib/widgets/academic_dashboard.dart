import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../core/academic_period.dart';
import '../core/published_updates.dart';
import '../screens/native_timetable.dart';
import 'glass_components.dart';
import 'published_story.dart';

const dashboardAssets = 'assets/images/dashboard/';

class DashboardHeader extends StatelessWidget {
  const DashboardHeader({
    super.key,
    required this.wallet,
    required this.notifications,
    required this.onMenu,
    required this.onWallet,
  });

  final String wallet;
  final Widget notifications;
  final VoidCallback onMenu, onWallet;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 630),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(13, 0, 5, 0),
          child: Row(
            children: [
              Expanded(
                child: Tooltip(
                  message: 'Open navigation menu',
                  child: InkWell(
                    onTap: onMenu,
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      height: 48,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Row(
                          children: [
                            Image.asset(
                              'assets/images/noun_update_logo.png',
                              width: 42,
                              height: 37,
                              fit: BoxFit.contain,
                              excludeFromSemantics: true,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'NOUN\nUpdate',
                              style: TextStyle(
                                color: colors.primary,
                                fontSize: 17,
                                height: .93,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            Container(
                              margin: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              width: 1,
                              height: 27,
                              color: colors.onSurface.withValues(alpha: .5),
                            ),
                            Text(
                              'Your NOUN\nStudy Companion',
                              style: TextStyle(
                                color: colors.onSurface,
                                fontSize: 10.5,
                                height: 1.13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 7),
              Semantics(
                button: true,
                label: 'Wallet, $wallet',
                child: Tooltip(
                  message: 'Open wallet',
                  child: InkWell(
                    onTap: onWallet,
                    borderRadius: BorderRadius.circular(30),
                    child: ExcludeSemantics(
                      child: Container(
                        constraints: const BoxConstraints(
                          minHeight: 35,
                          maxWidth: 124,
                        ),
                        decoration: BoxDecoration(
                          color: colors.primaryContainer,
                          borderRadius: BorderRadius.circular(30),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.account_balance_wallet_outlined,
                              size: 17,
                              color: colors.primary,
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                wallet,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.onPrimaryContainer,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              notifications,
            ],
          ),
        ),
      ),
    );
  }
}

class DashboardShortcut extends StatelessWidget {
  const DashboardShortcut({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
    this.image,
    this.unread = false,
  });
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final String? image;
  final bool unread;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme;
    final width = MediaQuery.sizeOf(context).width;
    final size = width < 350 ? 46.0 : 55.0;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(13),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 1),
        child: Column(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: size,
                  height: size,
                  padding: const EdgeInsets.all(2.4),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: color.primary, width: 2),
                  ),
                  child: ClipOval(
                    child: image == null
                        ? DecoratedBox(
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [Color(0xff13874f), Color(0xff075638)],
                              ),
                            ),
                            child: Icon(
                              icon,
                              size: size * .47,
                              color: const Color(0xffdefae7),
                            ),
                          )
                        : Image.asset(
                            '$dashboardAssets$image',
                            fit: BoxFit.cover,
                            excludeFromSemantics: true,
                          ),
                  ),
                ),
                if (unread)
                  PositionedDirectional(
                    top: 1,
                    end: 1,
                    child: Container(
                      width: 11,
                      height: 11,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: color.error,
                        border: Border.all(color: color.surface, width: 1.5),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontSize: 10.2,
                fontWeight: FontWeight.w800,
                letterSpacing: 0,
                height: 1.12,
                color: color.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

List<TimetableEntry> dashboardUpcomingExams(
  TimetableSnapshot? timetable,
  DateTime now,
) {
  if (timetable == null || timetable.periodMismatch) return const [];
  final next = timetable.nextExam;
  final exams = <(String, DateTime, String?), TimetableEntry>{};
  for (final entry in [...timetable.items, ?next]) {
    final start = entry.examDateTime;
    if (entry.isPast || start == null || start.isBefore(now)) continue;
    exams.putIfAbsent((
      entry.registeredCourseCode ?? entry.courseCode,
      start,
      entry.format,
    ), () => entry);
  }
  return exams.values.toList()..sort(
    (first, second) => first.examDateTime!.compareTo(second.examDateTime!),
  );
}

String dashboardSemester(String? period, DateTime now) {
  final official = RegExp(r'^(\d{4})_([12])$').firstMatch(period ?? '');
  final current = AcademicPeriod.forDate(now);
  return official == null
      ? '${current.year} Semester ${current.part}'
      : '${official[1]} Semester ${official[2]}';
}

String dashboardAcademicPhase(Map<String, dynamic>? calendar, DateTime now) {
  final settings = calendar?['settings'];
  if (settings is Map && settings['enabled'] == false) return 'To be confirmed';
  final published = settings is Map ? settings['phase'] : null;
  if (published is String && published.trim().isNotEmpty) {
    return published.trim();
  }
  final events = calendar?['events'];
  if (events is! List) return 'To be confirmed';

  const phases = [
    (r'\b(examination|examinations|exams?|e-exam|pop)\b', 'Examination'),
    (r'\b(tma|assignment)\b', 'TMA'),
    (r'\b(practicals?|clinical|laboratory)\b', 'Practical'),
    (r'\b(registration|enrolment)\b', 'Registration'),
    (r'\b(tutorial|facilitation|learning|orientation)\b', 'Learning'),
    (r'\b(results?)\b', 'Results'),
    (r'\b(break|vacation)\b', 'Semester break'),
  ];
  final active = events
      .whereType<Map>()
      .where((event) {
        final start = DateTime.tryParse('${event['start_at'] ?? ''}');
        final end = DateTime.tryParse('${event['end_at'] ?? ''}') ?? start;
        if (start == null || end == null || now.isBefore(start)) return false;
        final last = end.hour == 0 && end.minute == 0
            ? end.add(const Duration(days: 1))
            : end;
        // An academic session entry can span both semesters.
        return now.isBefore(last) && end.difference(start).inDays <= 120;
      })
      .map(
        (event) => '${event['category'] ?? event['title'] ?? ''}'.toLowerCase(),
      );
  for (final (pattern, label) in phases) {
    if (active.any(RegExp(pattern).hasMatch)) return label;
  }
  return 'To be confirmed';
}

class AcademicDashboard extends StatelessWidget {
  const AcademicDashboard({
    super.key,
    required this.avatar,
    required this.statusShortcut,
    required this.quoteDashboard,
    required this.greeting,
    required this.studentDetails,
    required this.courseCount,
    required this.timetable,
    required this.calendar,
    required this.news,
    required this.onRefresh,
    required this.onOpen,
    required this.onNews,
    required this.onRead,
    required this.onReminders,
    required this.bottomInset,
    this.timetableLoading = false,
    this.timetableUnavailable = false,
    this.notice,
    this.studyToday,
  });

  final Widget avatar, statusShortcut, quoteDashboard;
  final String greeting, studentDetails;
  final int courseCount;
  final TimetableSnapshot? timetable;
  final Future<Map<String, dynamic>> calendar;
  final PublishedUpdates news;
  final Future<void> Function() onRefresh;
  final ValueChanged<String> onOpen;
  final ValueChanged<PostSource?> onNews;
  final ValueChanged<PublishedPost> onRead;
  final VoidCallback onReminders;
  final double bottomInset;
  final bool timetableLoading, timetableUnavailable;
  final Widget? notice, studyToday;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final exams = dashboardUpcomingExams(timetable, now);
    final details = studentDetails.trim();
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 630),
        child: RefreshIndicator(
          onRefresh: onRefresh,
          child: ListView(
            key: const PageStorageKey('academic-dashboard'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(12, 3, 12, 12 + bottomInset),
            children: [
              Row(
                children: [
                  const SizedBox(width: 4),
                  avatar,
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text.rich(
                          TextSpan(
                            text: greeting,
                            children: [
                              const WidgetSpan(
                                alignment: PlaceholderAlignment.middle,
                                child: ExcludeSemantics(
                                  child: Padding(
                                    padding: EdgeInsetsDirectional.only(
                                      start: 4,
                                    ),
                                    child: Icon(
                                      Icons.waving_hand_rounded,
                                      color: Color(0xffe7ad45),
                                      size: 15,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontSize: 16.5,
                            height: 1.15,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          details.isEmpty
                              ? 'Your NOUN Study Companion'
                              : details,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (notice != null) notice!,
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: DashboardShortcut(
                      label: 'Announcement Posts',
                      icon: Icons.campaign_outlined,
                      image: 'announcements.webp',
                      onTap: () => onNews(PostSource.announcements),
                    ),
                  ),
                  Expanded(
                    child: DashboardShortcut(
                      label: 'Exam Posts',
                      icon: Icons.assignment_outlined,
                      image: 'exams.webp',
                      onTap: () => onNews(PostSource.exams),
                    ),
                  ),
                  Expanded(
                    child: DashboardShortcut(
                      label: 'Reminders',
                      icon: Icons.calendar_month_outlined,
                      onTap: onReminders,
                    ),
                  ),
                  Expanded(
                    child: DashboardShortcut(
                      label: 'General News',
                      icon: Icons.newspaper_outlined,
                      image: 'news.webp',
                      onTap: () => onNews(PostSource.news),
                    ),
                  ),
                  Expanded(child: statusShortcut),
                ],
              ),
              const SizedBox(height: 9),
              FutureBuilder<Map<String, dynamic>>(
                future: calendar,
                builder: (context, snapshot) => _AcademicCard(
                  semester: dashboardSemester(timetable?.currentPeriod, now),
                  phase: dashboardAcademicPhase(snapshot.data, now),
                  courseCount: courseCount,
                  next: exams.firstOrNull,
                  now: now,
                  waiting: timetableLoading,
                  onTap: () => onOpen('academic-calendar-tab'),
                ),
              ),
              const SizedBox(height: 8),
              GlassSurface(
                radius: 14,
                highlight: true,
                onTap: () => onOpen('scholar-ai'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                child: Row(
                  children: [
                    const GlassLineIcon(Icons.memory_rounded, size: 36),
                    const SizedBox(width: 9),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Scholar AI',
                            style: TextStyle(
                              fontSize: 15.5,
                              height: 1.12,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'How can I help you study today?',
                            style: TextStyle(fontSize: 11.5, height: 1.2),
                          ),
                        ],
                      ),
                    ),
                    GlassLineIcon(
                      Icons.chevron_right_rounded,
                      size: 27,
                      tone: theme.colorScheme.primary,
                    ),
                  ],
                ),
              ),
              if (studyToday != null) studyToday!,
              const SizedBox(height: 8),
              DashboardTools(onOpen: onOpen),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final tool in [
                    (
                      'Premium Papers',
                      'premium-papers',
                      Icons.description_outlined,
                    ),
                    ('Rewards', 'study-rewards', Icons.redeem_outlined),
                  ]) ...[
                    if (tool.$2 == 'study-rewards') const SizedBox(width: 7),
                    Expanded(
                      child: GlassSurface(
                        onTap: () => onOpen(tool.$2),
                        padding: const EdgeInsets.all(9),
                        child: Row(
                          children: [
                            Icon(
                              tool.$3,
                              size: 18,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                tool.$1,
                                style: theme.textTheme.labelLarge,
                              ),
                            ),
                            const Icon(Icons.chevron_right_rounded, size: 17),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 5),
              _SectionHeading(
                title: 'Upcoming Exams',
                onTap: () => onOpen('personalized-timetable'),
              ),
              if (exams.isEmpty)
                GlassSurface(
                  onTap: () => onOpen(
                    courseCount == 0 ? 'my-courses' : 'personalized-timetable',
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Text(
                    timetableLoading
                        ? 'Checking your timetable…'
                        : courseCount == 0
                        ? 'Add your courses to see your upcoming exams.'
                        : timetableUnavailable ||
                              timetable?.periodMismatch == true
                        ? 'Check your current timetable for confirmed exam dates.'
                        : 'No upcoming exams on your timetable.',
                    style: theme.textTheme.bodySmall,
                  ),
                )
              else
                for (final entry in exams.take(2))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: _ExamCard(
                      entry: entry,
                      onTap: () => onOpen('personalized-timetable'),
                    ),
                  ),
              const SizedBox(height: 2),
              _SectionHeading(
                title: 'General News',
                onTap: () => onNews(PostSource.news),
              ),
              _LatestNews(updates: news, onRead: onRead),
              const SizedBox(height: 15),
              quoteDashboard,
            ],
          ),
        ),
      ),
    );
  }
}

class DashboardTools extends StatelessWidget {
  const DashboardTools({super.key, required this.onOpen});
  final ValueChanged<String> onOpen;

  static const _items = [
    ('my-courses', 'My Courses', Icons.school_outlined),
    ('courses', 'Course\nMaterials', CupertinoIcons.book),
    ('past-questions', 'Past\nQuestions', Icons.quiz_outlined),
    ('mock', 'Mock E-Exam', Icons.laptop_mac_outlined),
    ('pop-practice', 'POP\nPractice', Icons.ondemand_video_outlined),
    ('course-summary', 'Smart\nSummary', Icons.text_snippet_outlined),
    ('tma-solver', 'TMA Solver', Icons.edit_note_outlined),
    ('study-hub', 'Study Hub', Icons.layers_outlined),
    ('exam-summary', 'Exam\nSummary', Icons.summarize_outlined),
    ('personalized-timetable', 'Timetable', Icons.calendar_month_outlined),
    (
      'academic-calendar-tab',
      'Academic\nCalendar',
      Icons.event_available_outlined,
    ),
    ('wallet', 'Wallet', Icons.account_balance_wallet_outlined),
  ];

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scaled = MediaQuery.textScalerOf(context).scale(11);
      final columns = constraints.maxWidth < 305 && scaled > 14 ? 3 : 4;
      final height = 58.0 + (scaled - 11).clamp(0, 22) * 2.5;
      final colors = Theme.of(context).colorScheme;
      return GridView.builder(
        key: const ValueKey('dashboard-tools'),
        shrinkWrap: true,
        primary: false,
        padding: EdgeInsets.zero,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisExtent: height,
          mainAxisSpacing: 5,
          crossAxisSpacing: 6,
        ),
        itemCount: _items.length,
        itemBuilder: (context, index) {
          final (id, label, icon) = _items[index];
          return Tooltip(
            message: label.replaceAll('\n', ' '),
            excludeFromSemantics: true,
            child: GlassSurface(
              radius: 13,
              tone: colors.primaryContainer,
              onTap: () => onOpen(id),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 24, color: colors.primary),
                  const SizedBox(height: 3),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      semanticsLabel: label.replaceAll('\n', ' '),
                      style: TextStyle(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w800,
                        fontSize: 11,
                        height: 1.04,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

class _AcademicCard extends StatelessWidget {
  const _AcademicCard({
    required this.semester,
    required this.phase,
    required this.courseCount,
    required this.next,
    required this.now,
    required this.waiting,
    required this.onTap,
  });
  final String semester, phase;
  final int courseCount;
  final TimetableEntry? next;
  final DateTime now;
  final bool waiting;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const mint = Color(0xffbbf5cf);
    final start = next?.examDateTime;
    final examDay = start?.toLocal();
    DateTime day(DateTime value) =>
        DateTime.utc(value.year, value.month, value.day);
    final days = examDay == null
        ? null
        : day(examDay).difference(day(now)).inDays;
    final time = days == null
        ? (waiting ? 'Checking…' : 'Not scheduled')
        : (days <= 0 ? 'Today' : '$days ${days == 1 ? 'day' : 'days'}');
    final sectionWidth = MediaQuery.sizeOf(context).width;
    return Material(
      color: const Color(0xff095b3f),
      borderRadius: BorderRadius.circular(17),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Stack(
          children: [
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xff087c51), Color(0xff003b29)],
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: FractionallySizedBox(
                  widthFactor: .48,
                  heightFactor: 1,
                  child: ShaderMask(
                    blendMode: BlendMode.dstIn,
                    shaderCallback: (bounds) => const LinearGradient(
                      colors: [Colors.transparent, Colors.white],
                      stops: [0, .60],
                    ).createShader(bounds),
                    child: Image.asset(
                      '${dashboardAssets}campus.webp',
                      excludeFromSemantics: true,
                      fit: BoxFit.cover,
                      alignment: Alignment.centerRight,
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(15, 10, 12, 9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'My Academic Overview',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    semester,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20.5,
                      fontWeight: FontWeight.w900,
                      height: 1.08,
                    ),
                  ),
                  const SizedBox(height: 6),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: mint,
                      borderRadius: BorderRadius.circular(30),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 3,
                      ),
                      child: Text(
                        'Academic Phase: $phase',
                        style: const TextStyle(
                          color: Color(0xff093823),
                          fontSize: 10.3,
                          fontWeight: FontWeight.w800,
                          height: 1.05,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  FractionallySizedBox(
                    widthFactor: sectionWidth < 335 ? .85 : .74,
                    alignment: AlignmentDirectional.centerStart,
                    child: IntrinsicHeight(
                      child: Row(
                        children: [
                          Expanded(
                            child: _HeroMetric(
                              icon: Icons.layers_outlined,
                              label: 'Registered\nCourses',
                              value: '$courseCount',
                              valueColor: Colors.white,
                            ),
                          ),
                          const VerticalDivider(
                            width: 15,
                            color: Color(0x66c6ffe0),
                          ),
                          Expanded(
                            flex: 2,
                            child: _HeroMetric(
                              icon: Icons.timer_outlined,
                              label: start == null
                                  ? 'Next Exam'
                                  : 'Next Exam in',
                              value: time,
                              valueColor: mint,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroMetric extends StatelessWidget {
  const _HeroMetric({
    required this.icon,
    required this.label,
    required this.value,
    required this.valueColor,
  });
  final IconData icon;
  final String label, value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 24, color: const Color(0xffbbf5cf)),
      const SizedBox(width: 6),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 9.7,
                height: 1.06,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 1),
            Text(
              value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: valueColor,
                fontSize: value.length > 11 ? 12 : 17.5,
                height: 1.08,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, required this.onTap});
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Semantics(
          header: true,
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              fontSize: 16.5,
              height: 1.12,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      ),
      TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          minimumSize: const Size(56, 30),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: const EdgeInsets.symmetric(horizontal: 5),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'View All',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
            ),
            SizedBox(width: 3),
            Icon(Icons.arrow_forward_rounded, size: 14),
          ],
        ),
      ),
    ],
  );
}

class _ExamCard extends StatelessWidget {
  const _ExamCard({required this.entry, required this.onTap});
  final TimetableEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final category = entry.category;
    final time = entry.time.trim();
    final date = entry.date.trim().isNotEmpty
        ? [
            entry.day,
            entry.date,
          ].where((value) => value.trim().isNotEmpty).join(', ')
        : MaterialLocalizations.of(context)
              .formatMediumDate(entry.examDateTime!.toLocal());
    final label = category == TimetableFormat.eExam
        ? 'E-Exam'
        : category == TimetableFormat.pop
        ? 'POP'
        : category == TimetableFormat.practical
        ? 'Practical'
        : entry.formatLabel;
    return GlassSurface(
      radius: 13,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      child: Row(
        children: [
          GlassLineIcon(
            category == TimetableFormat.pop
                ? Icons.calculate_outlined
                : category == TimetableFormat.practical
                ? Icons.science_outlined
                : Icons.assignment_outlined,
            size: 33,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [
                    entry.courseCode,
                    entry.courseTitle,
                  ].where((value) => value.isNotEmpty).join(' – '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.7,
                    fontWeight: FontWeight.w800,
                    height: 1.12,
                  ),
                ),
                const SizedBox(height: 3),
                Wrap(
                  spacing: 8,
                  runSpacing: 2,
                  children: [
                    _MetaIcon(Icons.calendar_today_outlined, date),
                    if (time.isNotEmpty) _MetaIcon(Icons.schedule, time),
                  ],
                ),
              ],
            ),
          ),
          if (entry.classificationStatus != 'conflict' && category != null) ...[
            const SizedBox(width: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: colors.primaryContainer,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Text(
                label,
                style: TextStyle(
                  color: colors.primary,
                  fontSize: 9.7,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MetaIcon extends StatelessWidget {
  const _MetaIcon(this.icon, this.label);
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(
        icon,
        size: 11,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      const SizedBox(width: 3),
      Flexible(
        child: Text(label, style: const TextStyle(fontSize: 9.6, height: 1.13)),
      ),
    ],
  );
}

class _LatestNews extends StatelessWidget {
  const _LatestNews({required this.updates, required this.onRead});
  final PublishedUpdates updates;
  final ValueChanged<PublishedPost> onRead;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: updates,
    builder: (context, _) {
      const sources = [PostSource.news];
      final posts = updates.feedPosts(PostSource.news).take(2).toList();
      if (posts.isEmpty) {
        if (updates.loading(sources))
          return const LinearProgressIndicator(minHeight: 2);
        if (updates.failed(sources)) {
          return GlassSurface(
            onTap: () => updates.refresh(sources),
            padding: const EdgeInsets.all(10),
            child: const Text('News could not load. Tap to retry.'),
          );
        }
        return const GlassSurface(
          padding: EdgeInsets.all(10),
          child: Text('No published news yet.'),
        );
      }
      return LayoutBuilder(
        builder: (context, size) {
          final twoAcross =
              size.maxWidth > 320 &&
              MediaQuery.textScalerOf(context).scale(11) < 15;
          final width = twoAcross ? (size.maxWidth - 7) / 2 : size.maxWidth;
          return Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final post in posts)
                SizedBox(
                  width: width,
                  child: _NewsCard(post: post, onTap: () => onRead(post)),
                ),
            ],
          );
        },
      );
    },
  );
}

class _NewsCard extends StatelessWidget {
  const _NewsCard({required this.post, required this.onTap});
  final PublishedPost post;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final url = publishedImageUrl(post.data['image_url']);
    final image = post.notificationCategory == 'TMAs'
        ? 'assignment.webp'
        : 'campus.webp';
    final date = publishedDate(context, post.publishedAt);
    return GlassSurface(
      radius: 13,
      padding: const EdgeInsets.all(5),
      onTap: onTap,
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: SizedBox(
              width: 51,
              height: 52,
              child: url == null
                  ? Image.asset(
                      '$dashboardAssets$image',
                      fit: BoxFit.cover,
                      excludeFromSemantics: true,
                    )
                  : StoryArtwork(url: url, cacheWidth: 184),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  post.title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10.7,
                    fontWeight: FontWeight.w800,
                    height: 1.12,
                  ),
                ),
                if (date.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  _MetaIcon(Icons.calendar_today_outlined, date),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
