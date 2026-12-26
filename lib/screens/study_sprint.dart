import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:html/parser.dart' as html;

import '../core/api_client.dart';
import '../core/appearance.dart';
import '../core/study_coach_store.dart';
import '../widgets/native_ui.dart';
import '../widgets/study_answer_feedback.dart';
import '../widgets/study_coach_avatar.dart';
import '../widgets/study_sprint_reader.dart';
import '../widgets/study_sprint_ui.dart';
import '../widgets/study_ui.dart';

enum _SprintStep { read, recall, ask, feedback, finished }

class StudySprintScreen extends StatefulWidget {
  const StudySprintScreen({super.key,required ApiClient api,required int module,this.courseHint=''})
      :api=api,module=module;
  const StudySprintScreen.warmUp({super.key}):api=null,module=null,courseHint='';
  final ApiClient? api;
  final int? module;
  final String courseHint;
  bool get warmUp=>module==null;

  @override
  State<StudySprintScreen> createState()=>_StudySprintScreenState();
}

class _StudySprintScreenState extends State<StudySprintScreen> {
  final _scroll=ScrollController();
  late final _store=StudyCoachStore.of(widget.api!);
  String get _snapshot=>'sprint_${widget.module}';
  late Future<Map<String,dynamic>> _lesson=_load();
  _SprintStep? _step;
  int? _selected;
  bool _saving=false,_reading=false,_reveal=false;
  String? _receiptKey;
  Map<String,dynamic>? _result;
  Object? _submitError;

  static const _warmOptions=[
    'Read a short section, close it, then explain one idea.',
    'Reread the entire chapter until the words look familiar.',
    'Wait until there is enough time to study everything.',
  ];
  static const _warmFeedback=[
    'Yes. Explaining from memory reveals what you can recall. Then reopen the page and check what you missed.',
    'Recognising a sentence can feel like learning. Close the page and recall one idea to find out what actually stuck.',
    'A short recall attempt is a complete study action. Start with one idea now and you can build on it later.',
  ];
  static const _warmText='When your energy is low, choose one paragraph. Read it, close it, and explain the main idea from memory. Open it again to check what you remembered.';

  Future<Map<String,dynamic>> _load() async {
    if(widget.warmUp)return {
      'title':'Start with one idea',
      'type':'quiz',
      'question':'Which is the most useful first step when you have only a few minutes?',
      'options':_warmOptions,
    };
    return _store.readPractice('/study-hub/module?module=${widget.module}',_snapshot);
  }

  void _move(_SprintStep step){
    setState((){_step=step;_reading=false;_submitError=null;});
    if(_scroll.hasClients)_scroll.jumpTo(0);
  }

  Future<void> _submit({String? answer}) async {
    if(_saving)return;
    setState((){_saving=true;_submitError=null;_receiptKey??=coachRequestId();});
    try{
      final Map<String,dynamic> received;
      if(widget.warmUp){
        final chosen=_selected!;
        received={'correct':chosen==0,'completed':chosen==0,'points_awarded':0,'explanation':_warmFeedback[chosen]};
      }else{
        received=await _store.submitPractice('/study-hub/complete?module=${widget.module}',{
          'request_id':_receiptKey,if(answer!=null)'answer':answer,
        },_snapshot);
        if (received['pending']==true) {
          if (mounted) setState(()=>_result={...received,'answer':answer});
          return;
        }
        if(answer!=null ? received['correct'] is! bool : received['completed'] is! bool){
          throw const ApiException('The activity did not return a result. Try saving again.');
        }
      }
      if(!mounted)return;
      _result=received;
      _receiptKey=null;
      final passed=received['correct']!=false && received['completed']==true;
      _move(passed?_SprintStep.finished:_SprintStep.feedback);
      if(passed && Appearance.instance.hapticFeedback)unawaited(HapticFeedback.mediumImpact());
    }catch(error){
      if(mounted)setState(()=>_submitError=error);
    }finally{
      if(mounted)setState(()=>_saving=false);
    }
  }

  String _plain(dynamic value){
    if(value is! String)return '';
    final text=value.trim();
    if(!RegExp(r'</?[a-z][^>]*>',caseSensitive:false).hasMatch(text))return text;
    final body=html.parse(text).body;
    return body?.text.trim()??text;
  }

  Map<String,String> _notes(Map<dynamic,dynamic> lesson){
    final points=(lesson['key_points'] is List ? lesson['key_points'] as List : const [])
      .map(_plain).where((point)=>point.isNotEmpty).join('\n');
    final material=<String,String>{
      'Main idea':_plain(lesson['explanation']??lesson['summary']??lesson['text']),
      'Key points':points,
      'Why it matters':_plain(lesson['why_it_matters']),
      'Example':_plain(lesson['example']),
      'Exam focus':_plain(lesson['exam_tip']),
      'Remember this':_plain(lesson['takeaway']),
    };
    material.removeWhere((_,value)=>value.isEmpty);
    return material;
  }

  void _ask(Map<String,String> notes,bool quiz){
    final replies=<String,String>{
      if(!quiz && notes.isNotEmpty)'Where do I start?':
        'Start here. After reading, try saying the idea in your own words.\n\n${notes.values.first}',
      if(notes['Example'] case final String example)'Show me the course example':example,
      if(quiz)'How should I approach this question?':
        'Read the question once for the topic, then again for what it asks you to do. Make your own choice before checking the answer.',
      'I am running out of energy':
        'Pick one small action. Read a passage or answer this question, then take a short break if you need one.',
    };
    showModalBottomSheet<void>(context:context,useSafeArea:true,isScrollControlled:true,
      builder:(_)=>SprintAdvice(replies:replies,passage:quiz?'':notes.values.join('\n')));
  }

  List<Widget> _read(Map<String,String> notes,bool completed){
    if(notes.isEmpty)return [
      const StudyNotice(title:'This lesson needs material',message:'The course has not published readable notes for this activity.'),
      OutlinedButton(onPressed:()=>Navigator.pop(context),child:const Text('Back to learning path')),
    ];
    final first=notes.entries.first;
    return [
      SprintPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text(first.key,style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w800)),
        const SizedBox(height:8),
        SprintReader(text:first.value,onSpeaking:(value){if(mounted)setState(()=>_reading=value);}),
      ])),
      if(notes.length>1)
        ExpansionTile(title:const Text('Course examples and notes'),childrenPadding:const EdgeInsets.fromLTRB(10,0,10,10),
          children:[
            for(final entry in notes.entries.skip(1)) Padding(padding:const EdgeInsets.only(bottom:10),child:SprintPanel(
              child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                Text(entry.key,style:Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight:FontWeight.w800)),
                const SizedBox(height:5),
                SprintReader(text:entry.value,onSpeaking:(value){if(mounted)setState(()=>_reading=value);}),
              ]),
            )),
          ]),
      FilledButton.icon(onPressed:()=>_move(_SprintStep.recall),icon:const Icon(Icons.psychology_alt_outlined),
        label:const Text('Try recalling it')),
      if(completed)TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Back to learning path')),
    ];
  }

  List<Widget> _recall(Map lesson,Map<String,String> notes,bool completed)=>[
    SprintPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text(_plain(lesson['quick_recall']).isNotEmpty?_plain(lesson['quick_recall']):
        'Look away for a moment. Can you explain the main idea in one sentence?',style:Theme.of(context).textTheme.titleMedium),
      if(_reveal)...[
        const SizedBox(height:10),
        Text(notes['Remember this']??notes.values.first,style:Theme.of(context).textTheme.bodyLarge?.copyWith(height:1.45)),
      ],
    ])),
    if(!_reveal) OutlinedButton(onPressed:()=>setState(()=>_reveal=true),child:const Text('Reveal the lesson cue')),
    if(completed)
      FilledButton(onPressed:()=>Navigator.pop(context),child:const Text('Finish review'))
    else
      FilledButton(onPressed:_saving?null:_submit,child:Text(_saving?'Saving lesson…':'Complete lesson')),
    TextButton(onPressed:()=>_move(_SprintStep.read),child:const Text('Read the concept again')),
  ];

  List<Widget> _question(Map data,List<String> options){
    if(data['needs_review']==true||options.length<2||_plain(data['question']).isEmpty)return [
      const StudyNotice(title:'This question is being reviewed',message:'Its answer choices or marking key are incomplete. Open the learning path to see what you can study next.'),
      FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('See next activity')),
    ];
    return [
      if(widget.warmUp) SprintPanel(child:SprintReader(text:_warmText,
        onSpeaking:(value){if(mounted)setState(()=>_reading=value);})),
      if(!widget.warmUp && studyVoiceSupported) ExpansionTile(title:const Text('Read the question aloud'),
        childrenPadding:const EdgeInsets.all(10),children:[
          SprintReader(text:'${_plain(data['question'])}\n\n${options.map(_plain).join('\n\n')}',showPassage:false,
            onSpeaking:(value){if(mounted)setState(()=>_reading=value);}),
        ]),
      Text(_plain(data['question']),style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w800)),
      const SizedBox(height:4),
      for(final (i,option) in options.indexed) Semantics(selected:_selected==i,button:true,child:
        OutlinedButton.icon(onPressed:_saving?null:()=>setState((){
          if(_selected!=i)_receiptKey=null;
          _selected=i;_submitError=null;
        }),icon:Icon(_selected==i?Icons.radio_button_checked:Icons.radio_button_unchecked),
          style:_selected==i?OutlinedButton.styleFrom(
            backgroundColor:Theme.of(context).colorScheme.primaryContainer,
            foregroundColor:Theme.of(context).colorScheme.onPrimaryContainer,
          ):null,
          label:Align(alignment:AlignmentDirectional.centerStart,child:Text(_plain(option)))),
      ),
      FilledButton(onPressed:_selected==null||_saving?null:()=>_submit(answer:options[_selected!]),
        child:Text(_saving?'Checking answer…':'Check answer')),
    ];
  }

  @override
  void dispose(){_scroll.dispose();super.dispose();}

  @override
  Widget build(BuildContext context)=>NuPage(
    title:widget.warmUp?'Quick warm-up':'Study sprint',
    actions:const [StudySoundButton()],
    child:FutureBuilder<Map<String,dynamic>>(future:_lesson,builder:(context,snapshot){
      if(snapshot.hasError)return Center(child:AsyncError(snapshot.error!,()=>setState((){_lesson=_load();})));
      if(!snapshot.hasData)return const Center(child:CircularProgressIndicator());
      final data=snapshot.data!;
      final queued = data['queued_answer'];
      if (_result?['pending']==true || (_result==null && queued is Map)) {
        return ListView(padding:const EdgeInsets.all(16),children:[
          const NuTitle('Saved on this device',subtitle:'Your progress and feedback update when the answer reaches Study Hub.'),
          if (_submitError!=null) Text(studentMessage(_submitError)),
          FilledButton(onPressed:_saving?null:(){
            if (queued is Map) _receiptKey ??= queued['request_id'] as String?;
            _submit(answer:(_result?['answer'] ?? (queued is Map ? queued['answer'] : null)) as String?);
          },child:Text(_saving?'Syncing…':'Sync activity')),
          TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Back to Study Hub')),
        ]);
      }
      final lesson=data['lesson'] as Map? ?? const {};
      final notes=_notes(lesson);
      final quiz=data['type']=='quiz';
      final options=(data['options'] as List? ?? const []).whereType<String>().toList();
      final step=_step??(quiz?_SprintStep.ask:_SprintStep.read);
      final finish=step==_SprintStep.finished;
      final feedback=step==_SprintStep.feedback;
      final selectedFeedback=_plain(_result?['explanation']);
      final correctAnswer=_plain(_result?['correct_answer']);
      final course=data['course']?.toString()??widget.courseHint;
      final title=_plain(data['title']);
      final held=data['completed']==true;
      final xp=int.tryParse('${_result?['points_awarded']}')??0;
      final mood=_reading?CoachMood.speaking:_saving?CoachMood.thinking:CoachMood.idle;
      return ListView(controller:_scroll,padding:const EdgeInsets.fromLTRB(16,10,16,28),children:[
        if (data['offline']==true) const Padding(padding:EdgeInsets.only(bottom:8),child:Text('Downloaded study activity')),
        if(finish)...[
          StudyAnswerFeedback(correct:true,includeDara:!quiz,title:widget.warmUp?'You started. That counts.':quiz?'Knowledge check complete':'Lesson complete',
            message:selectedFeedback.isNotEmpty?selectedFeedback:widget.warmUp?'Take that one-idea approach into your next study session.':
              'Your learning path is up to date.',xp:xp),
        ]else if(!feedback)...[
          SprintHero(title:title.isEmpty?(quiz?'Knowledge check':'Course lesson'):title,
            kicker:widget.warmUp?'Study with Timi':(course.isEmpty?'Study with Timi':course),
            message:switch(step){
              _SprintStep.read=>'Read or listen to one passage, then try to recall it.',
              _SprintStep.recall=>'Give your memory a moment to work.',
              _=>'Take a moment to choose an answer.',
            },mood:mood,onCoachTap:()=>_ask(notes,quiz)),
          const SizedBox(height:14),
          SprintSteps(count:3,active:step==_SprintStep.recall?1:0,
            label:quiz?'Choose an answer':step==_SprintStep.recall?'Recall the idea':'Learn the idea'),
        ],
        const SizedBox(height:12),
        ...switch(step){
          _SprintStep.read=>_read(notes,held),
          _SprintStep.recall=>_recall(lesson,notes,held),
          _SprintStep.ask=>_question(data,options),
          _SprintStep.feedback=>[
            StudyAnswerFeedback(correct:false,title:'Have another go',
              message:'That was a tricky one. Take a breath and try it again.',
              explanation:selectedFeedback,courseAnswer:correctAnswer),
            FilledButton(onPressed:(){
              _selected=null;_result=null;_move(_SprintStep.ask);
            },child:const Text('Try again')),
          ],
          _SprintStep.finished=>[
            FilledButton.icon(onPressed:()=>Navigator.pop(context,!widget.warmUp),
              icon:const Icon(Icons.arrow_forward_rounded),label:Text(widget.warmUp?'Back to Study Hub':'Next activity')),
            if(!widget.warmUp)TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Take a break')),
          ],
        },
        if(_submitError!=null) Padding(padding:const EdgeInsets.only(top:8),child:StudyNotice(
          title:'Your answer could not be saved',message:studentMessage(_submitError),
        )),
      ]);
    }),
  );
}

class SprintAdvice extends StatefulWidget {
  const SprintAdvice({super.key,required this.replies,this.passage=''});
  final String passage;
  final Map<String,String> replies;

  @override
  State<SprintAdvice> createState()=>_SprintAdviceState();
}

List<String> lessonMatches(String passage,String query){
  Set<String> words(String input)=>RegExp(r'[a-z0-9]+').allMatches(input.toLowerCase())
    .map((m)=>m.group(0)!).where((w)=>w.length>=3&&!const {'the','and','explain','what','how','why','this','are','for','does','from','that','can','you'}.contains(w)).toSet();
  final terms=words(query);
  if(terms.isEmpty)return [];
  final hits=<(int,int,String)>[];
  for(final line in passage.split(RegExp(r'(?<=[.!?])\s+|[\r\n]+')).toSet()){
    final count=words(line).intersection(terms).length;
    if(count>0)hits.add((count,hits.length,line.trim()));
  }
  hits.sort((a,b)=>a.$1==b.$1?a.$2.compareTo(b.$2):b.$1.compareTo(a.$1));
  return hits.take(3).map((hit)=>hit.$3).toList();
}

class _SprintAdviceState extends State<SprintAdvice> {
  String _query='';
  String? _choice;
  bool _speaking=false;

  @override
  Widget build(BuildContext context){
    final content=widget.replies[_choice];
    return ConstrainedBox(constraints:BoxConstraints(maxHeight:MediaQuery.sizeOf(context).height*.78),
      child:ListView(shrinkWrap:true,padding:EdgeInsets.fromLTRB(16,16,16,16+MediaQuery.viewInsetsOf(context).bottom),children:[
        SprintHero(title:'Timi, your study coach',message:'Choose a prompt and we’ll take one small step.',mood:_speaking?CoachMood.speaking:CoachMood.encouraging),
        const SizedBox(height:12),
        if(widget.passage.isNotEmpty)...[
          TextField(maxLength:120,decoration:const InputDecoration(labelText:'Ask about this lesson',hintText:'Enter a term or question',prefixIcon:Icon(Icons.search)),
            onChanged:(v)=>setState(()=>_query=v.trim())),
          if(_query.isNotEmpty)SprintPanel(child:Builder(builder:(context){
            final matches=lessonMatches(widget.passage,_query);
            return SelectableText(matches.isEmpty?'No passage matches. Try a key term from the lesson.':
              'From this lesson\n\n${matches.join('\n\n')}');
          })),
        ],
        for(final label in widget.replies.keys) Padding(padding:const EdgeInsets.only(bottom:6),child:
          OutlinedButton(onPressed:()=>setState((){_choice=label;_speaking=false;}),child:Text(label))),
        if(content!=null) SprintPanel(child:Semantics(liveRegion:true,child:
          SprintReader(key:ValueKey(_choice),text:content,nigeriaOnly:true,
            onSpeaking:(value){if(mounted)setState(()=>_speaking=value);}))),
        TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Back to studying')),
      ]),
    );
  }
}
