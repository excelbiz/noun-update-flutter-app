import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/study_coach_store.dart';
import '../widgets/glass_components.dart';
import '../widgets/native_ui.dart';
import '../widgets/study_sprint_ui.dart';
import 'native_timetable.dart';
import 'native_tools.dart';
import 'study_flashcards.dart';
import 'study_review.dart';

class DailyRevisionPlan extends StatefulWidget {
  const DailyRevisionPlan({super.key, required this.api, required this.onCourse,
    this.nextExam, this.nextActivity, this.onExamPractice});

  final ApiClient api;
  final TimetableEntry? nextExam;
  final Map? nextActivity;
  final Future<void> Function(String) onCourse;
  final VoidCallback? onExamPractice;

  @override
  State<DailyRevisionPlan> createState() => _DailyRevisionPlanState();
}

class _DailyRevisionPlanState extends State<DailyRevisionPlan> {
  int minutes=15;
  late Future<Map<String, dynamic>> _plan = _load();

  Future<Map<String, dynamic>> _load() => StudyCoachStore.of(widget.api)
    .readPractice('/study-hub/revision-plan','revision_plan');

  Future<void> _refresh() async {
    if (!mounted) return;
    final next = _load();
    setState(() => _plan = next);
    try { await next; } catch (_) { /* A retry appears in the plan. */ }
  }

  Future<void> _review(String code, bool flashcards) async {
    await pushNu(context, flashcards
      ? WebsiteFlashcards(api: widget.api, course: code, review: FlashcardReview.due)
      : WebsiteMistakeNotebook(api: widget.api, course: code, dueOnly: true));
    await _refresh();
  }

  @override
  Widget build(BuildContext context) => NuPage(title: 'Daily revision plan',
    child: RefreshIndicator(onRefresh: _refresh, child: FutureBuilder<Map<String, dynamic>>(
      future: _plan, builder: (context, snapshot) {
        final plan = snapshot.data;
        final course = widget.nextExam?.registeredCourseCode ?? widget.nextExam?.courseCode;
        final date = widget.nextExam?.examDateTime;
        final exam = course != null && date != null && date.isAfter(DateTime.now());
        final items = records(plan?['items']);
        if (exam) items.sort((a, b) => (b['course'] == course ? 1 : 0).compareTo(a['course'] == course ? 1 : 0));
        final next = widget.nextActivity;
        return ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.all(16), children: [
          if (plan?['offline'] == true) const Text('Saved plan · reconnect to update what is due.'),
          if (exam) ...[
            GlassRow(icon: Icons.event_outlined,title:'Next exam · $course',
              subtitle:MaterialLocalizations.of(context).formatFullDate(date.toLocal()),onTap:()=>widget.onCourse(course)),
            if (widget.onExamPractice != null) OutlinedButton.icon(onPressed: widget.onExamPractice,
              icon: const Icon(Icons.timer_outlined),label: const Text('Practise for this exam')),
          ],
          const NuTitle('Time available'),
          Wrap(spacing:8,children:[for(final m in [5,15,25,45])ChoiceChip(label:Text('$m min'),selected:minutes==m,onSelected:(_)=>setState(()=>minutes=m))]),
          OutlinedButton.icon(onPressed:()=>pushNu(context,FocusTimer(minutes:minutes)),icon:const Icon(Icons.timer_outlined),label:const Text('Start focus timer')),
          if(items.isNotEmpty)...[
            Text('Start with ${items.first['course']} · ${minutes<15?'one quick review':'review mistakes, then recall without notes'}'),
            ExpansionTile(title:const Text('Suggested next 7 days'),subtitle:const Text('Based on the current review queue. These are personal targets.'),
              children:[for(var i=0;i<7;i++)ListTile(
                title:Text('${items[i%items.length]['course']} · $minutes min'),
                subtitle:Text(MaterialLocalizations.of(context).formatFullDate(DateTime.now().add(Duration(days:i)))),
                onTap:()=>widget.onCourse('${items[i%items.length]['course']}'))]),
          ],
          const NuTitle('Due for review'),
          if (snapshot.hasError) AsyncError(snapshot.error!,_refresh)
          else if (plan == null) const LinearProgressIndicator(semanticsLabel: 'Loading your review plan')
          else if (items.isEmpty) SprintPanel(child: Text(plan['counts_ready'] == true
            ? 'You’re caught up with the cards and mistakes due now.' : 'Your review counts are temporarily unavailable.')),
          for (final item in items) ...[
            if ((item['cards'] as int? ?? 0) > 0) GlassRow(icon: Icons.style_outlined,
              title: '${item['course']} · ${item['cards']} due flashcards',onTap:()=>_review('${item['course']}',true)),
            if ((item['mistakes'] as int? ?? 0) > 0) GlassRow(icon: Icons.replay_rounded,
              title: '${item['course']} · ${item['mistakes']} mistakes to retry',onTap:()=>_review('${item['course']}',false)),
          ],
          if (next?['course'] case final String code) ...[
            const NuTitle('Continue learning'),
            GlassRow(icon: Icons.menu_book_outlined,title:'${next?['title'] ?? 'Next study activity'}',
              subtitle:code,onTap:()=>widget.onCourse(code)),
          ],
        ]);
      },
    )));
}
