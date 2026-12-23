import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/study_coach_store.dart';
import '../widgets/native_ui.dart';
import '../widgets/study_coach_avatar.dart';
import '../widgets/study_sprint_ui.dart';
import '../widgets/study_ui.dart';
import 'study_flashcards.dart';
import 'study_review.dart';

int? studyCount(Object? raw)=>int.tryParse('${raw??''}');
bool studyFlag(Object? raw)=>raw==true||raw==1||raw=='1';

String studyCourseTitle(Map data) {
  final title='${data['title']??''}'.trim();
  return title.isEmpty?'${data['course_code']??'Course'}':title;
}

class StudyProgressScreen extends StatefulWidget {
  const StudyProgressScreen({super.key,required this.api,required this.courses,required this.onCourse,
    required this.onReview});
  final ApiClient api;
  final List<Map<String,dynamic>> courses;
  final ValueChanged<String> onCourse;
  final VoidCallback onReview;

  @override
  State<StudyProgressScreen> createState()=>_StudyProgressScreenState();
}

class _StudyProgressScreenState extends State<StudyProgressScreen> {
  Map<String,dynamic>? _report;
  Object? _error;
  bool _loading=true;
  String? _expanded;
  final _courseAction=GlobalKey();
  int _selectedDay=6;

  @override
  void initState(){super.initState();unawaited(_load(first:true));}

  Future<void> _load({bool first=false}) async {
    if(!first){
      if(_loading)return;
      setState((){_loading=true;_error=null;});
    }
    try{
      final report=coachPayload(await widget.api.getJson('/study-hub/progress-report').timeout(const Duration(seconds:8)));
      if(report['courses'] is! List){
        throw const ApiException('The detailed progress report is unavailable.');
      }
      if(mounted)setState(()=>_report=report);
    }catch(error){
      if(mounted)setState(()=>_error=error);
    }finally{
      if(mounted)setState(()=>_loading=false);
    }
  }

  Widget _stats(List<Map<String,dynamic>> courses,Map<String,dynamic> report){
    final activities=courses.fold(0,(sum,row)=>sum+(studyCount(row['completed'])??0));
    final quizzes=courses.fold(0,(sum,row)=>sum+(studyCount(row['quizzes_completed'])??0));
    final attempts=courses.fold(0,(sum,row)=>sum+(studyCount(row['answered'])??0));
    final correct=courses.fold(0,(sum,row)=>sum+(studyCount(row['correct'])??0));
    final points=studyCount(report['total_xp']);
    final streak=studyCount(report['streak']);
    return Wrap(spacing:8,runSpacing:8,children:[
      if(courses.any((row)=>studyCount(row['completed'])!=null)) _Metric('$activities','Activities finished'),
      if(points!=null)_Metric('$points','Total XP'),
      if(streak!=null)_Metric('$streak','Day streak'),
      if(courses.any((row)=>studyCount(row['quizzes_completed'])!=null))_Metric('$quizzes','Checks passed'),
      if(attempts>0)_Metric('${(100*correct/attempts).round()}%','Recorded quiz accuracy'),
    ]);
  }

  Widget _week(Map<String,dynamic> report){
    final date=DateTime.tryParse('${report['today']??''}');
    final values=report['weekly_activity'];
    if(date==null||values is! Map)return const SizedBox.shrink();
    final today=DateTime.utc(date.year,date.month,date.day);
    final days=[for(var i=6;i>=0;i--)today.subtract(Duration(days:i))];
    final counts=[for(final day in days)studyCount(values[day.toIso8601String().substring(0,10)])??0];
    final max=counts.fold(1,(previous,count)=>count>previous?count:previous);
    final labels=MaterialLocalizations.of(context);
    final scheme=Theme.of(context).colorScheme;
    final selected=counts[_selectedDay];
    return SprintPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('This week',style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w800)),
      const SizedBox(height:8),
      Text('${labels.formatMediumDate(days[_selectedDay])} · $selected ${selected==1?'activity':'activities'}'),
      const SizedBox(height:12),
      Row(crossAxisAlignment:CrossAxisAlignment.end,children:[
        for(var i=0;i<days.length;i++) Expanded(child:Semantics(
          button:true,selected:i==_selectedDay,label:'${labels.formatMediumDate(days[i])}, ${counts[i]} activities',
          child:InkWell(borderRadius:BorderRadius.circular(8),onTap:()=>setState(()=>_selectedDay=i),
            child:Column(mainAxisSize:MainAxisSize.min,children:[
              Container(width:16,height:counts[i]==0?5:12+52*(counts[i]/max),decoration:BoxDecoration(
                color:i==_selectedDay?sprintGold:scheme.primary.withValues(alpha:counts[i]==0 ? .27 : .82),
                borderRadius:BorderRadius.circular(5))),
              const SizedBox(height:5),
              Text(labels.narrowWeekdays[days[i].weekday%7],style:Theme.of(context).textTheme.labelSmall),
            ]),
          ),
        )),
      ]),
      if(counts.every((count)=>count==0)) const Padding(padding:EdgeInsets.only(top:10),
        child:Text('Your completed activities will appear here.')),
    ]));
  }

  Widget _course(Map<String,dynamic> course){
    final code='${course['course_code']??''}';
    final done=studyCount(course['completed']);
    final total=studyCount(course['total']);
    final accuracyN=studyCount(course['answered']);
    final correct=studyCount(course['correct']);
    final quiz=studyCount(course['quizzes_completed']);
    final fraction=done!=null&&total!=null&&total>0?(done/total).clamp(0.0,1.0).toDouble():null;
    final picked=_expanded==code;
    final theme=Theme.of(context);
    return SprintPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      ListTile(contentPadding:EdgeInsets.zero,onTap:()=>_toggleCourse(code),
        leading:Icon(picked?Icons.auto_stories_rounded:Icons.school_outlined,color:theme.colorScheme.primary),
        title:Text(studyCourseTitle(course),style:theme.textTheme.titleMedium?.copyWith(fontWeight:FontWeight.w800)),
        subtitle:Text(done==null?code:'$code · $done${total!=null?' of $total':''} activities completed'),
        trailing:Icon(picked?Icons.expand_less:Icons.expand_more)),
      if(fraction!=null)LinearProgressIndicator(value:fraction,borderRadius:BorderRadius.circular(5),
        semanticsLabel:'$code progress ${(fraction*100).round()} percent'),
      if(picked)...[
        const SizedBox(height:10),
        if(quiz!=null)Text('$quiz knowledge ${quiz==1?'check':'checks'} passed'),
        if(accuracyN!=null && accuracyN>0 && correct!=null)Text('$correct of $accuracyN recorded answers correct'),
        if(accuracyN==0)const Text('Answer a practice question to see accuracy for this course.'),
        if(accuracyN==null && quiz==null) const Text('Open the learning path to review completed and upcoming activities.'),
        const SizedBox(height:6),
        OutlinedButton.icon(key:_courseAction,onPressed:code.isEmpty?null:()=>widget.onCourse(code),
          icon:const Icon(Icons.arrow_forward_rounded),label:const Text('Open learning path')),
        if (code.isNotEmpty) Wrap(spacing: 8, runSpacing: 4, children: [
          TextButton.icon(icon: const Icon(Icons.style_outlined), label: const Text('Review weak topics'),
            onPressed: () => pushNu(context, WebsiteFlashcards(api: widget.api, course: code, review: FlashcardReview.weak))),
          if (accuracyN != null && correct != null && accuracyN > correct)
            TextButton.icon(icon: const Icon(Icons.replay_rounded), label: const Text('Course mistakes'),
              onPressed: () => pushNu(context, WebsiteMistakeNotebook(api: widget.api, course: code))),
        ]),
      ],
    ]));
  }

  void _toggleCourse(String code){
    final open=_expanded!=code;
    setState(()=>_expanded=open?code:null);
    if(open)WidgetsBinding.instance.addPostFrameCallback((_){
      final action=_courseAction.currentContext;
      if(!mounted||action==null||_expanded!=code)return;
      unawaited(Scrollable.ensureVisible(action,alignmentPolicy:ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        duration:sprintReducedMotion(context)?Duration.zero:const Duration(milliseconds:190)));
    });
  }

  @override
  Widget build(BuildContext context){
    final report=_report??const <String,dynamic>{};
    final courses=_report==null?widget.courses:records(report['courses']);
    final recent=records(report['recent']);
    return NuPage(title:'Study progress',actions:[
      IconButton(tooltip:'Refresh study progress',onPressed:_loading?null:_load,icon:const Icon(Icons.refresh)),
    ],child:RefreshIndicator(onRefresh:_load,child:ListView(physics:const AlwaysScrollableScrollPhysics(),
      padding:const EdgeInsets.fromLTRB(16,10,16,26),children:[
        SprintHero(title:'See your progress',message:'Find recent wins and pick a course to revisit.',
          mood:CoachMood.encouraging),
        const SizedBox(height:12),
        if(_loading) const LinearProgressIndicator(minHeight:3,semanticsLabel:'Loading detailed study progress'),
        if(_error!=null)
          StudyNotice(title:courses.isEmpty?'Study progress couldn’t load':'Showing your course progress',
            message:_error is TimeoutException?'The detailed report took too long. Try refreshing when your connection is stronger.':
              'Detailed activity is unavailable right now. You can still open your learning paths.',
            action:'Retry report',onTap:_load),
        _stats(courses,report),
        const SizedBox(height:10),
        _week(report),
        const SizedBox(height:10),
        const NuTitle('Progress by course'),
        if(courses.isEmpty && !_loading) const SprintPanel(child:Text('Open a registered course and complete an activity to build your progress history.')),
        for(final course in courses) Padding(padding:const EdgeInsets.only(top:8),child:_course(course)),
        if(recent.isNotEmpty)...[
          const SizedBox(height:16),
          const NuTitle('Recent wins'),
          for(final item in recent)ListTile(
            leading:const Icon(Icons.check_circle_outline_rounded),
            title:Text('${item['title']??'Completed activity'}'),
            subtitle:Text('${item['course']??''}'),
            onTap:item['course'] is String?()=>widget.onCourse(item['course'] as String):null,
          ),
        ],
        if(courses.any((row)=>(studyCount(row['answered'])??0)>(studyCount(row['correct'])??0)))...[
          const SizedBox(height:8),
          OutlinedButton.icon(onPressed:widget.onReview,icon:const Icon(Icons.replay_rounded),
            label:const Text('Review missed questions')),
        ],
      ],
    )));
  }
}

class _Metric extends StatelessWidget{
  const _Metric(this.value,this.label);
  final String value,label;
  @override
  Widget build(BuildContext context){
    final theme=Theme.of(context);
    return SprintPanel(padding:const EdgeInsets.symmetric(horizontal:13,vertical:9),child:Column(
      crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
        Text(value,style:theme.textTheme.titleLarge?.copyWith(color:theme.colorScheme.primary,fontWeight:FontWeight.w900)),
        Text(label,style:theme.textTheme.bodySmall),
      ],
    ));
  }
}
