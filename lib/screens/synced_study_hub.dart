import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/app_config.dart';
import '../core/study_coach_store.dart';
import '../widgets/glass_components.dart';
import '../widgets/native_ui.dart';
import '../widgets/study_ui.dart';
import '../widgets/study_sprint_ui.dart';
import 'study_review.dart';
import 'study_coach_lesson.dart';
import 'study_flashcards.dart';
import 'study_progress.dart';
import 'study_sprint.dart';
import 'native_timetable.dart';
import 'study_daily_revision.dart';
import 'study_course_drill.dart';

Map<String, dynamic> _payload(Map<String, dynamic> response) =>
    response['data'] is Map ? unpack(response) : response;

String _courseQuery(String code) => Uri(queryParameters: {'code': code}).query;

class SyncedStudyHub extends StatefulWidget {
  const SyncedStudyHub({
    super.key, required this.api, required this.onSignIn, required this.signedIn,
    required this.courses, required this.onFreeTools, required this.onCourses,
    this.nextExam, this.onExamPractice,
  });
  final ApiClient api;
  final Future<bool> Function() onSignIn;
  final bool signedIn;
  final List<String> courses;
  final VoidCallback onFreeTools, onCourses;
  final TimetableEntry? nextExam;
  final VoidCallback? onExamPractice;

  @override
  State<SyncedStudyHub> createState() => _SyncedStudyHubState();
}

class _SyncedStudyHubState extends State<SyncedStudyHub> {
  late bool _signedIn = widget.signedIn;
  late final _coach = StudyCoachStore.of(widget.api);
  late Future<Map<String, dynamic>> _account = _fetch();
  bool _busy = false;
  String? _purchaseKey;

  Future<Map<String, dynamic>> _fetch() async {
    if (!_signedIn) return {};
    final generation = widget.api.sessionGeneration;
    try {
      final account = _payload(await widget.api.getJson('/study-hub/status'));
      if (generation != widget.api.sessionGeneration) return {};
      if (account['active'] == true) {
        try {
          final data = _payload(await widget.api.getJson('/study-hub/courses'));
          if (generation != widget.api.sessionGeneration) return {};
          account['courses'] = data['items'];
          account['next'] = data['next'];
        } catch (_) {
          if (generation != widget.api.sessionGeneration) return {};
          final saved = await _coach.offlineHome();
          if (saved != null && generation == widget.api.sessionGeneration) return saved;
          account['course_sync_failed'] = true;
        }
      }
      await _coach.rememberHome(account);
      return generation == widget.api.sessionGeneration ? account : {};
    } catch (error) {
      if (generation == widget.api.sessionGeneration && StudyCoachStore.temporary(error)) {
        final saved = await _coach.offlineHome();
        if (saved != null && generation == widget.api.sessionGeneration) return saved;
      }
      rethrow;
    }
  }

  Future<void> _openActivity(Map row, {bool sample = false, bool coached = false}) async {
    while (mounted) {
      final module = int.tryParse('${row['module']}');
      if (module == null || module < 1) return;
      final advance = await pushNu<bool>(context, coached || row['coach_revision'] != null || sample
        ? StudyCoachLessonScreen(store: _coach, target: CoachTarget(module, sample: sample))
        : StudySprintScreen(api: widget.api, module: module, courseHint: '${row['course']??''}'));
      if (!mounted) return;
      await _refresh();
      if (advance != true || sample || !mounted) return;
      try {
        final current=await _account;
        final next=current['next'];
        if(current['offline']==true)return;
        if(!mounted || next is! Map || int.tryParse('${next['module']}')==module)return;
        row=next;
        coached=false;
      } catch (_) { return; }
    }
  }

  Future<void> _openCourse(String course) async {
    await pushNu(context, _StudyCoursePath(api:widget.api,course:course));
    if(mounted)await _refresh();
  }

  Future<void> _dailyPlan(Map? next) async {
    await pushNu(context, DailyRevisionPlan(api:widget.api,nextExam:widget.nextExam,
      nextActivity:next,onCourse:_openCourse,onExamPractice:widget.onExamPractice));
  }

  void _warmUp()=>pushNu(context,const StudySprintScreen.warmUp());

  void _askTimi()=>showModalBottomSheet<void>(context:context,useSafeArea:true,isScrollControlled:true,builder:(_)=>
    const SprintAdvice(replies:{
      'I only have a few minutes':'Start with one paragraph. Look away and explain one idea from it before checking your notes.',
      'I feel too tired to study':'Try one warm-up question. When you have an answer, you can decide whether to rest or learn another idea.',
      'What should I revise?':'Open Study progress to see recent activity and courses with questions worth revisiting.',
    }));

  Future<void> _refresh() async {
    final next = _fetch();
    setState(() => _account = next);
    try { await next; } catch (_) {}
  }

  Future<void> _signIn() async {
    if (await widget.onSignIn() && mounted) {
      _signedIn = true;
      await _refresh();
    }
  }

  Future<void> _connect({bool create = false}) async {
    String? password;
    if (!create) {
      password = await showDialog<String>(
        context: context, builder: (_) => const _StudyHubPassword(),
      );
      if (password == null || !mounted) return;
    }
    await _send('/study-hub/connect', {
      if (create) 'create': true else 'password': password,
    });
  }

  Future<void> _subscribe(int amount) async {
    if (AppConfig.playStoreEdition || _busy) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Activate Study Hub'),
        content: Text('Use ${naira(amount)} from your Central Wallet for 30 days of access. Renewal is manual.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: Text('Confirm ${naira(amount)}')),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    _purchaseKey ??= coachRequestId();
    await _send('/study-hub/subscribe', {'expected_price_kobo': amount}, key: _purchaseKey);
  }

  Future<void> _send(String path, Map<String, dynamic> data, {String? key}) async {
    if (_busy || !mounted) return;
    setState(() => _busy = true);
    final session = widget.api.sessionGeneration;
    try {
      await widget.api.postJson(path, data, idempotencyKey: key);
      if (!mounted || session != widget.api.sessionGeneration) return;
      if (key != null) _purchaseKey = null;
      await _refresh();
    } catch (error) {
      if (mounted) nuMessage(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => NuPage(
    title: 'Study Hub',
    actions: [IconButton(
      tooltip: 'Refresh Study Hub', onPressed: _busy ? null : _refresh,
      icon: const Icon(Icons.sync_rounded),
    )],
    child: FutureBuilder<Map<String, dynamic>>(
      future: _account,
      builder: (context, snapshot) {
        final ready = snapshot.connectionState == ConnectionState.done;
        final status = snapshot.data ?? {};
        final active = status['active'] == true;
        final linked = status['linked'] == true;
        final offline = status['offline'] == true;
        final sample = status['coach_sample'];
        final next = status['next'];
        final expires = DateTime.tryParse('${status['expires_at'] ?? ''}');
        final courses = <String, Map<String, dynamic>>{
          for (final code in widget.courses.where((code) => RegExp(r'^[A-Z]{2,8}[0-9]{3,4}$').hasMatch(code)))
            code: {'course_code':code},
          for (final row in records(status['courses'])) if (row['course_code'] is String)
            row['course_code'] as String: row,
        };
        final amount = status['amount_kobo'];
        final canContinue=ready&&active&&!offline&&next is Map;
        final tinted=FilledButton.styleFrom(backgroundColor:sprintGold,foregroundColor:sprintGreen,
          minimumSize:const Size(0,49),textStyle:const TextStyle(fontWeight:FontWeight.w800));
        return RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 26),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              SprintHero(
                title:'Study with Timi',
                kicker:canContinue?'${next['course']} · NEXT UP':null,
                message:canContinue?'${next['title']}':'Start with one idea. Read, practise, and build on what you remember.',
                onCoachTap:_askTimi,
                action:FilledButton.icon(
                  style:tinted,
                  onPressed:canContinue?()=>_openActivity(next):_warmUp,
                  icon:const Icon(Icons.play_arrow_rounded),
                  label:Text(canContinue?'Continue studying':'Try a quick warm-up'),
                ),
              ),
              const SizedBox(height:11),
              if (!ready || _busy) const LinearProgressIndicator(minHeight: 3),
              if (ready && !offline && !active && sample is Map)
                GlassRow(icon: Icons.record_voice_over_outlined, title: 'Try the free Study Coach lesson',
                  subtitle: '${sample['course']} · ${sample['title']}', highlight: true,
                  onTap: () => _openActivity(sample, sample: true)),
              if (offline) ...[
                if (active) GlassRow(icon:Icons.checklist_rounded,title:'Daily revision plan',onTap:()=>_dailyPlan(next is Map?next:null)),
                const NuTitle('Downloaded activities', subtitle: 'Available until your offline access expires.'),
                for (final lesson in records(status['offline_lessons']))
                  GlassRow(icon: Icons.offline_pin_outlined, title: '${lesson['title']}', subtitle: '${lesson['course']}',
                    onTap: () => _openActivity(lesson, coached: true, sample: lesson['sample'] == true)),
                for (final lesson in records(status['offline_sprints']))
                  GlassRow(icon:Icons.offline_pin_outlined,title:'${lesson['title']}',subtitle:'${lesson['course']}',
                    onTap:()=>_openActivity({...lesson,'module':lesson['id']})),
                if (records(status['offline_lessons']).isEmpty && records(status['offline_sprints']).isEmpty)
                  const NuPanel(child: Text('Open a study activity or save a course pack while connected.')),
                if (active) ...[
                  GlassRow(icon:Icons.style_outlined,title:'Study Flashcards',subtitle:'Open an already saved review',
                    onTap:()=>pushNu(context,WebsiteFlashcards(api:widget.api,courses:{
                      for (final row in courses.entries) row.key:studyCourseTitle(row.value),
                    }))),
                  GlassRow(icon:Icons.replay_rounded,title:'Mistake Notebook',subtitle:'Revisit questions saved on this device',
                    onTap:()=>pushNu(context,WebsiteMistakeNotebook(api:widget.api))),
                ],
              ],
              if (snapshot.hasError) AsyncError(snapshot.error!, _refresh)
              else if (offline) const SizedBox.shrink()
              else if (ready && !_signedIn)
                StudyNotice(title: 'Sign in to Study Hub', message: 'Use your NOUN Update account to continue your website lessons and progress.',
                  action: 'Sign in', onTap: _signIn)
              else if (ready && !linked && status['can_connect'] == false)
                StudyNotice(title: 'Add an account email', message: 'Your NOUN Update account needs an email address to connect a Study Hub profile.',
                  action: 'Refresh access', onTap: _refresh)
              else if (ready && !linked)
                SprintPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Text('You’re signed in to NOUN Update. Connect your existing Study Hub profile once to bring over your membership and progress.'),
                  const SizedBox(height:8),
                  FilledButton(onPressed: _busy ? null : _connect, child: const Text('Connect existing profile')),
                  TextButton(onPressed: _busy ? null : () => _connect(create: true), child: const Text('Create Study Hub profile')),
                ]))
              else if (ready && !active)
                SprintPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Text('Study your courses, practise knowledge checks, and track progress with your Study Hub membership.'),
                  const SizedBox(height:8),
                  if (!AppConfig.playStoreEdition && status['wallet_ready'] == true && amount is int)
                    FilledButton.icon(onPressed: _busy ? null : () => _subscribe(amount),
                      icon: const Icon(Icons.account_balance_wallet_outlined), label: Text('${naira(amount)} for 30 days')),
                  TextButton(onPressed: _busy ? null : _refresh, child: const Text('Check my membership')),
                ]))
              else if (ready && active) ...[
                if (expires != null)
                  GlassRow(icon: Icons.verified_outlined, title: 'Study Hub membership active',
                    subtitle: 'Access until ${MaterialLocalizations.of(context).formatMediumDate(expires.toLocal())}'),
                if (status['course_sync_failed']==true)
                  StudyNotice(title:'Learning paths could not sync',message:'Your membership is active. Refresh to reload your courses.',
                    action:'Refresh',onTap:_refresh),
                const NuTitle('Revise'),
                GlassRow(icon:Icons.checklist_rounded,title:'Daily revision plan',
                  subtitle:'Due flashcards, missed questions and your next exam',onTap:()=>_dailyPlan(next is Map?next:null)),
                GlassRow(icon: Icons.style_outlined, title: 'Study Flashcards',
                  subtitle: 'Flip a course card, review due topics, or make your own',
                  onTap: () => pushNu(context, WebsiteFlashcards(api: widget.api, courses: {
                    for (final row in courses.entries) row.key: studyCourseTitle(row.value),
                  }))),
                GlassRow(icon: Icons.replay_rounded, title: 'Mistake Notebook',
                  subtitle: 'Practise missed questions with Dara',
                  onTap: () => pushNu(context, WebsiteMistakeNotebook(api: widget.api))),
                Wrap(spacing:8,runSpacing:4,children:[
                  FilledButton.tonalIcon(icon:const Icon(Icons.bar_chart_rounded),label:const Text('Study progress'),onPressed:()=>
                    pushNu(context,StudyProgressScreen(api:widget.api,courses:courses.values.toList(),onCourse:_openCourse,
                      onReview:()=>pushNu(context,WebsiteMistakeNotebook(api:widget.api))))),
                  if (canContinue) FilledButton.tonalIcon(onPressed:_warmUp,icon:const Icon(Icons.bolt_rounded),
                    label:const Text('Quick warm-up')),
                ]),
                NuTitle('Your course journeys',trailing:TextButton(onPressed:widget.onCourses,child:const Text('My Courses'))),
                if(courses.isEmpty)const SprintPanel(child:Text('Add a registered course to find your learning path.')),
                for(final course in courses.entries) _CourseJourneyCard(
                  code:course.key,data:course.value,onOpen:()=>_openCourse(course.key)),
              ],
              const SizedBox(height: 10),
              if (sample is Map)
                TextButton.icon(onPressed: () async {
                  try {
                    await _coach.clearAudio();
                    if (context.mounted) nuMessage(context, 'Downloaded coach audio cleared.');
                  } catch (error) {
                    if (context.mounted) nuMessage(context, error);
                  }
                }, icon: const Icon(Icons.delete_outline), label: const Text('Clear downloaded coach audio')),
              GlassRow(icon: Icons.checklist_rounded, title: 'Daily Study Tools',
                subtitle: 'Use your daily study plan, recall notes, and revision shortcuts', onTap: widget.onFreeTools),
            ],
          ),
        );
      },
    ),
  );
}

class _CourseJourneyCard extends StatelessWidget {
  const _CourseJourneyCard({required this.code,required this.data,required this.onOpen});
  final String code;
  final Map<String,dynamic> data;
  final VoidCallback onOpen;
  @override
  Widget build(BuildContext context){
    final theme=Theme.of(context);
    final done=studyCount(data['completed']);
    final total=studyCount(data['total']);
    final title=studyCourseTitle(data);
    return Padding(padding:const EdgeInsets.only(bottom:8),child:SprintPanel(
      padding:const EdgeInsets.symmetric(horizontal:14,vertical:5),child:Column(children:[
        ListTile(contentPadding:EdgeInsets.zero,onTap:onOpen,
          leading:CircleAvatar(backgroundColor:theme.colorScheme.primaryContainer,
            foregroundColor:theme.colorScheme.onPrimaryContainer,child:const Icon(Icons.school_outlined)),
          title:Text(title,style:theme.textTheme.titleMedium?.copyWith(fontWeight:FontWeight.w800)),
          subtitle:Text(done!=null&&total!=null?
            '${title!=code?'$code · ':''}$done of $total activities finished':'Open learning path'),
          trailing:const Icon(Icons.chevron_right_rounded)),
        if(done!=null&&total!=null&&total>0)Padding(padding:const EdgeInsets.only(bottom:9),
          child:LinearProgressIndicator(value:(done/total).clamp(0.0,1.0).toDouble(),
            borderRadius:BorderRadius.circular(7),semanticsLabel:'$done of $total activities completed')),
      ]),
    ));
  }
}

class _StudyHubPassword extends StatefulWidget {
  const _StudyHubPassword();
  @override
  State<_StudyHubPassword> createState() => _StudyHubPasswordState();
}

class _StudyHubPasswordState extends State<_StudyHubPassword> {
  final _password = TextEditingController();
  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Connect Study Hub'),
    content: TextField(controller: _password, autofocus: true, obscureText: true,
      decoration: const InputDecoration(labelText: 'Website Study Hub password'),
      onSubmitted: (value) { if (value.isNotEmpty) Navigator.pop(context, value); }),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: () {
        if (_password.text.isNotEmpty) Navigator.pop(context, _password.text);
      }, child: const Text('Connect')),
    ],
  );
}

class _StudyCoursePath extends StatefulWidget {
  const _StudyCoursePath({required this.api, required this.course});
  final ApiClient api;
  final String course;

  @override
  State<_StudyCoursePath> createState() => _StudyCoursePathState();
}

class _StudyCoursePathState extends State<_StudyCoursePath> {
  late Future<Map<String, dynamic>> _path = _load();
  bool _generating = false;
  bool _downloading = false;
  String get _query => _courseQuery(widget.course);

  Future<Map<String, dynamic>> _load() async => _payload(await widget.api.getJson('/study-hub/path?$_query'));

  List<Map<String,dynamic>> _items(Map data)=>records(data['modules'])
    .where((activity)=>activity['type']=='lesson'||activity['type']=='quiz').toList();

  Map<String,dynamic>? _next(List<Map<String,dynamic>> items){
    for(final activity in items){
      if(!studyFlag(activity['complete'])&&!studyFlag(activity['needs_review']))return activity;
    }
    return null;
  }

  Future<void> _start(Map<String,dynamic> activity) async {
    while(mounted){
      final id=int.tryParse('${activity['id']}');
      if(id==null)return;
      final advance=await pushNu<bool>(context,activity['coach_revision']!=null
        ?StudyCoachLessonScreen(store:StudyCoachStore.of(widget.api),target:CoachTarget(id))
        :StudySprintScreen(api:widget.api,module:id,courseHint:widget.course));
      if(!mounted)return;
      final pending=_load();
      setState(()=>_path=pending);
      try{
        final data=await pending;
        if(!mounted||advance!=true)return;
        final next=_next(_items(data));
        if(next==null||int.tryParse('${next['id']}')==id)return;
        activity=next;
      }catch(_){return;}
    }
  }

  Future<void> _generate() async {
    if (_generating) return;
    setState(() => _generating = true);
    try {
      final response = await widget.api.postJson('/study-hub/generate?$_query', {});
      if (!mounted) return;
      if (response['generation_complete'] == true) nuMessage(context, 'You have reached the end of the available course path.');
      setState(() => _path = _load());
    } catch (error) {
      if (mounted) nuMessage(context, error);
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Future<void> _download(List<Map<String,dynamic>> activities, Map<String,dynamic>? next) async {
    if (_downloading) return;
    final store=StudyCoachStore.of(widget.api);
    final generation=widget.api.sessionGeneration;
    setState(()=>_downloading=true);
    var saved=0;
    try {
      final selected=[if(next!=null)next, ...activities.reversed.where((row)=>
        !identical(row,next)&&studyFlag(row['complete'])&&!studyFlag(row['needs_review'])).take(next==null?6:5)];
      for (final row in selected) {
        if (!mounted || generation!=widget.api.sessionGeneration) return;
        final id=studyCount(row['id']);
        if (id==null || id<1) continue;
        if (row['coach_revision']!=null) {
          final lesson=await store.lesson(CoachTarget(id));
          if (store.offlineAllowed(lesson)) saved++;
        } else {
          await store.readPractice('/study-hub/module?module=$id','sprint_$id');
          if (await store.offlinePractice('sprint_$id')!=null) saved++;
        }
      }
      if (mounted) nuMessage(context,saved>0?'$saved ${saved==1?'activity':'activities'} ready for offline study.':'Open Study Hub with active membership to download activities.');
    } catch (error) {
      if (mounted) nuMessage(context,saved>0?'$saved activities were saved before the connection stopped.':error);
    } finally {
      if (mounted) setState(()=>_downloading=false);
    }
  }

  @override
  Widget build(BuildContext context) => NuPage(
    title: '${widget.course} journey',
    child: FutureBuilder<Map<String, dynamic>>(
      future: _path,
      builder: (context, snapshot) {
        if (snapshot.hasError) return Center(child: AsyncError(snapshot.error!, () => setState(() => _path = _load())));
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        final data = snapshot.data!;
        final game = data['game'] as Map? ?? {};
        final activities = _items(data);
        final next = _next(activities);
        final playable=activities.where((activity)=>!studyFlag(activity['needs_review'])).toList();
        final done=playable.where((activity)=>studyFlag(activity['complete'])).length;
        final drill=playable.reversed.where((activity)=>activity['type']=='quiz'&&studyFlag(activity['complete']))
          .map((activity)=>studyCount(activity['id'])).whereType<int>().take(5).toList();
        final scheme=Theme.of(context).colorScheme;
        final award=studyCount(game['total_xp']);
        final streak=studyCount(data['streak']);
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 26),
          itemCount: activities.length + 2,
          itemBuilder: (context, index) {
            if(index==0)return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              SprintHero(title:next==null?(activities.isEmpty?'Your course journey':'Look how far you’ve come'):'One step at a time',
                kicker:widget.course,
                message:next==null?(activities.isEmpty?'Published lessons will appear here.':
                  '$done of ${playable.length} available activities finished.'):
                  'Next up · ${next['title']??'Study activity'}',
                action:next==null?null:FilledButton.icon(style:FilledButton.styleFrom(backgroundColor:sprintGold,foregroundColor:sprintGreen),
                  onPressed:()=>_start(next),icon:const Icon(Icons.play_arrow_rounded),label:const Text('Continue studying'))),
              if(award!=null||streak!=null)Padding(padding:const EdgeInsets.symmetric(vertical:10),child:Wrap(spacing:7,runSpacing:4,
                children:[
                  if(award!=null)Chip(avatar:const Icon(Icons.bolt_rounded,size:16),label:Text('$award XP')),
                  if(streak!=null)Chip(avatar:const Icon(Icons.local_fire_department_outlined,size:16),label:Text('$streak day streak')),
                ])),
              if(playable.isNotEmpty)...[
                LinearProgressIndicator(value:done/playable.length,borderRadius:BorderRadius.circular(7),
                  semanticsLabel:'$done of ${playable.length} activities completed'),
                const SizedBox(height:9),
                Text('$done of ${playable.length} activities completed'),
              ],
              const SizedBox(height:12),
              Wrap(spacing: 8, runSpacing: 4, children: [
                OutlinedButton.icon(icon: const Icon(Icons.style_outlined), label: const Text('Course flashcards'),
                  onPressed: () => pushNu(context, WebsiteFlashcards(api: widget.api, course: widget.course))),
                OutlinedButton.icon(icon: const Icon(Icons.replay_rounded), label: const Text('Course mistakes'),
                  onPressed: () => pushNu(context, WebsiteMistakeNotebook(api: widget.api, course: widget.course))),
                if(next!=null||done>0) OutlinedButton.icon(icon:const Icon(Icons.download_outlined),
                  label:Text(_downloading?'Saving activities…':'Save for offline study'),
                  onPressed:_downloading?null:()=>_download(activities,next)),
                if(drill.isNotEmpty) FilledButton.tonalIcon(icon:const Icon(Icons.timer_outlined),
                  label:const Text('Timed knowledge drill'),onPressed:()=>pushNu(context,
                    StudyCourseDrill(api:widget.api,course:widget.course,modules:drill))),
              ]),
              const SizedBox(height: 8),
            ]);
            if(index==activities.length+1)return Column(children:[
              if(activities.isEmpty)const SprintPanel(child:Text('There are no published learning activities for this course yet.')),
              if(next==null)OutlinedButton.icon(onPressed:_generating?null:_generate,icon:const Icon(Icons.auto_stories_outlined),
                label:Text(_generating?'Preparing lessons…':activities.isEmpty?'Prepare course lessons':'Prepare next lessons')),
            ]);
            final activity=activities[index-1];
            final finished=studyFlag(activity['complete']);
            final review=studyFlag(activity['needs_review']);
            final current=identical(activity,next);
            final quiz=activity['type']=='quiz';
            final available=(finished||current)&&!review;
            final role=review?'Needs question review':finished?'Finished · review again':current?
              (quiz?'Up next · Knowledge check':'Up next · Short lesson'):'Locked · finish the previous activity';
            return Padding(padding:const EdgeInsets.only(bottom:9),child:Row(children:[
              Container(width:46,height:46,decoration:BoxDecoration(shape:BoxShape.circle,
                color:current?sprintGold:finished?scheme.primaryContainer:scheme.surfaceContainerHighest),
                child:Icon(review?Icons.flag_outlined:finished?Icons.check_rounded:
                  current?(quiz?Icons.psychology_alt_outlined:Icons.play_arrow_rounded):Icons.lock_outline_rounded,
                  color:current?sprintGreen:scheme.onSurfaceVariant,size:21)),
              const SizedBox(width:10),
              Expanded(child:SprintPanel(padding:const EdgeInsets.symmetric(horizontal:12,vertical:3),child:
                ListTile(contentPadding:EdgeInsets.zero,onTap:available?()=>_start(activity):null,
                  title:Text('${activity['title']??(quiz?'Knowledge check':'Lesson')}',
                    style:Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight:FontWeight.w800)),
                  subtitle:Text(role),trailing:available?const Icon(Icons.chevron_right_rounded):null))),
            ]));
          },
        );
      },
    ),
  );
}
