import 'synced_study_hub.dart';
import '../core/app_support.dart';
import 'study_flashcards.dart';
import '../core/study_coach_store.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/academic_period.dart';
import '../core/assessments.dart';
import '../core/mobile_content.dart';
import '../core/api_client.dart';
import '../core/saved_resource_store.dart';
import '../widgets/native_ui.dart';
import '../widgets/glass_components.dart';
import '../core/green_glass.dart';
import '../core/study_state_store.dart';
import 'native_tools.dart';
import 'native_past_questions.dart';
import 'native_mock.dart';
import 'native_pop_practice.dart';

class StudentWorkspace extends ChangeNotifier {
  StudentWorkspace(this.scope,{ApiClient? api}):api=api??ApiClient();
  final String scope;
  final ApiClient api;
  Map<String,String> details={};
  List<String> courses=[];
  Set<String> pins={};
  int revision=0;
  bool dirty=false;
  bool syncing=false;
  Map<String,dynamic>? conflict;
  int _edits=0,_generation=0;
  void beginEdit(){_edits++;_generation++;}
  void endEdit(){if(_edits>0)_edits--;}
  void _checkOwner(Map<String,dynamic> data){
    if(data['account_id']!=null && '${data['account_id']}'!=scope)throw const ApiException('The signed-in account changed. Reopen your workspace.');
  }
  Future<void> resolveConflict(bool keepLocal)async{
    final remote=conflict;if(remote==null||syncing)return;
    syncing=true;
    try{
      if(keepLocal){await _push(baseRevision:(remote['revision'] as num).toInt());}
      else{_applyRemote(remote);await _persist();}
      conflict=null;
    }on ApiException catch(e){
      if(e.code=='WORKSPACE_CONFLICT'){conflict=await _remote();}else{rethrow;}
    }finally{syncing=false;notifyListeners();}
  }
  bool get canSync=>RegExp(r'^\d+$').hasMatch(scope);
  bool get syncPending=>canSync&&dirty;
  bool get hasStudentDetails=>details.entries.any((entry)=>entry.key!='Session'&&entry.key!='Semester'&&entry.value.trim().isNotEmpty);
  AcademicPeriod? _serverPeriod;
  List<Map<String,dynamic>> history=[];
  String? _listSemester;
  bool _periodChecking=false;
  void _applySemester(AcademicPeriod value){
    final old=AcademicPeriod.fromKey(_listSemester??details['Session']);
    if(old!=null&&old.sessionKey!=value.sessionKey){
      if(courses.isNotEmpty&&!history.any((r)=>r['semester']==old.sessionKey)){
        history=[{'semester':old.sessionKey,'courses':List<String>.of(courses),'outcomes':<String,String>{}},...history];
      }
      courses=[];dirty=false;conflict=null;
    }
    _listSemester=value.sessionKey;
    _serverPeriod=value;
    _ensureCurrentPeriod();
  }
  Future<bool> refreshSemester()async{
    if(_periodChecking||syncing||_edits>0)return false;
    _periodChecking=true;
    final old=period?.sessionKey;
    try{
      await _refreshPeriod();
      final changed=old!=period?.sessionKey;
      if(changed){await _persist();await _syncLoaded();notifyListeners();}
      return changed;
    }finally{_periodChecking=false;}
  }
  Future<void> reportOutcome(String term,String course,String outcome)async{
    if(!canSync)throw const ApiException('Sign in to save course results.');
    final response=unpack(await api.postJson('/workspace/outcome',{'semester':term,'course':course,'outcome':outcome}));
    _checkOwner(response);
    if(response['history'] is List)history=records(response['history']);
    await _persist();notifyListeners();
  }
  AcademicPeriod? get period=>_serverPeriod;
  List<String>? get currentCourses=>period==null?null:List<String>.unmodifiable(courses);
  Future<void> _refreshPeriod() async {
    try {
      final data=unpack(await api.getJson(canSync?'/semester-learning/current':'/academic/semester'));
      final value=AcademicPeriod.fromKey(data['semester']);
      if(value==null)return;
      _applySemester(value);
      await (await SharedPreferences.getInstance()).setString('nu-period-$scope',value.sessionKey);
    } catch (_) { /* Keep the last verified server value while offline. */ }
  }
  String get key=>'nu-workspace-v1-$scope';

  Future<void> _persist() async {
    final ok=await (await SharedPreferences.getInstance()).setString(key,jsonEncode({
      'details':details,'courses':courses,'pins':pins.toList(),'revision':revision,'dirty':dirty,'semester':_listSemester,'history':history,
    }));
    if(!ok)throw StateError('Could not save your changes.');
  }

  bool _ensureCurrentPeriod(){
    if(!hasStudentDetails)return false;
    final current=period;
    if(current==null)return false;
    final changed=details['Session']!=current.sessionKey||details['Semester']!=current.semesterLabel;
    if(changed){
      details={...details,'Session':current.sessionKey,'Semester':current.semesterLabel};
    }
    return changed;
  }

  void _applyRemote(Map<String,dynamic> remote){
    _checkOwner(remote);
    conflict=null;
    final remotePeriod=AcademicPeriod.fromKey(remote['semester']);
    if(remotePeriod!=null)_applySemester(remotePeriod);
    if(remote['history'] is List){
      final archived=records(remote['history']);
      history=[...archived,...history.where((r)=>!archived.any((a)=>a['semester']==r['semester']))];
    }
    details=Map<String,String>.from(remote['details'] as Map? ?? const {});
    final remoteListPeriod=AcademicPeriod.fromKey(remote['semester']??details['Session']);
    courses=(period!=null&&remoteListPeriod!=null&&period!.sessionKey!=remoteListPeriod.sessionKey)?[]:List<String>.from(remote['courses'] as List? ?? const []);
    _ensureCurrentPeriod();
    pins=Set<String>.from(remote['pins'] as List? ?? const []).where((id)=>!isPasService(id)).toSet();
    revision=(remote['revision'] as num?)?.toInt()??0;
    dirty=false;
  }

  Future<Map<String,dynamic>> _remote()async{final data=unpack(await api.getJson('/workspace'));_checkOwner(data);return data;}

  Future<void> _push({int? baseRevision})async{
    _ensureCurrentPeriod();
    final generation=_generation;
    final response=unpack(await api.postJson('/workspace',{
      'account_id':scope,
      if(period!=null)'semester':period!.sessionKey,
      'details':details,
      'courses':courses,
      'pins':pins.toList(),
      'base_revision':baseRevision??revision,
    }));
    _checkOwner(response);
    if(generation==_generation){_applyRemote(response);}else{revision=(response['revision'] as num).toInt();dirty=true;}
    await _persist();
  }

  Future<void> _syncLoaded({Map<String,dynamic>? bootstrapRemote}) async {
    if(!canSync||syncing||_edits>0)return;
    syncing=true;
    try{
      final generation=_generation;
      var remote=bootstrapRemote??await _remote();
      final bootTerm=AcademicPeriod.fromKey(remote['semester']);
      if(bootstrapRemote!=null&&period!=null&&bootTerm!=null&&bootTerm.sessionKey!=period!.sessionKey){remote=await _remote();}
      if(generation!=_generation)return;
      _checkOwner(remote);
      final exists=remote['exists']==true;
      final remoteRevision=(remote['revision'] as num?)?.toInt()??0;
      if(dirty || (!exists && (details.isNotEmpty||courses.isNotEmpty||pins.isNotEmpty))){
        if(exists && remoteRevision!=revision){conflict=remote;return;}
        try{
          await _push(baseRevision:revision);
        }on ApiException catch(e){
          if(e.code!='WORKSPACE_CONFLICT')rethrow;
          conflict=await _remote();
        }
      }else if(exists){
        _applyRemote(remote);
        if(_ensureCurrentPeriod()){
          dirty=true;
          await _persist();
          await _push(baseRevision:remoteRevision);
        }else{
          await _persist();
        }
      }
    }catch(_){
      // Offline or temporarily unavailable: keep the local copy and retry later.
    }finally{
      syncing=false;
      notifyListeners();
    }
  }

  Future<void> load({Map<String,dynamic>? bootstrapRemote}) async {
    if(_edits>0||syncing)return;
    final prefs=await SharedPreferences.getInstance();
    _serverPeriod=AcademicPeriod.fromKey(prefs.getString('nu-period-$scope'));
    try {
      final raw=(await SharedPreferences.getInstance()).getString(key);
      if(raw!=null){
        final d=jsonDecode(raw) as Map;
        details=Map<String,String>.from(d['details'] as Map? ?? const {});
        courses=List<String>.from(d['courses'] as List? ?? const []);
        pins=Set<String>.from(d['pins'] as List? ?? const []).where((id)=>!isPasService(id)).toSet();
        revision=(d['revision'] as num?)?.toInt()??0;
        dirty=d['dirty'] is bool?d['dirty'] as bool:canSync;
        _listSemester=d['semester'] as String?;
        history=records(d['history']);
      }
    } catch (_) { details={};courses=[];pins={};revision=0;dirty=false; }
    final bootstrapPeriod=AcademicPeriod.fromKey(bootstrapRemote?['semester']);
    if(bootstrapPeriod!=null)_applySemester(bootstrapPeriod);
    else if(_serverPeriod!=null)_applySemester(_serverPeriod!);
    await _refreshPeriod();
    await _persist();
    notifyListeners();
    await _syncLoaded(bootstrapRemote:bootstrapRemote);
  }

  Future<void> save() async {
    _generation++;
    _ensureCurrentPeriod();
    dirty=canSync;
    await _persist();
    notifyListeners();
    if(!canSync)return;
    try{
      await _push();
    }on ApiException catch(e){
      if(e.code=='WORKSPACE_CONFLICT'){
        try{
          final remote=await _remote();
          final remotePeriod=AcademicPeriod.fromKey(remote['semester']);
          if(remotePeriod!=null&&remotePeriod.sessionKey!=period?.sessionKey){_applyRemote(remote);await _persist();}
          else{conflict=remote;}
        }catch(_){/* Keep the local edit queued for the next sync. */}
      }
      // Any other network/server error leaves the local edit queued safely.
    }catch(_){/* Keep the local edit queued safely. */}
    notifyListeners();
  }
}

class StudentSetup extends StatefulWidget {
  const StudentSetup({super.key,required this.workspace});
  final StudentWorkspace workspace;
  @override State<StudentSetup> createState()=>_StudentSetupState();
}
class _StudentSetupState extends State<StudentSetup> {
  final fields=<String,TextEditingController>{};bool saving=false;
  @override void initState(){super.initState();widget.workspace.beginEdit();for(final k in ['Name','Programme','Faculty','Level','Study centre']){fields[k]=TextEditingController(text:widget.workspace.details[k]??'');}}
  @override void dispose(){for(final c in fields.values){c.dispose();}widget.workspace.endEdit();super.dispose();}
  @override Widget build(BuildContext context){
    final period=widget.workspace.period;
    return NuPage(title:'Student details',child:ListView(padding:const EdgeInsets.all(20),children:[
      const NuTitle('Make this your dashboard',subtitle:'Add what you know. You can complete optional details later.'),
      WorkspaceConflictNotice(workspace:widget.workspace),
      Text(widget.workspace.canSync?'Saved offline on this device and synchronised to your NOUN Update account when connected.':'Saved on this device. Sign in to synchronise these details across devices.'),const SizedBox(height:16),
      NuPanel(child:Row(children:[const Icon(Icons.calendar_month_outlined),const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('Current academic period',style:TextStyle(fontWeight:FontWeight.w800)),const SizedBox(height:3),Text(period?.displayLabel ?? 'Connect to sync the active semester')]))])),
      const SizedBox(height:14),
      for(final f in fields.entries)Padding(padding:const EdgeInsets.only(bottom:14),child:TextField(controller:f.value,maxLength:120,decoration:InputDecoration(labelText:f.key,counterText:''))),
      FilledButton(onPressed:saving?null:() async {
        setState(()=>saving=true);
        final old=Map<String,String>.from(widget.workspace.details);
        widget.workspace.details={for(final f in fields.entries)f.key:f.value.text.trim(),if(period!=null) 'Session':period.sessionKey,if(period!=null) 'Semester':period.semesterLabel};
        try{await widget.workspace.save();if(context.mounted)Navigator.pop(context);}catch(_){widget.workspace.details=old;if(context.mounted)nuMessage(context,'Could not save your details. Please try again.');}finally{if(mounted)setState(()=>saving=false);}
      },child:Text(saving?'Saving…':'Save details')),
    ]));
  }
}

class MyCoursesPage extends StatefulWidget {
  const MyCoursesPage({super.key,required this.workspace,required this.openResource,this.onSignIn});
  final StudentWorkspace workspace;
  final void Function(String id,String label) openResource;
  final Future<String?> Function()? onSignIn;
  @override State<MyCoursesPage> createState()=>_MyCoursesPageState();
}
class _MyCoursesPageState extends State<MyCoursesPage>{
 final code=TextEditingController();String? error;bool saving=false,bookmarksReady=false;
 late final SavedResourceStore saved;
 String section='Registered',query='';
 List<Map<String,dynamic>> library=[];
 Object? libraryError;
 bool libraryLoading=false;
 bool get glass=>GreenGlass.of(context)!=null;
 String? get studentId=>widget.workspace.canSync?widget.workspace.scope:null;
 final progress=<String,double>{};
 final _checked=<String>{};
 final _titles=<String,String>{};
 final _titleRequested=<String>{};
 AssessmentSnapshot? _assessments;
 bool _assessmentsLoading=false;
 int _assessmentRequest=0;

 Future<void> _loadAssessments() async {
  final request=++_assessmentRequest;
  final list=List<String>.of(widget.workspace.courses);
  setState((){_assessments=null;_assessmentsLoading=list.isNotEmpty;});
  if(list.isEmpty)return;
  try{
   final data=await AssessmentSnapshot.fetch(widget.workspace.api,list,
     programme:widget.workspace.details['Programme'],faculty:widget.workspace.details['Faculty']);
   if(mounted&&request==_assessmentRequest)setState(()=>_assessments=data);
  }catch(_){/* The workspace is still usable while academic data is unavailable. */}
  finally{if(mounted&&request==_assessmentRequest)setState(()=>_assessmentsLoading=false);}
 }

 String _courseSubtitle(String course){
  final components=_assessments?.forCourse(course)??const <AssessmentComponent>[];
  return [_titles[course]??'Course materials and study tools',
    ...components.map((component)=>component.label)].join(' · ');
 }
 Future<void> _loadTitles() async {
  final codes=widget.workspace.courses.take(12).where(_titleRequested.add).toList();
  for(var i=0;i<codes.length;i+=3) {
   if(!mounted)return;
   await Future.wait(codes.skip(i).take(3).map((c)async{
    try{
     final result=unpack(await widget.workspace.api.getJson('/materials?q=${Uri.encodeQueryComponent(c)}'));
     final match=records(result['items']).where((r)=>exactCourseCode(r['course_code'])==c).firstOrNull;
     final title='${match?['title']??''}'.trim();
     if(mounted&&title.isNotEmpty)setState(()=>_titles[c]=title);
    }catch(_){/* The registered list also works offline. */}
   }));
  }
 }
 @override void didChangeDependencies(){super.didChangeDependencies();if(glass){loadProgress();_loadTitles();}}
 Future<void> loadProgress({bool refresh=false})async{
  final courses=widget.workspace.courses.where((c)=>refresh||_checked.add(c)).toList();
  await Future.wait(courses.map((course)async{
    try{
      final ratio=await StudyStateStore(api:widget.workspace.api,courseCode:course,userId:studentId).cachedProgress();
      if(mounted)setState((){if(ratio==null){progress.remove(course);}else{progress[course]=ratio;}});
    }catch(_){/* Reading history is optional. */}
  }));
 }
 Future<void> searchLibrary()async{
  if(libraryLoading)return;
  final search=query;
  setState((){libraryLoading=true;libraryError=null;});
  try{
   final result=unpack(await widget.workspace.api.getJson('/materials?q=${Uri.encodeQueryComponent(search)}'));
   if(mounted&&query==search)setState(()=>library=records(result['items']));
  }catch(e){if(mounted&&query==search)setState(()=>libraryError=e);}
  finally{if(mounted){setState(()=>libraryLoading=false);if(query!=search&&section=='All Courses')searchLibrary();}}
 }
 void addCourse(){
  final c=exactCourseCode(code.text);
  if(c==null){setState(()=>error='Enter a course code such as CIT411.');return;}
  if(widget.workspace.courses.contains(c)){setState(()=>error='This course is already saved.');return;}
  update([...widget.workspace.courses,c]);
 }
 Future<void> removeCourse(String c)async{
  final yes=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(title:Text('Remove $c?'),
    content:const Text('This also removes it from your synchronised course list.'),
    actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),
      FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Remove'))]));
  if(yes==true&&mounted)await update(widget.workspace.courses.where((v)=>v!=c).toList());
 }
 void glassHub(String course)=>pushNu(context,GlassCourseOverview(api:widget.workspace.api,code:course,userId:studentId,
    programme:widget.workspace.details['Programme'],faculty:widget.workspace.details['Faculty'],
    assessments:_assessments?.forCourse(course)??const [],onSignIn:widget.onSignIn,
    openResource:widget.openResource)).then((_){if(mounted){loadProgress(refresh:true);_loadAssessments();}});
 Widget glassCourses(BuildContext context){
  final items=widget.workspace.courses.where((c)=>'$c ${_titles[c]??''}'.toLowerCase().contains(query.toLowerCase())&&
    (section!='Favourites'||saved.contains(bookmarkKey(c)))).toList();
  return ListView(padding:const EdgeInsets.fromLTRB(15,8,15,25),children:[
    GlassRow(icon:Icons.insights_rounded,title:widget.workspace.period?.displayLabel??'Semester history',
      subtitle:'Growth analytics and previous courses',compact:true,
      onTap:()=>pushNu(context,SemesterGrowthPage(workspace:widget.workspace))),
    TextField(onChanged:(v){setState(()=>query=v.trim());},onSubmitted:(_){if(section=='All Courses')searchLibrary();},
      decoration:InputDecoration(hintText:'Search course code or title',prefixIcon:const Icon(Icons.search),
        suffixIcon:section=='All Courses'?IconButton(tooltip:'Search course catalogue',onPressed:searchLibrary,icon:const Icon(Icons.arrow_forward)):null)),
    const SizedBox(height:9),
    GlassSegments(labels:['Registered (${widget.workspace.courses.length})','All Courses','Favourites'],
      selected:const ['Registered','All Courses','Favourites'].indexOf(section),
      onSelected:(i){setState(()=>section=const ['Registered','All Courses','Favourites'][i]);if(i==1)searchLibrary();}),
    const SizedBox(height:7),
    WorkspaceConflictNotice(workspace:widget.workspace),
    if(section=='All Courses')...[
      if(libraryLoading)const LinearProgressIndicator(),
      if(libraryError!=null)AsyncError(libraryError!,searchLibrary),
      if(!libraryLoading&&libraryError==null&&library.isEmpty)const NuPanel(child:Text('No courses found. Try a different search.')),
      for(final row in library)GlassRow(icon:Icons.menu_book_rounded,title:'${row['course_code']}',
        subtitle:'${row['title']??'Course material'} · ${widget.workspace.courses.contains(row['course_code'])?'Registered':'Tap to register'}',compact:true,onTap:(){final c=exactCourseCode(row['course_code']);if(c!=null&&!widget.workspace.courses.contains(c)){update([...widget.workspace.courses,c]);}else if(c!=null){glassHub(c);}}),
      if(!libraryLoading&&libraryError==null&&library.isEmpty&&query.isNotEmpty)TextButton.icon(onPressed:()async{
        final contact=await SupportConfiguration.load(widget.workspace.api);
        await contact.openWhatsApp('Hello NOUN Update Support, I cannot find ${query} for ${widget.workspace.period?.sessionKey??'my semester'}. Please provide the course resources. Sent from the mobile app.');
      },icon:const Icon(Icons.support_agent),label:const Text('Request a missing course on WhatsApp')),
    ]else...[
      if(items.isEmpty)NuPanel(child:Text(section=='Favourites'?'Use the bookmark beside a registered course to add it here.':
        query.isEmpty?'Add your registered courses to build your study list.':'No registered course matches this search.')),
      for(final c in items)GlassRow(icon:Icons.menu_book_rounded,title:c,
        subtitle:_courseSubtitle(c),compact:true,progress:progress[c],
        onTap:()=>glassHub(c),end:Row(mainAxisSize:MainAxisSize.min,children:[
          if(progress[c]!=null&&MediaQuery.textScalerOf(context).scale(12)<=15)GlassProgress(value:progress[c]!),
          PopupMenuButton<String>(tooltip:'Options for $c',
          icon:Icon(saved.contains(bookmarkKey(c))?Icons.bookmark_rounded:Icons.more_vert_rounded),
          onSelected:(value){if(value=='save'){toggleBookmark(c);}else{removeCourse(c);}},itemBuilder:(_)=>[
            PopupMenuItem(value:'save',enabled:bookmarksReady,child:Text(saved.contains(bookmarkKey(c))?'Remove favourite':'Add favourite')),
            PopupMenuItem(value:'remove',enabled:!saving,child:const Text('Remove course')),
          ]),
        ])),
      if(section=='Registered')...[
        if(_assessmentsLoading)const LinearProgressIndicator(),
        if(items.isNotEmpty&&!_assessmentsLoading&&_assessments==null)
          TextButton.icon(onPressed:_loadAssessments,icon:const Icon(Icons.refresh),label:const Text('Check assessment formats')),
        const NuTitle('Add a course'),
        TextField(controller:code,textCapitalization:TextCapitalization.characters,onSubmitted:(_){if(!saving)addCourse();},
          decoration:InputDecoration(labelText:'Course code',hintText:'For example, CIT411',errorText:error)),
        const SizedBox(height:9),
        GlassAction(label:'Add course',icon:Icons.add,onPressed:saving?null:addCourse),
      ],
    ],
  ]);
 }

 @override void initState(){super.initState();saved=SavedResourceStore(api:widget.workspace.api,userId:widget.workspace.canSync?widget.workspace.scope:null);_loadBookmarks();_loadAssessments();}
 @override void dispose(){code.dispose();super.dispose();}
 String bookmarkKey(String course)=>'course:$course';
 Future<void> _loadBookmarks()async{await saved.load();if(mounted)setState(()=>bookmarksReady=true);}
 Future<void> toggleBookmark(String course)async{
  if(!bookmarksReady)return;
  final key=bookmarkKey(course),wasSaved=saved.contains(key);
  await saved.setSaved({
    'resource_key':key,
    'resource_type':'course_hub',
    'title':'$course Course Hub',
    'course_code':course,
    'route':'/courses',
  },!wasSaved);
  if(mounted){
    setState((){});
    final pending=saved.pending.containsKey(key);
    nuMessage(context,!wasSaved?(pending?'Course saved on this device. Account sync is pending.':'Course saved to your resources.'):'Course removed from saved resources.');
  }
 }
 Future<void> update(List<String> next) async {if(saving)return;setState(()=>saving=true);final old=List<String>.from(widget.workspace.courses);widget.workspace.courses=next;try{await widget.workspace.save();code.clear();if(mounted){setState(()=>error=null);if(glass){loadProgress();_loadTitles();}_loadAssessments();}}catch(_){widget.workspace.courses=old;if(mounted)setState(()=>error='Could not save your courses. Try again.');}finally{if(mounted)setState(()=>saving=false);}}
 void hub(String course)=>pushNu(context,NuPage(title:course,child:ListView(padding:const EdgeInsets.all(20),children:[
  NuTitle('$course Course Hub',subtitle:'Your resources, together.',trailing:IconButton(tooltip:saved.contains(bookmarkKey(course))?'Remove saved course':'Save course hub',onPressed:bookmarksReady?()=>toggleBookmark(course):null,icon:Icon(saved.contains(bookmarkKey(course))?Icons.bookmark_rounded:Icons.bookmark_border_rounded))),
  AssessmentPreparation(api:widget.workspace.api,course:course,signedIn:studentId!=null,scope:widget.workspace.scope,
    components:_assessments?.forCourse(course)??const [],onSignIn:widget.onSignIn),
  CourseRevision(api:widget.workspace.api,code:course,userId:studentId,open:widget.openResource),
  ListTile(leading:const Icon(Icons.menu_book_outlined),title:const Text('Course material'),
    onTap:()=>pushNu(context,SavedMaterialPage(api:widget.workspace.api,code:course,userId:studentId))),
  ListTile(leading:const Icon(Icons.description_outlined),title:const Text('Smart Course Summary'),
    onTap:()=>pushNu(context,NativeSummary(api:widget.workspace.api,code:course,userId:studentId,signedIn:studentId!=null))),
  ListTile(leading:const Icon(Icons.library_books_outlined),title:const Text('Past Questions'),
    onTap:()=>pushNu(context,NativePastQuestions(api:widget.workspace.api,course:course))),
  ListTile(title:const Text('Reading, notes and exam summaries'),onTap:()=>glassHub(course)),
 ])));
 @override Widget build(BuildContext context)=>NuPage(title:'My Courses',child:ListenableBuilder(listenable:widget.workspace,builder:(context,_)=>glass?glassCourses(context):ListView(padding:const EdgeInsets.all(20),children:[
  ListTile(leading:const Icon(Icons.insights_rounded),title:Text(widget.workspace.period?.displayLabel??'Semester history'),
    subtitle:const Text('Growth analytics and previous courses'),
    onTap:()=>pushNu(context,SemesterGrowthPage(workspace:widget.workspace))),
  const NuTitle('Your semester starts here',subtitle:'Keep your registered courses in one place.'),
  WorkspaceConflictNotice(workspace:widget.workspace),
  Text(widget.workspace.canSync?'Your courses work offline and synchronise with your account across devices.${widget.workspace.syncPending?' Changes are waiting to sync.':''}':'This course list is saved on this device. Sign in to synchronise it across devices.'),const SizedBox(height:16),
  TextField(controller:code,textCapitalization:TextCapitalization.characters,decoration:InputDecoration(labelText:'Course code',hintText:'For example, CIT411',errorText:error)),const SizedBox(height:10),
  FilledButton.icon(onPressed:saving?null:addCourse,icon:const Icon(Icons.add),label:const Text('Add course')),
  const SizedBox(height:20),if(widget.workspace.courses.isEmpty)const NuPanel(child:Text('No courses added yet. Add your first registered course above.')),
  for(final c in widget.workspace.courses)NuPanel(padding:0,child:ListTile(title:Text(c),onTap:()=>hub(c),subtitle:Text(_courseSubtitle(c)),leading:const Icon(Icons.school_outlined),trailing:Row(mainAxisSize:MainAxisSize.min,children:[IconButton(tooltip:saved.contains(bookmarkKey(c))?'Remove saved course':'Save course hub',onPressed:bookmarksReady?()=>toggleBookmark(c):null,icon:Icon(saved.contains(bookmarkKey(c))?Icons.bookmark_rounded:Icons.bookmark_border_rounded)),IconButton(tooltip:'Remove $c',onPressed:saving?null:() async {final yes=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(title:Text('Remove $c?'),content:const Text('This removes it from your saved course list on synchronised devices too.'),actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Remove'))]));if(yes==true)await update(widget.workspace.courses.where((v)=>v!=c).toList());},icon:const Icon(Icons.close))]))),
 ])));
}

class SemesterGrowthPage extends StatelessWidget {
  const SemesterGrowthPage({super.key,required this.workspace});
  final StudentWorkspace workspace;
  @override Widget build(BuildContext context)=>NuPage(title:'Growth Analytics',child:ListenableBuilder(listenable:workspace,builder:(context,_){
    final archived=workspace.history.where((r)=>r['semester']!=workspace.period?.sessionKey).toList();
    final results=archived.expand((r)=>(r['outcomes'] as Map? ?? {}).values).toList();
    return ListView(padding:const EdgeInsets.all(16),children:[
      NuTitle('Your academic journey',subtitle:workspace.period?.displayLabel??'Connect to confirm the current semester'),
      NuPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('${workspace.courses.length} current courses',style:Theme.of(context).textTheme.titleLarge),
        const SizedBox(height:8),
        Text('${results.where((r)=>r=='passed').length} passed · ${results.where((r)=>r=='failed').length} failed'),
        const Text('Results are self-reported, not official grades. Repeated courses are possible carryovers, not confirmed failures.'),
      ])),
      if(archived.isEmpty)const NuPanel(child:Text('Your previous semester courses will appear here when the administrator opens a new semester.')),
      for(final term in archived)...[
        NuTitle('${term['semester']}'),
        for(final code in List<String>.from(term['courses'] as List? ?? []))ListTile(
          title:Text(code),
          subtitle:Text(workspace.courses.contains(code)?'Also registered this semester · possible carryover':'Previous registration'),
          trailing:DropdownButton<String>(
            value:const ['pending','passed','failed','withdrawn'].contains((term['outcomes'] as Map?)?[code])?(term['outcomes'] as Map)[code] as String:'pending',
            items:const ['pending','passed','failed','withdrawn'].map((v)=>DropdownMenuItem(value:v,child:Text(v[0].toUpperCase()+v.substring(1)))).toList(),
            onChanged:workspace.canSync?(value)async{
              if(value==null)return;
              try{await workspace.reportOutcome('${term['semester']}',code,value);}catch(e){if(context.mounted)nuMessage(context,e);}
            }:null,
          ),
        ),
      ],
    ]);
  }));
}

class GlassCourseOverview extends StatefulWidget {
  const GlassCourseOverview({super.key,required this.api,required this.code,required this.openResource,this.userId,this.programme,this.faculty,this.assessments=const [],this.onSignIn});
  final ApiClient api;
  final String code;
  final String? userId,programme,faculty;
  final List<AssessmentComponent> assessments;
  final Future<String?> Function()? onSignIn;
  final void Function(String id,String label) openResource;
  @override State<GlassCourseOverview> createState()=>_GlassCourseOverviewState();
}
class _GlassCourseOverviewState extends State<GlassCourseOverview>{
  late final assessment=AssessmentSnapshot.fetch(widget.api,[widget.code],programme:widget.programme,faculty:widget.faculty);
  late String tab=widget.userId==null?'Materials':'Overview';
  String get scope=>widget.userId??'guest';
  bool get supportsLegacyStudy=>RegExp(r'^[A-Z]{2,5}[0-9]{3}$').hasMatch(widget.code);
  late Future<Map<String,dynamic>?> material=fetch();
  Future<Map<String,dynamic>?> fetch()async{
    final data=unpack(await widget.api.getJson('/materials?q=${Uri.encodeQueryComponent(widget.code)}'));
    final requested=exactCourseCode(widget.code);
    for(final row in records(data['items'])){
      if(requested!=null&&exactCourseCode(row['course_code'])==requested)return row;
    }
    return null;
  }
  void openPdf(Map<String,dynamic> row)=>pushNu(context,NativePdf(api:widget.api,path:'/materials/${row['id']}/pdf',title:'${widget.code} – Course Material'));
  @override Widget build(BuildContext context)=>NuPage(title:widget.code,child:FutureBuilder(
    future:material,builder:(context,result){
      final row=result.data;
      final title='${row?['title']??'Course workspace'}';
      return ListView(padding:const EdgeInsets.fromLTRB(15,8,15,26),children:[
        GlassHero(title:title,subtitle:[widget.code,if(row?['units']!=null)'${row!['units']} units'].join(' · '),
          icon:Icons.menu_book_rounded,compact:true),
        const SizedBox(height:10),
        GlassSegments(labels:const ['Overview','Materials','Summary','Past Qs'],
          selected:const ['Overview','Materials','Summary','Past Qs'].indexOf(tab),
          onSelected:(i)=>setState(()=>tab=const ['Overview','Materials','Summary','Past Qs'][i])),
        const SizedBox(height:7),
        if(result.connectionState==ConnectionState.waiting)const LinearProgressIndicator(),
        if(result.hasError)AsyncError('Course materials could not load.',()=>setState((){material=fetch();})),
        if(tab=='Overview')...[
          GlassRow(icon:Icons.tag_rounded,title:'Course code',subtitle:widget.code,compact:true),
          if(row?['title']!=null)GlassRow(icon:Icons.menu_book_outlined,title:'Course title',subtitle:title,compact:true),
          if(row?['units']!=null)GlassRow(icon:Icons.format_list_numbered_rounded,title:'Units',subtitle:'${row!['units']}',compact:true),
          if(widget.programme?.trim().isNotEmpty==true)GlassRow(icon:Icons.school_outlined,title:'Programme',subtitle:widget.programme,compact:true),
          if(widget.faculty?.trim().isNotEmpty==true)GlassRow(icon:Icons.account_balance_outlined,title:'Faculty',subtitle:widget.faculty,compact:true),
          CourseRevision(api:widget.api,code:widget.code,userId:widget.userId,open:widget.openResource),
          if(widget.assessments.isEmpty)
            FutureBuilder<AssessmentSnapshot>(future:assessment,builder:(context,snapshot){
              if(!snapshot.hasData)return const SizedBox.shrink();
              return AssessmentPreparation(api:widget.api,course:widget.code,signedIn:widget.userId!=null,
                scope:scope,components:snapshot.data!.forCourse(widget.code),onSignIn:widget.onSignIn);
            }),
          if(widget.assessments.isNotEmpty)
            AssessmentPreparation(api:widget.api,course:widget.code,signedIn:widget.userId!=null,
              scope:scope,components:widget.assessments,onSignIn:widget.onSignIn),
          const SizedBox(height:8),GlassAction(label:'View Course Materials',icon:Icons.menu_book_outlined,onPressed:()=>setState(()=>tab='Materials')),
        ]else if(tab=='Materials')...[
          if(row!=null&&int.tryParse('${row['id']}')!=null)...[
            GlassRow(icon:Icons.picture_as_pdf_outlined,title:'Main course material',subtitle:'PDF · open in native reader',
              tone:nuRed,compact:true,onTap:()=>openPdf(row)),
            if(supportsLegacyStudy)GlassRow(icon:Icons.edit_note_rounded,title:'Reading and notes',onTap:()=>pushNu(context,
              NativeStudy(api:widget.api,row:row,userId:widget.userId))),

          ]else if(result.connectionState==ConnectionState.done&&!result.hasError)
            NuPanel(child:Column(children:[
              const Text('There is no matched PDF in the course library yet.'),
              TextButton.icon(onPressed:()async{
                final support=await SupportConfiguration.load(widget.api);
                await support.openWhatsApp('Hello NOUN Update Support, I need the PDF for ${widget.code}. Sent from NOUN Update Mobile App.');
              },icon:const Icon(Icons.support_agent),label:const Text('Request this course on WhatsApp')),
            ])),
        ]else if(tab=='Summary')...[
          if(supportsLegacyStudy)GlassRow(icon:Icons.auto_stories_outlined,title:'Smart Course Summary',subtitle:'Review key concepts by unit',
            onTap:()=>pushNu(context,NativeSummary(api:widget.api,code:widget.code,signedIn:widget.userId!=null,userId:widget.userId))),
          if(!supportsLegacyStudy)
            const NuPanel(child:Text('A Smart Course Summary for this exact variant is not available yet.')),
          GlassRow(icon:Icons.description_outlined,title:'Exam Summary',subtitle:'Open the exam revision catalogue',
            onTap:()=>widget.openResource('exam-summary','Exam Summary')),
        ]else
          GlassRow(icon:Icons.assignment_outlined,title:'Past Questions',onTap:()=>pushNu(context,NativePastQuestions(api:widget.api,course:widget.code))),
      ]);
    }));
}

class AssessmentPreparation extends StatelessWidget {
 const AssessmentPreparation({super.key,required this.api,required this.course,required this.signedIn,
   required this.scope,required this.components,this.onSignIn});
 final ApiClient api;
 final String course,scope;
 final bool signedIn;
 final List<AssessmentComponent> components;
 final Future<String?> Function()? onSignIn;

 @override Widget build(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
  const NuTitle('Assessment preparation'),
  if(components.isEmpty)const NuPanel(child:Text('Assessment classifications are unavailable right now.')),
  for(final component in components)
    GlassRow(
      icon:component.format=='e_exam'?Icons.computer_outlined:
        component.format=='pop'?Icons.edit_note_rounded:Icons.assignment_outlined,
      title:component.label,subtitle:component.statusLabel,compact:true,
      onTap:component.offersPractice?()=>_openPractice(context,component.format):null),
 ]);

 void _openPractice(BuildContext context,String format){
  if(format=='e_exam'){
   pushNu(context,NativeMockSetup(api:api,signedIn:signedIn,initialCourse:course,
     onLogin:()async=>await onSignIn?.call()!=null));
  }else if(format=='pop'){
   pushNu(context,NativePopPractice(api:api,scope:scope,initialCourse:course,onSignIn:onSignIn));
  }
 }
}

class WorkspaceConflictNotice extends StatelessWidget {
 const WorkspaceConflictNotice({super.key,required this.workspace});final StudentWorkspace workspace;
 @override Widget build(BuildContext context)=>ListenableBuilder(listenable:workspace,builder:(context,_){
  if(workspace.conflict==null)return const SizedBox.shrink();
  return NuPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
   const Text('Your workspace changed on another device',style:TextStyle(fontWeight:FontWeight.w800)),
   const Text('Your device copy is safe. Review both copies before synchronising.'),
   TextButton(onPressed:workspace.syncing?null:()=>review(context),child:const Text('Review workspace copies')),
  ]));
 });
 Future<void> review(BuildContext context)async{
  final remote=workspace.conflict;if(remote==null)return;
  String describe(Map details,List courses,List pins)=>[for(final e in details.entries)'${e.key}: ${e.value}','Courses: ${courses.join(', ')}','Pinned tools: ${pins.join(', ')}'].join('\n');
  final choice=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Choose which workspace to keep'),content:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
   const Text('THIS DEVICE',style:TextStyle(fontWeight:FontWeight.w800)),Text(describe(workspace.details,workspace.courses,workspace.pins.toList())),const SizedBox(height:16),
   const Text('YOUR ACCOUNT',style:TextStyle(fontWeight:FontWeight.w800)),Text(describe(remote['details'] as Map? ?? {},remote['courses'] as List? ?? [],remote['pins'] as List? ?? [])),
  ])),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Decide later')),TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Use account copy')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Keep device copy'))]));
  if(choice==null)return;
  if(!identical(remote,workspace.conflict)){if(context.mounted)nuMessage(context,'Your account copy changed. Review it again.');return;}
  try{await workspace.resolveConflict(choice);}catch(e){if(context.mounted)nuMessage(context,e);}
 }
}


class CourseRevision extends StatelessWidget {
  const CourseRevision({super.key,required this.api,required this.code,required this.userId,required this.open});
  final ApiClient api;
  final String code;
  final String? userId;
  final void Function(String,String) open;
  Future<void> _progress(BuildContext context)async{
    final session=api.sessionGeneration;
    try{
      final report=coachPayload(await api.getJson('/study-hub/progress-report'));
      if(!context.mounted||session!=api.sessionGeneration)return;
      final course=records(report['courses']).where((r)=>r['course_code']==code).firstOrNull;
      final n=int.tryParse('${course?['answered']}'), correct=int.tryParse('${course?['correct']}');
      final score=n!=null&&n>0&&correct!=null&&correct>=0&&correct<=n
        ? '$correct of $n correct · ${(100*correct/n).round()}% practice accuracy'
        : 'No recorded practice score for this course yet.';
      await showDialog<void>(context:context,builder:(dialog)=>AlertDialog(title:Text('$code practice'),
        content:Text('$score\n\nThis is a Study Hub record, not an official NOUN result.'),
        actions:[TextButton(onPressed:()=>Navigator.pop(dialog),child:const Text('Close'))]));
    }catch(e){if(context.mounted)nuMessage(context,e);}
  }
  @override
  Widget build(BuildContext context)=>NuPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Text('Revise $code',style:Theme.of(context).textTheme.titleMedium),
    const SizedBox(height:6),
    Wrap(spacing:8,runSpacing:4,children:[
      ActionChip(avatar:const Icon(Icons.event_outlined),label:const Text('Timetable'),onPressed:()=>open('personalized-timetable','Personalised Timetable')),
      ActionChip(avatar:const Icon(Icons.timer_outlined),label:const Text('Focus'),onPressed:()=>pushNu(context,const FocusTimer())),
      ActionChip(label:const Text('Study Hub'),onPressed:()=>open('study-hub','Study Hub')),
      if(userId!=null)...[
        ActionChip(label:const Text('Course path'),onPressed:()=>pushNu(context,StudyCoursePath(api:api,course:code))),
        ActionChip(label:const Text('Flashcards'),onPressed:()=>pushNu(context,WebsiteFlashcards(api:api,course:code))),
        ActionChip(label:const Text('Practice accuracy'),onPressed:()=>_progress(context)),
      ],
    ]),
  ]));
}
