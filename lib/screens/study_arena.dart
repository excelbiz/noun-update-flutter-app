import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../core/api_client.dart';
import '../core/app_config.dart';
import '../core/study_coach_store.dart';
import '../widgets/native_ui.dart';

/// Low-bandwidth text-only lobby and resumable, server-graded head-to-head quiz.
class StudyArenaPage extends StatefulWidget {
  const StudyArenaPage({super.key,required this.api,required this.accountId,required this.semester,required this.courses});
  final ApiClient api;
  final String accountId,semester;
  final List<String> courses;
  @override State<StudyArenaPage> createState()=>_StudyArenaPageState();
}
class _StudyArenaPageState extends State<StudyArenaPage> with WidgetsBindingObserver {
  final storage=const FlutterSecureStorage();
  late final int generation=widget.api.sessionGeneration;
  late String course=widget.courses.isEmpty?'':widget.courses.first;
  Map<String,dynamic>? lobby,match;
  List<int> choices=[];
  int index=0;
  bool online=false,busy=false,polling=false,offline=false,frozen=false,foreground=true;
  String? error;
  Timer? ticker;
  Future<void> writes=Future.value();
  int tick=0;
  DateTime? deadline;
  bool get current=>mounted&&widget.api.sessionGeneration==generation;
  String get key=>'nu-arena-v1-${widget.accountId}-${widget.semester}';
  String get claimKey=>'${key}-claim';
  bool get hasMatch=>match!=null;
  String get state=>'${match?['state']??''}';
  bool get playable=>state=='playing'&&match?['submitted']!=true&&questions.isNotEmpty;
  List<Map<String,dynamic>> get questions=>records(match?['questions']);
  int get answered=>choices.where((v)=>v>=0).length;
  int get seconds=>deadline==null?0:deadline!.difference(DateTime.now()).inSeconds.clamp(0,600).toInt();
  String get clock=>'${seconds~/60}:${(seconds%60).toString().padLeft(2,'0')}';
  Map<String,dynamic> data(Map<String,dynamic> r)=>unpack(r);
  Map<String,dynamic> body([Map<String,dynamic> extra=const{}])=>{'semester':widget.semester,...extra};
  String route(String id)=>'/arena/match/$id';
  bool owner(Map<String,dynamic> r)=>r['account_id']==widget.accountId&&r['semester']==widget.semester&&widget.courses.contains(r['course']);
  @override void initState(){
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(start());
    ticker=Timer.periodic(const Duration(seconds:1),(_){
      if(!current||!foreground||ModalRoute.of(context)?.isCurrent!=true)return;
      if(hasMatch)setState(()=>tick++);
      else tick++;
      if(tick%(hasMatch||online?12:30)==0&&!busy&&!polling)unawaited(refresh(quiet:true));
    });
  }
  @override void didChangeAppLifecycleState(AppLifecycleState s){
    foreground=s==AppLifecycleState.resumed;
    if(foreground&&current&&!busy)unawaited(refresh(quiet:true));
  }
  @override void dispose(){ticker?.cancel();WidgetsBinding.instance.removeObserver(this);super.dispose();}
  Future<void> start()async{
    // A cached packet has no answer key. Restore only this exact account and semester.
    try{
      final raw=await storage.read(key:key);
      if(raw!=null&&current){
        final saved=Map<String,dynamic>.from(jsonDecode(raw) as Map);
        final cached=Map<String,dynamic>.from(saved['match'] as Map);
        final restored=List<int>.from(saved['choices'] as List? ?? []);
        final expiry=DateTime.tryParse('${saved['deadline']}');
        if(owner(cached)&&cached['state']=='playing'&&expiry!=null&&expiry.isAfter(DateTime.now())
            &&restored.length==records(cached['questions']).length){
          setState((){match=cached;choices=restored;deadline=expiry;frozen=saved['frozen']==true;offline=true;course='${cached['course']}';});
        }
      }
    }catch(_){/* A damaged cache is ignored, never used to award points. */}
    if(current)await refresh();
  }
  Future<void> persist()async{
    if(!current||!playable)return;
    final saved=jsonEncode({'match':match,'choices':List<int>.of(choices),'deadline':deadline?.toIso8601String(),'frozen':frozen});
    final task=writes.then((_)async{try{await storage.write(key:key,value:saved);}catch(_){/* Keep the live game usable. */}});
    writes=task;await task;
  }
  Future<void> clearDraft()async{
    final task=writes.then((_)async{try{await storage.delete(key:key);}catch(_){}});
    writes=task;await task;
  }
  Future<void> applyMatch(Map<String,dynamic> value)async{
    if(!current)return;
    if(!owner(value))throw const ApiException('The challenge is not available for your account.');
    final same=value['id']==match?['id'];
    final oldChoices=choices;
    final now=(value['server_now'] as num?)?.toInt()??0;
    final end=(value['deadline'] as num?)?.toInt()??now;
    final fresh=records(value['questions']);
    setState((){
      match=value;course='${value['course']}';offline=false;error=null;
      deadline=DateTime.now().add(Duration(seconds:(end-now).clamp(0,600).toInt()));
      if(!same||oldChoices.length!=fresh.length){
        choices=List.filled(fresh.length,-1);index=0;frozen=false;
      }
      if(value['submitted']==true)frozen=false;
    });
    if(playable){await persist();}else{await clearDraft();}
  }
  Future<void> refresh({bool quiet=false})async{
    if(!current||widget.courses.isEmpty||polling||busy)return;
    polling=true;
    if(!quiet)setState(()=>error=null);
    try{
      // A submitted packet can be retried after interruption. First submission remains immutable.
      if(hasMatch){
        if(quiet&&['done','expired','declined'].contains(state))return;
        final id='${match!['id']}';
        final previousFrozen=frozen;
        final response=data(await widget.api.getJson('${route(id)}?semester=${widget.semester}'));
        if(!current||match?['id']!=id)return;
        await applyMatch(response);
        if(current&&previousFrozen&&frozen&&playable&&answered==questions.length&&seconds>0){
          await sendAnswers();
        }
      }else{
        final selected=course;
        final response=data(await widget.api.postJson('/arena/lobby',body({'course':selected,'online':online&&foreground})));
        if(!current||course!=selected)return;
        if(!owner(response))throw const ApiException('Course registration changed. Reopen Study Hub.');
        setState((){lobby=response;offline=false;error=null;});
        final id=response['active_id'];
        if(id is String&&id.isNotEmpty){
          final active=data(await widget.api.getJson('${route(id)}?semester=${widget.semester}'));
          if(current)await applyMatch(active);
        }
      }
    }catch(e){
      if(current){
        final temporary=StudyCoachStore.temporary(e);
        if(e is ApiException&&(e.code=='SEMESTER_CHANGED'||e.code=='ARENA_COURSE'||e.statusCode==401||e.statusCode==403||e.statusCode==404)){
          setState((){match=null;lobby=null;choices=[];frozen=false;online=false;error=studentMessage(e);});
          await clearDraft();
        }else{
          setState((){offline=temporary;error=studentMessage(e);});
        }
      }
    }finally{polling=false;if(current)setState((){});}
  }
  Future<void> action(Future<void> Function() run)async{
    if(!current||busy||polling)return;
    setState((){busy=true;error=null;});
    try{await run();}
    catch(e){if(current)setState((){error=studentMessage(e);offline=StudyCoachStore.temporary(e);});}
    finally{if(current)setState(()=>busy=false);}
  }
  Future<void> challenge(String peer)=>action(()async{
    final response=data(await widget.api.postJson('/arena/invite',body({'course':course,'opponent':peer})));
    if(!current)return;
    await applyMatch(data(await widget.api.getJson('${route('${response['id']}')}?semester=${widget.semester}')));
  });
  Future<void> decide(bool accept)=>action(()async{
    final id='${match!['id']}';
    await applyMatch(data(await widget.api.postJson('${route(id)}/${accept?'accept':'decline'}',body())));
  });
  Future<void> choose(int answer)async{
    if(frozen||!playable||seconds<=0)return;
    setState(()=>choices[index]=answer);
    await persist();
  }
  Future<void> sendAnswers()async{
    if(!current||!playable||answered!=questions.length||seconds<=0)return;
    final id='${match!['id']}';
    setState(()=>frozen=true);
    await persist();
    final response=data(await widget.api.postJson('${route(id)}/submit',body({'answers':List<int>.of(choices)})));
    await applyMatch(response);
  }
  Future<void> redeem()=>action(()async{
    if(AppConfig.playStoreEdition)return;
    final key=await storage.read(key:claimKey)??coachRequestId();
    await storage.write(key:claimKey,value:key);
    final result=data(await widget.api.postJson('/arena/redeem',body({'request_id':key})));
    if(!current)return;
    await storage.delete(key:claimKey);
    if(!mounted||!current)return;
    nuMessage(context,'Reward claim ${result['state']}. Wallet credit follows administrative review.');
    // Invalidate displayed eligibility until the lobby refreshes.
    setState(()=>lobby=null);
  }).then((_)=>refresh());
  void leaveMatch(){
    if(!current)return;
    setState((){match=null;choices=[];frozen=false;deadline=null;index=0;error=null;});
    unawaited(clearDraft());unawaited(refresh());
  }
  Future<void> previousGame()=>action(()async{
    final id=lobby?['last_id'];
    if(id is String)await applyMatch(data(await widget.api.getJson('${route(id)}?semester=${widget.semester}')));
  });
  void changeCourse(String? value){
    if(value==null||value==course||busy||polling)return;
    setState((){course=value;lobby=null;});
    unawaited(refresh());
  }
  void levels(){
    final list=lobby?['levels'] as List? ?? const[];
    showModalBottomSheet<void>(context:context,isScrollControlled:true,builder:(context)=>SafeArea(child:SizedBox(
      height:MediaQuery.sizeOf(context).height*.75,
      child:Column(children:[const Padding(padding:EdgeInsets.all(16),child:Text('15 Arena ranks',style:TextStyle(fontSize:20,fontWeight:FontWeight.w800))),
        Expanded(child:ListView(children:[for(final (i,item) in list.indexed)
          ListTile(leading:CircleAvatar(child:Text('${i+1}')),title:Text('${item[1]}'),trailing:Text('${item[0]} XP'))]))]))));
  }
  Widget lobbyView(BuildContext context){
    final stats=lobby;
    final rank=stats?['rank'] is Map?Map<String,dynamic>.from(stats!['rank'] as Map):<String,dynamic>{};
    final xp=(stats?['lifetime_xp'] as num?)?.toInt()??0;
    final threshold=(rank['threshold'] as num?)?.toInt()??0;
    final next=(rank['next'] as num?)?.toInt();
    final progress=next==null?1.0:((xp-threshold)/(next-threshold)).clamp(0.0,1.0).toDouble();
    final reward=(stats?['reward_xp'] as num?)?.toInt()??0;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      NuPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[Icon(Icons.emoji_events_rounded,size:34,color:Theme.of(context).colorScheme.primary),
          const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(rank.isEmpty?'Study Arena':'${rank['name']} · Level ${rank['stage']}/15',style:Theme.of(context).textTheme.titleLarge),
            Text('$xp lifetime game XP')]))]),
        const SizedBox(height:10),LinearProgressIndicator(value:progress,borderRadius:BorderRadius.circular(10)),
        if(next!=null)Text('${next-xp} XP to the next rank'),
        TextButton.icon(onPressed:stats==null?null:levels,icon:const Icon(Icons.leaderboard_outlined),label:const Text('View all 15 ranks')),
      ])),
      DropdownButtonFormField<String>(key:ValueKey(course),initialValue:course,decoration:const InputDecoration(labelText:'Registered course'),
        items:widget.courses.map((code)=>DropdownMenuItem(value:code,child:Text(code))).toList(),onChanged:busy||polling?null:changeCourse),
      const SizedBox(height:10),
      NuPanel(child:SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Available for challenges'),
        subtitle:const Text('Show my study alias to course mates while I am in the Arena.'),
        value:online,onChanged:busy||polling?null:(v){setState(()=>online=v);unawaited(refresh());})),
      const NuTitle('Course mates online',subtitle:'Challenge someone who is available for this course.'),
      if(stats==null&&!offline)const LinearProgressIndicator(),
      if(stats!=null&&records(stats['players']).isEmpty)const NuPanel(child:Text('No available course mates yet. Check again shortly.')),
      for(final peer in records(stats?['players']))ListTile(
        contentPadding:const EdgeInsets.symmetric(horizontal:2),
        leading:const CircleAvatar(child:Icon(Icons.person_outline)),
        title:Text('${peer['alias']}'),subtitle:Text('${peer['rank']} · ${peer['xp']} XP'),
        trailing:FilledButton.tonal(onPressed:busy||polling||offline||!online?null:()=>challenge('${peer['id']}'),child:const Text('Ping'))),
      if(stats?['last_id']!=null)OutlinedButton.icon(onPressed:busy||polling||offline?null:previousGame,icon:const Icon(Icons.history),label:const Text('Last game')),
      NuTitle('$course leaderboard',subtitle:'Current semester · ranked by earned game XP'),
      if(records(stats?['leaderboard']).isEmpty)const NuPanel(child:Text('Finish a ranked game to appear here.')),
      for(final row in records(stats?['leaderboard']))ListTile(
        leading:CircleAvatar(child:Text('${row['position']}')),title:Text('${row['alias']}${row['me']==true?' (You)':''}'),
        trailing:Text('${row['xp']} XP',style:const TextStyle(fontWeight:FontWeight.bold))),
      if(!AppConfig.playStoreEdition&&stats?['rewards_available']==true)NuPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        const NuTitle('Game wallet rewards',subtitle:'1,000 qualifying game XP = ₦50 wallet credit. Maximum ₦500 per semester. No cash payouts.'),
        Text('$reward available reward XP',style:Theme.of(context).textTheme.titleMedium),
        LinearProgressIndicator(value:(reward/1000).clamp(0.0,1.0).toDouble()),
        const SizedBox(height:8),
        Text('Reserved/credited this semester: ${naira(stats?['reserved_minor'])}'),
        const Text('Only verified wins with at least 8/10 and an opponent scoring at least 5/10 qualify; 3 rewarded wins per day, 1 per opponent daily.'),
        FilledButton.icon(onPressed:reward>=1000&&stats?['claims_open']==true&&!offline&&!busy&&!polling&&((stats?['reserved_minor'] as num?)?.toInt()??0)<50000?redeem:null,
          icon:const Icon(Icons.account_balance_wallet_outlined),label:const Text('Request ₦50 wallet credit')),
        if(stats?['claims_open']!=true)const Text('Wallet claims open after the semester reward budget is enabled.'),
        for(final claim in records(stats?['claims']))ListTile(title:Text('₦50 · ${claim['state']}'),subtitle:claim['wallet_reference']!=null?Text('${claim['wallet_reference']}'):null),
      ])),
      const NuPanel(child:Text('10 questions · 10 minutes · accuracy wins. No entry fee. Up to ten ranked games a day; only two scored games against the same opponent daily.')),
    ]);
  }
  Widget matchView(BuildContext context){
    final m=match!;
    if(state=='pending')return NuPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const Icon(Icons.sports_esports_rounded,size:44),
      Text(m['incoming']==true?'Challenge received':'Challenge sent',style:Theme.of(context).textTheme.headlineSmall,textAlign:TextAlign.center),
      Text('${m['opponent']} · ${m['course']}',textAlign:TextAlign.center),
      Text('Invitation expires in $clock',textAlign:TextAlign.center),
      if(m['incoming']==true)...[
        FilledButton(onPressed:busy||polling||offline||seconds==0?null:()=>decide(true),child:const Text('Accept challenge')),
        OutlinedButton(onPressed:busy||polling||offline?null:()=>decide(false),child:const Text('Decline')),
      ]else const Text('Waiting for your course mate to accept.',textAlign:TextAlign.center),
    ]));
    if(state=='playing'&&m['submitted']==true)return NuPanel(child:Column(children:[
      const Icon(Icons.check_circle_outline,size:48),const NuTitle('Answers received',subtitle:'Waiting for your opponent to finish. Your answers are locked.'),
      Text('Deadline $clock'),TextButton(onPressed:busy||polling?null:()=>refresh(),child:const Text('Check result')),
    ]));
    if(playable){
      final q=questions[index];final options=(q['options'] as List).cast<String>();
      return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[Expanded(child:Text('${m['course']} vs ${m['opponent']}',maxLines:2)),const Icon(Icons.timer_outlined),Text(' $clock')]),
        const SizedBox(height:8),LinearProgressIndicator(value:answered/questions.length),
        Text('$answered of ${questions.length} answered'),
        NuPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text('Question ${index+1} / ${questions.length}',style:Theme.of(context).textTheme.labelLarge),
          const SizedBox(height:8),Text('${q['question']}',style:Theme.of(context).textTheme.titleLarge),
          const SizedBox(height:12),
          for(final (i,option) in options.indexed)Padding(padding:const EdgeInsets.only(bottom:8),child:OutlinedButton(
            style:OutlinedButton.styleFrom(backgroundColor:choices[index]==i?Theme.of(context).colorScheme.primaryContainer:null,
              padding:const EdgeInsets.all(13),alignment:Alignment.centerLeft),
            onPressed:frozen||busy||seconds<=0?null:()=>choose(i),child:Text('${String.fromCharCode(65+i)}. $option'))),
        ])),
        Row(children:[
          OutlinedButton(onPressed:index>0?()=>setState(()=>index--):null,child:const Text('Previous')),
          const Spacer(),FilledButton.tonal(onPressed:index<questions.length-1?()=>setState(()=>index++):null,child:const Text('Next')),
        ]),
        const SizedBox(height:12),
        FilledButton.icon(onPressed:answered==questions.length&&!busy&&!polling&&seconds>0?()=>action(sendAnswers):null,
          icon:const Icon(Icons.check),label:Text(frozen?'Retry locked submission':'Submit final answers')),
        if(frozen)const Text('Answers are locked locally until the server confirms receipt. Reconnect before the deadline.'),
        if(offline)const Text('Offline: keep answering. Submission requires a connection before the server deadline.'),
        if(seconds<=0)const Text('Time ended. Reconnect to retrieve the official result. Unreceived answers cannot earn XP.'),
      ]);
    }
    final complete=state=='done';final mine=(m['my_score'] as num?)?.toInt()??0;final opponent=(m['other_score'] as num?)?.toInt()??0;
    return NuPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Icon(complete?Icons.emoji_events_rounded:Icons.info_outline,size:50,color:Theme.of(context).colorScheme.primary),
      Text(complete?(mine>opponent?'Victory!':mine==opponent?'Draw!':'Keep practising!'):state=='declined'?'Challenge declined':'Challenge expired',
        style:Theme.of(context).textTheme.headlineSmall,textAlign:TextAlign.center),
      if(complete)...[
        Text('You $mine/10 · Opponent $opponent/10',textAlign:TextAlign.center),
        Text('+${m['xp']} game XP',textAlign:TextAlign.center,style:Theme.of(context).textTheme.titleLarge),
        if(!AppConfig.playStoreEdition&&m['reward_xp'] is num&&(m['reward_xp'] as num)>0)
          Text('+${m['reward_xp']} eligible reward XP',textAlign:TextAlign.center),
      ]else const Text('No completed competition; no reward was awarded.',textAlign:TextAlign.center),
      const SizedBox(height:16),FilledButton(onPressed:leaveMatch,child:const Text('Back to Arena')),
    ]));
  }
  @override Widget build(BuildContext context){
    if(!current||widget.courses.isEmpty)return const NuPage(title:'Study Arena',child:Center(child:Text('Select your registered semester courses first.')));
    return NuPage(title:'Study Arena',actions:[IconButton(onPressed:busy||polling?null:()=>refresh(),icon:const Icon(Icons.refresh),tooltip:'Refresh')],
      child:ListView(padding:const EdgeInsets.all(16),children:[
        if(error!=null)NuPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(error!),TextButton(onPressed:busy||polling?null:()=>refresh(),child:const Text('Retry'))])),
        if(busy)const LinearProgressIndicator(),
        if(hasMatch)matchView(context)else lobbyView(context),
      ]));
  }
}
