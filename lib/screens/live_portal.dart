import 'storage_data.dart';
import 'wallet_history.dart';
import 'student_search.dart';
import '../core/app_config.dart';
import '../core/app_support.dart';
import '../core/personal_style.dart';
import '../widgets/scholar_card.dart';
import 'style_customizer.dart';
import '../widgets/glass_components.dart';
import '../widgets/glass_dock.dart';
import '../widgets/academic_dashboard.dart';
import '../widgets/mobile_media_gallery.dart';
import '../widgets/news_feed_ad.dart';
import 'community/student_community.dart';
import 'community/community_statuses.dart';
import '../widgets/whatsapp_support.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/api_client.dart';
import '../core/content_links.dart';
import '../core/appearance.dart';
import '../core/study_activity.dart';
import '../core/study_coach_store.dart';
import '../core/archive_catalogue.dart';
import '../core/notification_service.dart';
import '../core/notification_destination.dart';
import '../core/premium_service.dart';
import '../core/profile_photo.dart';
import '../core/published_updates.dart';
import '../core/website_statuses.dart';
import 'profile_photo.dart';
import 'native_mock.dart';
import 'native_exam_summaries.dart';
import 'study_tools_catalogue.dart';
import 'native_past_questions.dart';
import 'native_tma_solver.dart';
import 'personalisation.dart';
import 'profile_cosmetics.dart';
import '../widgets/native_ui.dart';
import '../widgets/published_story.dart';
import '../widgets/skin_art.dart';
import '../widgets/premium_layouts.dart';
import '../widgets/editorial_layouts.dart';
import '../widgets/bold_layouts.dart';
import '../widgets/future_tech_layouts.dart';
import '../core/skin_theme.dart';
import 'native_tools.dart';
import 'native_timetable.dart';
import 'native_student_services.dart';
import 'project_writer.dart';
import 'native_pop_practice.dart';
import '../core/native_routes.dart';
import '../core/green_glass.dart';
import 'native_account.dart';
import 'mobile_account_requests.dart';
import 'synced_study_hub.dart';
import 'semester_learning.dart';
import 'free_lecture_centre.dart';
import 'native_notifications.dart';
import 'native_saved_resources.dart';
import 'appearance_settings.dart';
import 'student_workspace.dart';
import 'published_article.dart';
import 'scholar_study.dart';
import 'basic_reminders.dart';
import 'study_roadmap.dart';
import 'study_today.dart';
import 'premium_papers.dart';
import 'app_guide.dart';
import '../core/feature_help.dart';
import '../widgets/feature_guidance.dart';

export 'published_article.dart' show ArticlePage;

Map<String,dynamic> _data(Map<String,dynamic> v)=>unpack(v);
String _key()=>List.generate(24,(_)=>math.Random.secure().nextInt(256).toRadixString(16).padLeft(2,'0')).join();

class LivePortal extends StatefulWidget {
 const LivePortal({this.apiClient,this.serviceBundle,this.preview=false,this.previewData,this.inviteOnOpen=false,super.key});
 final bool preview,inviteOnOpen;
 final Map<String,dynamic>? previewData;
 final ApiClient? apiClient;final AssetBundle? serviceBundle;
 @override State<LivePortal> createState()=>_LivePortalState();
}
class _LivePortalState extends State<LivePortal> with WidgetsBindingObserver {
 late final ApiClient api;
 late final ProfilePhoto photos;
 final _scaffoldKey=GlobalKey<ScaffoldState>();
 bool photoAvailable=false;
 bool _balanceVisible=true;
 int _walletFilter=0;
 final _walletUpdates=ValueNotifier<int>(0);
 StudentWorkspace workspace=StudentWorkspace('guest');
 int _workspaceLoad=0;
 TimetableSnapshot? timetable;
 Object? timetableError;
 bool timetableLoading=false;
 int _timetableLoad=0;
 Future<void> _workspace(String scope,{Map<String,dynamic>? bootstrapRemote})async{final request=++_workspaceLoad,generation=api.sessionGeneration;final next=StudentWorkspace(scope,api:api);await next.load(bootstrapRemote:bootstrapRemote);if(mounted&&request==_workspaceLoad&&generation==api.sessionGeneration){setState((){
  if(workspace.scope!=next.scope){timetable=null;timetableError=null;timetableLoading=false;}
  workspace=next;
 });await _refreshTimetable();}}
 Future<void> _courses()=>_push(MyCoursesPage(workspace:workspace,onSignIn:()async=>await _signInForStudy()?workspace.scope:null,openResource:(id,label)=>_service({'id':id,'label':label})),introduction:guideForService('my-courses')).then((_) async {if(mounted){setState((){});await _refreshTimetable();}});
 void _setup()=>_push(StudentSetup(workspace:workspace)).then((_) {if(mounted)setState((){});});
 void _courseHub(String code)=>_push(GlassCourseOverview(api:api,code:code,userId:profile?['id']?.toString(),
  programme:workspace.details['Programme'],faculty:workspace.details['Faculty'],
  onSignIn:()async=>await _signInForStudy()?workspace.scope:null,
  openResource:(id,label)=>_service({'id':id,'label':label,'course':code})));
 void _saved()=>_push(NativeSavedResourcesPage(api:api,userId:profile?['id']?.toString(),onOpen:_openBookmark));
 void _openBookmark(Map<String,dynamic> item){
  final code='${item['course_code']??''}'.replaceAll(' ','').toUpperCase();
  if(RegExp(r'^[A-Z]{2,5}[0-9]{3}$').hasMatch(code)){
   final type=item['resource_type'];
   if(type=='course_hub'){_courseHub(code);return;}
   if(type=='course_summary'){_push(NativeSummary(api:api,code:code,signedIn:profile!=null,userId:profile?['id']?.toString(),onSignIn:_signInForStudy));return;}
   if(type=='course_material'){_push(SavedMaterialPage(api:api,code:code,userId:profile?['id']?.toString()));return;}
  }
  final route='${item['route']??''}'.trim();if(route.isNotEmpty)_service({'id':route.replaceFirst(RegExp(r'^/'),''),'label':'${item['title']??'Saved resource'}'});
 }
 Widget _row(String title,String subtitle,IconData icon,VoidCallback tap)=>ListTile(leading:Icon(icon,color:Theme.of(context).colorScheme.primary),title:Text(title),subtitle:Text(subtitle),trailing:const Icon(Icons.chevron_right),onTap:tap);

 List<Map<String,dynamic>> services=[];
 Map<String,dynamic>? profile,wallet;
 bool _offline=false;
 int _networkEvent=0;
 Widget get _networkNotice=>Material(color:Theme.of(context).colorScheme.secondaryContainer,
   child:Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:6),
    child:Semantics(liveRegion:true,child:Text('Offline · open saved resources. Pending study activity will retry on reconnect.'))));
 int tab=0;bool busy=false,_fundDialogOpen=false;String search='';
 String? accountError,pendingReference;
 late Future<Map<String,dynamic>> feed=_feed();
 late Future<Map<String,dynamic>> _dashboardCalendar=_loadDashboardCalendar();
 late final PublishedUpdates _published;
 Future<List<WebsiteStatus>>? _statusFeed;
 int _dashboardQuoteRefresh=0;
 int _studyRevision=0;
 Future<void> _refreshStatusUpdates({bool rebuild=true}) async {
  if(widget.preview)return;
  final next=api.getWebsiteStatuses();
  // Attach a handler even while Home is offscreen.
  final settled=next.then<void>((_) {},onError:(Object _,StackTrace __) {});
  if(rebuild){setState((){_statusFeed=next;});}
  else {_statusFeed=next;}
  await settled;
 }
 Widget _statusUpdates()=>GlassRow(icon:Icons.donut_large_rounded,title:'Status Views',
  subtitle:'Community groups and NOUN Update',onTap:_openStatusViews);
 Timer? _notificationPoll;
 StreamSubscription<List<ConnectivityResult>>? _coachConnection;
 bool _inboxOpen=false;
 PostSource? _updatesSource;
 final amount=TextEditingController(text:'1000');
 @override void initState(){
  super.initState();
  api=widget.apiClient??ApiClient(saveData:()=>Appearance.instance.dataSaver);
  photos=ProfilePhoto(api);
  WidgetsBinding.instance.addObserver(this);
  if(widget.preview){
   workspace=StudentWorkspace('skin-preview',api:api);
   final sample=widget.previewData;
   if(sample!=null){
    workspace.details=Map<String,String>.from(sample['details'] as Map? ?? {});
    workspace.courses=List<String>.from(sample['courses'] as List? ?? []);
    profile=sample['profile'] as Map<String,dynamic>?;
    wallet=sample['wallet'] as Map<String,dynamic>?;
    final academic=sample['timetable'];
    final exam=sample['next_exam'];
    if(academic is Map)timetable=TimetableSnapshot.fromJson(Map<String,dynamic>.from(academic));
    else if(exam is Map)timetable=TimetableSnapshot(currentPeriod:'sample',sourcePeriod:'sample',periodMismatch:false,items:[],missingCourses:[],nextExam:TimetableEntry.fromJson(Map<String,dynamic>.from(exam)));
   }
  }
  _published=PublishedUpdates(api:api,userId:profile?['id']?.toString());
  unawaited(_published.refresh(widget.preview?PublishedUpdates.homeSources:PostSource.values));
  _loadServices();
  if(!widget.preview){
   if(widget.apiClient==null){
    final coach=StudyCoachStore.of(api);
    unawaited(coach.sync());
    final initial=_networkEvent;
    unawaited(api.networkUnavailable().then((offline){
      if(mounted&&initial==_networkEvent&&_offline!=offline)setState(()=>_offline=offline);
    }));
    _coachConnection=Connectivity().onConnectivityChanged.listen((connection){
     if(!mounted)return;
     _networkEvent++;
     final offline=!connection.any((value)=>value!=ConnectivityResult.none);
     final reconnect=_offline&&!offline;
     if(offline!=_offline)setState(()=>_offline=offline);
     if(!offline)unawaited(coach.sync());
     if(reconnect){unawaited(NotificationService.retryPushConfiguration());unawaited(_loadAccount());if(!Appearance.instance.dataSaver)unawaited(_refreshStatusUpdates());}
    },onError:(Object _){});
   }
   unawaited(_refreshStatusUpdates(rebuild:false));
   _workspace('guest');
   unawaited(api.hasSession().then((signedIn) async {
    if(!signedIn && mounted)await NotificationService.activateReminders('guest');
   }));
   _loadAccount();
   _startNotificationPoll();
   NotificationService.inboxUpdates.addListener(_refreshNotifications);
   NotificationService.inboxOpens.addListener(_handleNotificationTap);
   WidgetsBinding.instance.addPostFrameCallback((_)async{
    if(!mounted||_handleNotificationTap())return;
    if(widget.inviteOnOpen&&!await api.hasSession()&&mounted&&!_inboxOpen)await _login();
   });
  }
 }
 void _startNotificationPoll(){
  _notificationPoll?.cancel();
  final lifecycle=WidgetsBinding.instance.lifecycleState;
  if(lifecycle!=null&&lifecycle!=AppLifecycleState.resumed)return;
  _notificationPoll=Timer.periodic(const Duration(minutes:1),(_){
   if(!widget.preview)unawaited(_refreshSemester());
   if (Appearance.instance.dataSaver && !_inboxOpen) return;
   unawaited(_published.refresh(_inboxOpen?PostSource.values:PublishedUpdates.homeSources));
  });
 }
 bool _checkingSemester=false;
 Future<void> _refreshSemester()async{
   if(_checkingSemester||widget.preview)return;
   _checkingSemester=true;
   final active=workspace;
   try{
     if(await active.refreshSemester()&&mounted&&identical(active,workspace)){
       setState((){_studyRevision++;});
       await _refreshTimetable();
     }
   }finally{_checkingSemester=false;}
 }
 void _refreshNotifications()=>unawaited(_published.refresh());
 bool _handleNotificationTap(){
  if(!mounted)return false;
  final destination=NotificationService.takeDestination();
  if(destination==null)return false;
  unawaited(_openPushDestination(destination));
  return true;
 }
 Future<void> _openPushDestination(NotificationDestination destination)async{
  switch(destination.page){
   case NotificationPage.inbox:
    await _openNotifications();
   case NotificationPage.article:
    try{
     final source=destination.source;
     final article=unpack(await api.getJson('/posts/$source/${destination.articleId}'));
     if(!mounted)return;
     _openArticle({...article,'category':source});
    }catch(_){
     if(mounted)await _openNotifications();
    }
   case NotificationPage.calendar:
    _service({'id':'calendar','label':'Academic Calendar'});
   case NotificationPage.timetable:
    _service({'id':'personalized-timetable','label':'Personalised Timetable'});
   case NotificationPage.tmaArchive:
    _service({'id':'tma-archive','label':'TMA Archive'});
   case NotificationPage.reminders:
    _openReminders();
   case NotificationPage.studyHub:
    _service({'id':'study-hub','label':'Study Hub'});
  }
 }
 @override void dispose(){
  WidgetsBinding.instance.removeObserver(this);
  unawaited(_coachConnection?.cancel());
  _notificationPoll?.cancel();
  NotificationService.inboxUpdates.removeListener(_refreshNotifications);
  NotificationService.inboxOpens.removeListener(_handleNotificationTap);
  _published.dispose();
  amount.dispose();_walletUpdates.dispose();photos.dispose();super.dispose();
 }
 @override void didChangeAppLifecycleState(AppLifecycleState state){
  if(widget.preview)return;
  if(state==AppLifecycleState.resumed){
   unawaited(NotificationService.retryPushConfiguration());
   if(widget.apiClient==null)unawaited(StudyCoachStore.of(api).sync());
   _startNotificationPoll();
   unawaited(_refreshSemester());
   _refreshNotifications();
   unawaited(_refreshStatusUpdates());
   setState((){_dashboardQuoteRefresh++;_studyRevision++;});
   if(pendingReference!=null)unawaited(_recheck(quiet:true));
   else if(profile!=null)_loadAccount();
  }else{
   _notificationPoll?.cancel();
  }
 }
 Future<Map<String,dynamic>> _feed()=>api.getJson('/posts/news').then(unpack);
 Future<Map<String,dynamic>> _loadDashboardCalendar(){
  final sample=widget.previewData?['calendar'];
  if(sample is Map)return Future.value(Map<String,dynamic>.from(sample));
  final request=api.getJson('/calendar').then(unpack);
  // The calendar can finish after navigating away from Home.
  unawaited(request.then<void>((_) {},onError:(Object _,StackTrace __) {}));
  return request;
 }
 Future<void> _refreshTimetable()async{
  if(widget.preview)return;
  final request=++_timetableLoad,targetWorkspace=workspace;
  if(workspace.courses.isEmpty){if(mounted)setState((){timetable=null;timetableError=null;timetableLoading=false;});return;}
  if(mounted)setState(()=>timetableLoading=true);
  try{final value=await TimetableSnapshot.fetch(api,List<String>.from(targetWorkspace.courses),faculty:targetWorkspace.details['Faculty'],programme:targetWorkspace.details['Programme']);if(mounted&&request==_timetableLoad&&identical(workspace,targetWorkspace))setState((){timetable=value;timetableError=null;});}
  catch(e){if(mounted&&request==_timetableLoad&&identical(workspace,targetWorkspace))setState(()=>timetableError=e);}
  finally{if(mounted&&request==_timetableLoad&&identical(workspace,targetWorkspace))setState(()=>timetableLoading=false);}
 }
 String get _nextExamSubtitle{
  if(workspace.courses.isEmpty)return 'Add your registered courses to generate your personalised exam timetable.';
  if(timetableLoading&&timetable==null)return 'Checking the imported timetable for your registered courses…';
  if(timetableError!=null&&timetable==null)return 'Timetable data is temporarily unavailable. Tap to retry.';
  if(timetable?.periodMismatch==true)return 'Imported timetable period differs from the current semester. Tap to verify before relying on it.';
  return timetable?.nextExamSummary??'Open your personalised timetable to verify your next examination.';
 }
 Future<void> _loadServices()async{
  final rows=records(jsonDecode(await (widget.serviceBundle??rootBundle).loadString('assets/data/services.json')));
  List<Map<String,dynamic>> appDirectory(List<Map<String,dynamic>> entries) =>
      studentDirectory(entries,play:AppConfig.playStoreEdition);
  if(mounted)setState(()=>services=appDirectory(rows));
  try{final d=unpack(await api.getJson('/services'));if(mounted)setState(()=>services=appDirectory([...records(d['items']),...rows]));}catch(_){/* Retain bundled directory. */}
 }
 Future<void> _loadAccount()async{if(widget.preview)return;final generation=api.sessionGeneration;try{
  if(!await api.hasSession())return;
  final b=unpack(await api.getJson('/app/bootstrap'));if(!mounted||generation!=api.sessionGeneration)return;final p=b['profile']==null?null:Map<String,dynamic>.from(b['profile'] as Map);
  final rawWorkspace=b['workspace'];
  final bootstrapWorkspace=rawWorkspace is Map?Map<String,dynamic>.from(rawWorkspace):null;
  final flags=b['feature_flags'] as Map?;
  final prefs=await SharedPreferences.getInstance();
  if(!mounted||generation!=api.sessionGeneration)return;
  if(b['offline']!=true)unawaited(photos.sync(p?['id']?.toString(),p?['photo_revision'] as String?));
  if(mounted&&generation==api.sessionGeneration){setState((){profile=p;wallet=b['wallet']==null?null:Map<String,dynamic>.from(b['wallet'] as Map);pendingReference=p==null?null:prefs.getString('nu_pending_${p['id']}');accountError=b['wallet_warning'] as String?;photoAvailable=flags?['profile_photo']==true;});_published.setUser(p?['id']?.toString());_walletUpdates.value++;}
  if(p!=null){
   final scope='${p['id']}';
   unawaited(NotificationService.activateReminders(scope));
   if(b['offline']!=true)unawaited(PremiumService.instance.refresh(api,scope));
   if(!mounted||generation!=api.sessionGeneration)return;
   if(workspace.scope!=scope){await _workspace(scope,bootstrapRemote:bootstrapWorkspace);}else{await workspace.load(bootstrapRemote:bootstrapWorkspace);await _refreshTimetable();}
  }
 }catch(e){
  if(!mounted)return;
  final currentGeneration=api.sessionGeneration;
  final hasSession=await api.hasSession();
  if(!mounted||currentGeneration!=api.sessionGeneration||(generation!=currentGeneration&&hasSession))return;
  if(e is ApiException&&e.statusCode==401&&e.code=='LOGIN_REQUIRED'){
   if(hasSession)await api.clearSession();PremiumService.instance.clear();
   unawaited(photos.sync(null,null));
   if(mounted)setState((){profile=null;wallet=null;photoAvailable=false;pendingReference=null;accountError=studentMessage(e);});
   if(mounted){_published.setUser(null);_walletUpdates.value++;}
   await _workspace('guest');
  }else{setState(()=>accountError=studentMessage(e));}
 }finally{
  // Renewal can expire the session while optional personalisation is loading.
  final currentGeneration=api.sessionGeneration;
  final stillSignedIn=await api.hasSession();
  if(mounted&&currentGeneration==api.sessionGeneration&&!stillSignedIn&&(profile!=null||PremiumService.instance.accountId!=null)){
   PremiumService.instance.clear();
   unawaited(photos.sync(null,null));
   setState((){profile=null;wallet=null;photoAvailable=false;pendingReference=null;accountError='Your session has expired. Please sign in again.';});
   _published.setUser(null);
   _walletUpdates.value++;
   await _workspace('guest');
  }
 }}
 Future<void> _run(Future<void> Function() action)async{if(busy)return;setState(()=>busy=true);try{await action();}catch(e){if(mounted)nuMessage(context,e);}finally{if(mounted)setState(()=>busy=false);}}
 Future<void> _login()async{if(!mounted)return;final ok=await _push<bool>(NativeAuth(api));if(ok==true)await _loadAccount();}
 Future<bool> _signInForStudy()async{
  if(!mounted)return false;
  if(await api.hasSession()){
   if(!mounted)return false;
   if(profile!=null)return true;
   await _loadAccount();
   if(!mounted)return false;
   if(profile!=null)return true;
   if(await api.hasSession()){
    if(mounted)nuMessage(context,accountError??'Your account details could not load. Please try again.');
    return false;
   }
  }
  if(!mounted)return false;
  final ok=await _push<bool>(NativeAuth(api));
  if(!mounted||ok!=true)return false;
  await _loadAccount();
  return mounted&&profile!=null;
 }
 Future<void> _fund(int naira,String provider) async {
  final account=profile?['id'];
  if(account==null)return;
  final generation=api.sessionGeneration;
  final prefs=await SharedPreferences.getInstance();final slot='nu_fund_$account';
  String key=prefs.getString('${slot}_key')??_key();
  final oldAmount=prefs.getInt('${slot}_amount');
  if(oldAmount!=naira||prefs.getString('${slot}_provider')!=provider)key=_key();
  await prefs.setString('${slot}_key',key);await prefs.setInt('${slot}_amount',naira);
  await prefs.setString('${slot}_provider',provider);
  final d=_data(await api.postJson('/wallet/fund',{'amount_kobo':naira*100,'provider':provider},idempotencyKey:key));
  final ref=d['reference'] as String;
  await prefs.setString('nu_pending_$account',ref);
  if(!mounted||generation!=api.sessionGeneration)return;
  if(mounted){setState(()=>pendingReference=ref);_walletUpdates.value++;}
  final checkout=contentLink(d['authorization_url']);
  if(checkout!=null&&checkout.scheme=='https'){
    if(!await openContentLink(checkout)&&mounted)nuMessage(context,'Checkout could not open. Recheck the same payment.');
  }else{
    await _recheck();
  }
 }
 Future<void> _recheck({bool quiet=false}) async {
  final ref=pendingReference,account=profile?['id'];
  if(ref==null||account==null)return;
  final generation=api.sessionGeneration;
  try {
    final d=_data(await api.postJson('/wallet/fund/$ref/verify',{}));
    if(!mounted||generation!=api.sessionGeneration)return;
    final status=d['status'];
    if(['credited','failed','expired','cancelled'].contains(status)){
      final prefs=await SharedPreferences.getInstance();
      final slot='nu_fund_$account';
      await prefs.remove('nu_pending_$account');
      await prefs.remove('${slot}_key');await prefs.remove('${slot}_amount');await prefs.remove('${slot}_provider');
      if(mounted&&generation==api.sessionGeneration){
        setState(()=>pendingReference=null);
        _walletUpdates.value++;
        nuMessage(context,status=='credited'?'Payment confirmed.':'The provider reports this payment as $status.');
      }
    }else if(!quiet){
      final checkout=contentLink(d['authorization_url']);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:const Text('Payment is awaiting confirmation.'),
       action:checkout?.scheme=='https'?SnackBarAction(label:'Resume checkout',onPressed:()=>openContentLink(checkout!)):null));
    }
    await _loadAccount();
  }catch(error){
    if(!quiet)rethrow;
  }
 }
 void _service(Map<String,dynamic> s){
  final id=canonicalService('${s['id']}');
  if(!availableService(id,play:AppConfig.playStoreEdition)){
    nuMessage(context,'This tool is unavailable in this edition. Try Search for related resources.');
    return;
  }
  final title=serviceLabel('${s['id']}','${s['label']}');
  if(id=='support'||id=='help-support'){_openSupport();return;}
  final route=studentRoute(id),uid=profile?['id']?.toString();
  switch(route){
   case StudentRoute.home: setState(()=>tab=0);return;
   case StudentRoute.account: setState(()=>tab=4);return;
   case StudentRoute.tools: setState((){tab=2;search='';});return;
   case StudentRoute.wallet: _openWallet();return;
   case StudentRoute.courses: _courses();return;
   case StudentRoute.examSummary when AppConfig.playStoreEdition:
    unawaited(_openPurchasedSummaries());return;
   case StudentRoute.feed:
    _showUpdates(PostSource.values.where((source)=>source.name==(id=='career-hub'?'career':id)).firstOrNull);
    return;
   default: break;
  }
  final upcoming=route==StudentRoute.studyHub?dashboardUpcomingExams(timetable,DateTime.now()).firstOrNull:null;
  final page=switch(route){
   StudentRoute.lectures=>FreeLectureCentre(api:api,initialCourse:s['course']?.toString(),currentCourses:workspace.currentCourses??const <String>[]),
   StudentRoute.voiceReader=>MaterialLibrary(api:api,userId:uid,voiceReader:true),
   StudentRoute.growth=>SemesterGrowthPage(workspace:workspace),
   StudentRoute.materials=>MaterialLibrary(api:api,userId:uid),
   StudentRoute.studyHub=>SemesterLearningScreen(api:api,onSignIn:_signInForStudy,onCourses:_courses,refreshCourses:_syncCourseSelection,currentCourses:()=>workspace.currentCourses,currentSemester:()=>workspace.period?.sessionKey,
    legacyBuilder:(codes,term)=>SyncedStudyHub(api:api,signedIn:profile!=null,onSignIn:_signInForStudy,
    courses:codes,semester:term,onCourses:_courses,onFreeTools:()=>_push(_dailyStudyTools()),
    nextExam:upcoming,onExamPractice:upcoming==null||!const {'pop','e_exam'}.contains(upcoming.format)?null:()=>
      _service({'id':upcoming.format=='pop'?'pop-practice':'mock',
        'label':upcoming.format=='pop'?'POP Exam Practice':'Mock e-Exam',
        'course':upcoming.registeredCourseCode??upcoming.courseCode}))),
   StudentRoute.courseSummary=>MaterialLibrary(api:api,userId:uid,summaries:true,onSignIn:_signInForStudy),
   StudentRoute.examSummary=>ExamShop(api:api,signedIn:profile!=null,onSignIn:_signInForStudy,onWallet:(){
     if(!_glass)Navigator.pop(context);
     _openWallet();
   }),
   StudentRoute.timetable=>NativeTimetable(api:api,scope:workspace.scope,faculty:workspace.details['Faculty'],programme:workspace.details['Programme'],matric:profile?['matric_number'] as String?,courses:List<String>.from(workspace.courses),onManageCourses:(){Navigator.of(context).pop();_courses();}),
   StudentRoute.calendar=>NativeCalendar(api),StudentRoute.fees=>NativeFees(api),
   StudentRoute.pastQuestions=>NativePastQuestions(api:api,courses:List<String>.from(workspace.courses)),
   StudentRoute.tmaArchive=>NativePastQuestions(api:api,kind:ArchiveKind.tma,
    courses:List<String>.from(workspace.courses),onSolver:(code)=>_push(_tmaSolver(code))),
   StudentRoute.tmaSolver=>_tmaSolver(),
   StudentRoute.community=>_communityPage(),

   StudentRoute.mock=>NativeMockSetup(api:api,signedIn:profile!=null,onLogin:_signInForStudy,onWallet:_openWallet,initialCourse:s['course'] as String?),
   StudentRoute.popPractice=>NativePopPractice(api:api,scope:workspace.scope,courses:workspace.courses,
     initialCourse:s['course'] as String?,
     onMock:(code)=>_service({'id':'mock','label':'Mock E-Exam','course':code}),
     onSignIn:() async => await _signInForStudy() ? workspace.scope : null),
   StudentRoute.cgpa=>const NativeCgpa(),StudentRoute.premium=>PremiumPage(api:api,onSignIn:_signInForStudy,onWalletChanged:_loadAccount),
   StudentRoute.projectWriter=>AppConfig.playStoreEdition ? NativeUnavailable(title) : ProjectWriter(api:api),
   StudentRoute.info=>NativeInformation(api:api,id:id,title:title),
   _=>NativeUnavailable(title),
  };
  final guide=AppConfig.playStoreEdition && const {'premium','mock','tma-solver','exam-summary','course-summary','wallet'}.contains(id)
      ? null : guideForService(id);
  final destination=guide==null?page:FeatureHelpScope(guide:guide,child:page);
  _push(destination).then((_)async{if(!mounted)return;setState(()=>_studyRevision++);await _loadAccount();await _refreshTimetable();});
 }
 Widget _dailyStudyTools()=>NativeStudyHub(scope:workspace.scope,courses:List<String>.of(workspace.courses),
    openCourse:_openStudyCourse,
    onCourseMock:(course)=>_service({'id':'mock','label':'Mock Examination','course':course}),
    onCoursePop:(course)=>_service({'id':'pop-practice','label':popTitle,'course':course}),onMaterials:()=>_service({'id':'courses','label':'Course Materials'}),
    onCourses:_courses,onSaved:_saved,onFocus:()=>_push(const FocusTimer()),
    onNews:()=>_push(NuPage(title:'NOUN News and Updates',child:_publishedFeed())),
    onTips:()=>_push(NuPage(title:'Study Tips',child:ListView(padding:const EdgeInsets.all(14),children:[
      GlassRow(icon:Icons.computer_outlined,title:'Practise e-Exam timing',subtitle:'Try a timed mock, then review the questions you missed.',
        onTap:()=>_service({'id':'mock','label':'Mock E-Exam'})),
      GlassRow(icon:Icons.edit_note_rounded,title:'Prepare for POP',subtitle:'Write full answers by hand, then compare them with published guidance.',
        onTap:()=>_service({'id':'pop-practice','label':popTitle})),
    ]))),
    onPop:()=>_service({'id':'pop-practice','label':popTitle}));
 NativeTmaSolver _tmaSolver([String code=''])=>NativeTmaSolver(
  api:api,signedIn:profile!=null,course:code,onSignIn:_signInForStudy,
  onAnswer:()=>unawaited(_loadAccount()),
  onWallet:(){_openWallet();unawaited(_loadAccount());},
 );
 Widget _grid(List<Map<String,dynamic>> entries,{bool compact=false})=>LayoutBuilder(builder:(context,box){
  final scale=MediaQuery.textScalerOf(context).scale(14)/14;
  final columns=compact?(_glass?(scale>=1.35?2:3):box.maxWidth>=350&&scale<1.3?5:4):(box.maxWidth>=330&&scale<1.3?3:2);
  return GridView.builder(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),itemCount:entries.length,
   gridDelegate:SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount:columns,crossAxisSpacing:compact?8:10,mainAxisSpacing:_glass&&compact?8:12,mainAxisExtent:(compact?(_glass?(box.maxWidth*.256).clamp(77.0,106.0):100):154)+math.max(0,scale-1)*78),
   itemBuilder:(c,i){final s=entries[i],id='${s['id']}';
    if(_glass&&compact){
      final tone=switch(id){
        'mock'=>const Color(0xff733ac5),
        'courses'=>const Color(0xff11863a),
        'past-questions'=>const Color(0xffbb5510),
        'project-seminar'=>const Color(0xffb77407),
        'calendar'=>const Color(0xff9037be),
        'exam-summary'=>const Color(0xff2261b8),
        'personalized-timetable'=>const Color(0xffbf285c),
        'study-hub'=>const Color(0xff007d6b),
        _=>const Color(0xff0b6b46),
      };
      final icon=switch(id){
        'mock'=>Icons.laptop_mac_rounded,'past-questions'=>Icons.article_rounded,'exam-summary'=>Icons.layers_rounded,
        'personalized-timetable'||'calendar'=>Icons.calendar_month_rounded,'study-hub'=>Icons.school_rounded,
        'project-seminar'=>Icons.border_color_rounded,_=>serviceIcon(id),
      };
      return GlassSurface(radius:12,onTap:()=>_service(s),
        padding:const EdgeInsets.all(5),
        child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
          GlassFeatureIcon(icon,tone),const SizedBox(height:4),
          Text(switch(id){'personalized-timetable'=>'Timetable','mock'=>'Mock E-Exam',
            'exam-summary'=>'Exam Summaries',_=>serviceLabel(id,'${s['label']}')},
            textAlign:TextAlign.center,maxLines:3,overflow:TextOverflow.ellipsis,
            style:TextStyle(color:nuInk(c),fontSize:12,fontWeight:FontWeight.w800,height:1.11)),
        ]));
    }
    return Material(color:compact?Colors.transparent:Color.lerp(Theme.of(context).colorScheme.surface,serviceColour(id),nuIsDark(context)?0.13:0.055),borderRadius:BorderRadius.circular(16),child:InkWell(borderRadius:BorderRadius.circular(16),onTap:()=>_service(s),child:Padding(padding:EdgeInsets.all(compact?2:8),child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[GlossIcon(serviceIcon(id),color:serviceColour(id),size:compact?46:50),const SizedBox(height:10),Text(compact&&id=='personalized-timetable'?'Timetable':serviceLabel(id,'${s['label']}'),textAlign:TextAlign.center,maxLines:3,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:compact?9:12,fontWeight:FontWeight.w800,color:nuInk(context),height:1.15)),if(!compact)...[const SizedBox(height:5),Text(serviceCaption(id),textAlign:TextAlign.center,maxLines:3,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:10,height:1.25))]]))));});
 });
 String get _greeting=>'${DateTime.now().hour<12?'Good morning':DateTime.now().hour<18?'Good afternoon':'Good evening'}${(workspace.details['Name']??profile?['name']??'').toString().isEmpty?'':', ${workspace.details['Name']??profile?['name']}'}';
 String get _editorialGreeting{final name='${workspace.details['Name']??profile?['name']??''}'.trim().split(RegExp(r'\s+')).first;return '${DateTime.now().hour<12?'Good morning':DateTime.now().hour<18?'Good afternoon':'Good evening'}${name.isEmpty?'':', $name'}';}
 String get _meta=>[workspace.details['Programme'],workspace.details['Level'],workspace.details['Semester']].whereType<String>().where((v)=>v.isNotEmpty).join(' · ');
 String get _studentMeta=>[
   profile?['matric_number'] as String?,workspace.details['Programme'],
 ].whereType<String>().where((v)=>v.trim().isNotEmpty).join(' · ');
 String get _studentName=>'${profile?['name']??workspace.details['Name']??'Student'}';
 void _managePhoto(){
  if(profile==null)return;
  if(photoAvailable){_push(ProfilePhotoPage(photos:photos,name:_studentName));}
  else{_editGlassProfile();}
 }
 void _editGlassProfile()=>_push(EditStudentProfile(name:_studentName,photos:photos,
   onEditDetails:_setup,photoEnabled:photoAvailable));
 Widget _glassDrawer()=>Drawer(
  backgroundColor:Theme.of(context).colorScheme.surface,
  child:SafeArea(child:ListView(padding:const EdgeInsets.all(13),children:[
   GlassSurface(highlight:true,padding:const EdgeInsets.all(13),child:Row(children:[
    if(profile==null)const BrandLogo(size:54)else AccountPhoto(photos:photos,name:_studentName,size:54,
      onTap:(){Navigator.pop(context);_managePhoto();}),
    const SizedBox(width:10),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
     Text(profile==null?'NOUN Update':_studentName,style:const TextStyle(fontWeight:FontWeight.w800,fontSize:16)),
     if(_studentMeta.isNotEmpty)Text(_studentMeta,style:TextStyle(color:nuMuted(context),fontSize:12)),
    ])),
   ])),
   const SizedBox(height:10),
   for(final row in [
    (Icons.help_outline_rounded,'App guide',_openAppGuide),
    (Icons.grid_view_rounded,'All tools',()=>setState((){tab=2;search='';})),
    (Icons.person_outline,'My Account',()=>setState(()=>tab=4)),
    (Icons.menu_book_outlined,'My Courses',_courses),
    (Icons.account_balance_wallet_outlined,'Wallet & transactions',_openWallet),
    (Icons.campaign_outlined,'NOUN News and Updates',()=>_service({'id':'news','label':'News'})),
    (Icons.groups_outlined,'Student Community',()=>_dashboardAction('community')),
    (Icons.upcoming_outlined,'Coming Soon',()=>_dashboardAction('coming-soon')),
    (Icons.tune_rounded,'App Settings',()=>_push(AppearanceSettings(api:api),introduction:guideForService('settings'))),
   ])GlassRow(icon:row.$1,title:row.$2,compact:true,onTap:(){Navigator.pop(context);row.$3();}),
   if(profile==null)GlassAction(label:'Sign in',onPressed:(){Navigator.pop(context);_login();}),
  ])));
 bool get _tech=>SkinTokens.of(context).skin==AppSkin.futureTech;
 bool get _bold=>SkinTokens.of(context).skin==AppSkin.boldPremium;
 int get _visibleTab=>tab==5&&!_bold?4:tab;
 bool get _glass=>GreenGlass.of(context)!=null;
 Future<void> _openPurchasedSummaries()async{
  if(await _signInForStudy()&&mounted)await _push(OrdersPage(api:api));
 }
 Future<void> _openWallet() async {
  if((!AppConfig.playStoreEdition&&!await _firstUse('wallet'))||!mounted)return;
  if(profile!=null&&!widget.preview)unawaited(_refreshWallet());
  if(_glass){await _push(NuPage(title:'Wallet & Transactions',actions:[IconButton(onPressed:_refreshWallet,tooltip:'Refresh wallet',icon:const Icon(Icons.refresh))],child:_glassWallet()));}
  else{setState(()=>tab=_bold?5:4);}
 }
 bool _walletRefreshing=false;
 Future<void> _refreshWallet()async{
   final account=profile?['id']?.toString();
   if(_walletRefreshing||account==null||widget.preview)return;
   _walletRefreshing=true;
   final generation=api.sessionGeneration;
   try{
     final fresh=unpack(await api.getJson('/wallet'));
     if(!mounted||generation!=api.sessionGeneration||profile?['id']?.toString()!=account)return;
     if(fresh['balance_kobo']==null)throw const ApiException('Wallet could not refresh.');
     final previous=wallet;
     setState((){
       wallet={...fresh,if(fresh['transactions'] is! List && previous?['transactions'] is List)'transactions':previous!['transactions']};
       _walletFilter=0;accountError=fresh['history_warning'] as String?;
     });
   }catch(e){if(mounted&&generation==api.sessionGeneration&&profile?['id']?.toString()==account)setState(()=>accountError=studentMessage(e));}
   finally{_walletRefreshing=false;if(mounted)_walletUpdates.value++;}
 }
 String get _walletLabel=>wallet==null?'—':(_bold||_tech)?editorialMoney(wallet!['balance_kobo']):naira(wallet!['balance_kobo']);
 List<Map<String,dynamic>> get _quickServices=>[for(final id in (SkinTokens.of(context).skin==AppSkin.elegantEditorial?['past-questions','courses','personalized-timetable','exam-summary']:_bold?['fees','past-questions','mock','exam-summary']:['fees','calendar','courses','exam-summary']))...services.where((s)=>s['id']==id).take(1)];
 List<Map<String,dynamic>> get _studyServices=>services.where((s)=>['courses','course-summary','exam-summary','past-questions','tma-archive','mock','study-hub','lecture-centre','smart-voice-reader','growth-analytics','pop-practice','exam-practice.html'].contains(s['id'])).toList();

 Widget _glassWallet()=>ListenableBuilder(listenable:_walletUpdates,builder:(context,_){
   final scheme=Theme.of(context).colorScheme;
   final history=records(wallet?['transactions']);
   final balance=num.tryParse('${wallet?['balance_kobo']??''}');
   Widget balanceCard(String title)=>GlassHero(title:title,
     subtitle:profile==null?'Sign in to see your central wallet.':'Available wallet balance',
     artwork:wallet==null?const Icon(Icons.account_balance_wallet_rounded,color:Color(0xffffd346),size:43):const SizedBox(),
     compact:true);
   String type(Map row)=>'${row['type']??''}'.toLowerCase();
   bool payment(Map row)=>type(row)=='debit'||'${row['service']??''}'.contains('fund');
   final items=history.where((item)=>_walletFilter==0||(_walletFilter==1?type(item)=='credit':
     _walletFilter==2?type(item)=='debit':payment(item))).toList();
   return ListView(padding:const EdgeInsets.fromLTRB(14,8,14,26),children:[
    Stack(children:[
     if(balance!=null&&_balanceVisible)
       TweenAnimationBuilder<double>(
         tween:Tween(end:balance.toDouble()),
         duration:MediaQuery.disableAnimationsOf(context)?Duration.zero:const Duration(milliseconds:210),
         builder:(context,value,_)=>balanceCard(naira(value.round())),
       )
     else balanceCard(wallet==null?'Balance unavailable':'••••••'),
     if(wallet!=null)Positioned(top:12,right:11,child:IconButton(
       tooltip:_balanceVisible?'Hide balance':'Show balance',
       onPressed:(){_balanceVisible=!_balanceVisible;_walletUpdates.value++;},
       icon:Icon(_balanceVisible?Icons.visibility_outlined:Icons.visibility_off_outlined,color:Colors.white))),
    ]),
    const SizedBox(height:12),
    if(accountError!=null)NuPanel(child:Text(accountError!)),
    if(profile==null)GlassAction(label:'Sign in',onPressed:()async{Navigator.of(context).pop();await _login();}),
    if(profile!=null)...[
     if(!AppConfig.playStoreEdition)GlassAction(label:'Fund Wallet',icon:Icons.add,onPressed:busy?null:_fundDialog),
     GlassRow(icon:Icons.receipt_long_outlined,title:'Purchased Resources',subtitle:'My Exam Summaries',compact:true,
       onTap:()=>_push(OrdersPage(api:api))),
     GlassRow(icon:Icons.support_agent_rounded,title:'Wallet support',compact:true,
       onTap:()=>_openSupport(SupportContext(category:SupportCategory.wallet,origin:'wallet',transaction:pendingReference))),
     if(pendingReference!=null)OutlinedButton(onPressed:busy?null:()=>_run(_recheck),child:const Text('Check pending payment')),
     NuTitle('Transaction History',trailing:TextButton(onPressed:_walletHistory,child:const Text('View all'))),
     if(wallet?['history_warning']!=null)NuPanel(child:Text('${wallet!['history_warning']}')),
     if(_walletRefreshing)const LinearProgressIndicator(),
     GlassSegments(labels:const ['All','Credits','Debits','Payments'],selected:_walletFilter,
       onSelected:(i){_walletFilter=i;_walletUpdates.value++;}),
     const SizedBox(height:7),
     if(wallet!=null&&wallet?['transactions'] is List&&items.isEmpty&&!_walletRefreshing&&wallet?['history_warning']==null)const NuPanel(child:Text('No transactions match this filter.')),
     for(final entry in items)GlassRow(icon:type(entry)=='credit'?Icons.south_west_rounded:
        type(entry)=='debit'?Icons.north_east_rounded:Icons.receipt_long_outlined,
       title:'${entry['title']??'Wallet transaction'}',subtitle:'${entry['created_at']??''}',
       compact:true,
       end:Text('${type(entry)=='credit'?'+':type(entry)=='debit'?'−':''}${naira(entry['amount_kobo'])}',
         style:TextStyle(fontSize:12,fontWeight:FontWeight.w800,
           color:type(entry)=='credit'?scheme.primary:type(entry)=='debit'?scheme.error:scheme.onSurface)),
       onTap:()=>_push(NuPage(title:'Transaction details',
        support:SupportContext(category:SupportCategory.wallet,origin:'wallet_transaction',transaction:entry['reference']?.toString()),
        child:ListView(
         padding:const EdgeInsets.all(14),children:[
          GlassHero(title:naira(entry['amount_kobo']),subtitle:'${entry['title']??'Wallet transaction'}',icon:Icons.receipt_long_outlined,compact:true),
          const SizedBox(height:10),
          for(final item in [('Reference','reference'),('Status','status'),('Type','type'),('Date','created_at')])
           if('${entry[item.$2]??''}'.trim().isNotEmpty)
            GlassRow(icon:Icons.info_outline,title:item.$1,subtitle:'${entry[item.$2]}',compact:true),
          if('${entry['reference']??''}'.isNotEmpty)TextButton.icon(
            onPressed:()async{await Clipboard.setData(ClipboardData(text:'${entry['reference']}'));
             if(context.mounted)nuMessage(context,'Transaction reference copied.');},
            icon:const Icon(Icons.copy_rounded),label:const Text('Copy reference')),
         ])))),
    ],
   ]);
 });
 String get _dashboardGreeting{
  final name=(workspace.details['Name']??profile?['name']??'').toString().trim().split(RegExp(r'\s+')).first;
  final hour=DateTime.now().hour;
  final salutation=hour<12?'Good Morning':hour<18?'Good Afternoon':'Good Evening';
  return '$salutation${name.isEmpty?'':', $name'}';
 }
 String get _dashboardStudentDetails{
  final programme=workspace.details['Programme']??'';
  final rawLevel=workspace.details['Level']??'';
  final level=RegExp(r'^([1-9]00)(?:\s*(?:l|level))?$',caseSensitive:false).firstMatch(rawLevel);
  return [programme,level==null?rawLevel:'${level[1]} Level'].where((value)=>value.trim().isNotEmpty).join('  •  ');
 }
 Future<bool> _firstUse(String id) async {
  final guide=guideForService(id);
  return guide==null||await showFeatureIntroduction(context,guide);
 }
 Future<void> _openTab(int value) async {
  if(value==tab)return;
  final id=switch(value){3=>'news',6=>'study-hub',7=>'calendar',_=>null};
  if(id!=null&&!await _firstUse(id))return;
  if(mounted)setState(()=>tab=value);
 }
 void _openAppGuide()=>_push(AppGuide(onOpen:_openGuideTool));
 Widget _guideButton()=>Align(
  alignment:AlignmentDirectional.centerStart,
  child:OutlinedButton.icon(onPressed:_openAppGuide,icon:const Icon(Icons.help_outline_rounded),label:const Text('App guide')),
 );
 void _openGuideTool(String id){
  if(!mounted)return;
  switch(id){
   case 'settings':_push(AppearanceSettings(api:api),introduction:guideForService('settings'));return;
   case 'reminders':_openReminders();return;
   case 'saved-items':_saved();return;
   case 'search':_openSearch();return;
   case 'statuses':_openStatusViews();return;
   case 'quote-dashboard':
    _push(NuPage(title:'Quote of the Day',child:ListView(
     padding:const EdgeInsets.all(16),children:[MotivationCard(api:api,preview:widget.preview)])));
    return;
   case 'calendar':
    if(_glass){setState(()=>tab=7);return;}
  }
  _dashboardAction(id);
 }
 void _dashboardAction(String id){
  switch(id){
   case 'app-guide':_openAppGuide();
   case 'scholar-ai':_openTab(6);
   case 'academic-calendar-tab':_openTab(7);
   case 'premium-papers':_openPremiumPapers();
   case 'study-rewards':_push(StudyRewards(activity:StudyActivity.read(workspace.scope),api:api,onSignIn:_signInForStudy));
   case 'community':_push(_communityPage(),introduction:guideForService(id));
   case 'coming-soon':_push(const StudyRoadmap());
   default:_service({'id':id,'label':services.where((row)=>row['id']==id).firstOrNull?['label']??id});
  }
 }
 void _openPremiumPapers({String query='',bool purchased=false})=>_push(PremiumPapers(api:api,signedIn:profile!=null,
  initialQuery:query,showPurchases:purchased||AppConfig.playStoreEdition,onSignIn:_signInForStudy,onWallet:_openWallet,
  onWalletChanged:_loadAccount),introduction:AppConfig.playStoreEdition?null:guideForService('premium-papers'));

 void _openSearch()=>_push(StudentSearch(
  api:api,scope:workspace.scope,courses:List<String>.of(workspace.courses),services:services,
  onCourse:_courseHub,onBookmark:_openBookmark,onSaved:_saved,onCourses:_courses,onStorage:()=>_push(StorageDataPage(api:api)),
  posts:_published.posts(PostSource.values),onOpen:_service,onPost:_openStory,
  onMaterial:(id,title)=>_push(NativePdf(api:api,path:'/materials/$id/pdf',title:title)),
  onSummary:(code)=>_push(NativeSummary(api:api,code:code,signedIn:profile!=null,
    userId:profile?['id']?.toString(),onSignIn:_signInForStudy)),
  onPaper:(query)=>_openPremiumPapers(query:query),
 ));
 void _bookshelf()=>_push(NuPage(title:'Bookshelf', child:ListView(
  padding:const EdgeInsets.fromLTRB(15,12,15,24),children:[
   const GlassHero(title:'Academic bookshelf',subtitle:'Find your course reading and purchases',icon:Icons.local_library_outlined),
   const SizedBox(height:10),
   GlassRow(icon:Icons.description_outlined,title:'Purchased Summaries',onTap:()async{
    if(profile!=null||await _signInForStudy()){if(mounted)await _push(OrdersPage(api:api));}
   }),
   GlassRow(icon:Icons.library_books_outlined,title:'Purchased Past Questions',onTap:()=>_openPremiumPapers(purchased:true)),
   GlassRow(icon:Icons.bookmark_outline,title:'Saved Course Materials',onTap:_saved),
   GlassRow(icon:Icons.download_outlined,title:'Downloads',onTap:()=>_push(NativeDownloads(api:api))),
   FutureBuilder(future:StudyActivity.read(workspace.scope),builder:(context,snapshot){
     final course=snapshot.data?.course;
     return course!=null&&workspace.courses.contains(course)?GlassRow(
       icon:Icons.play_circle_outline,title:'Continue reading',subtitle:course,
       onTap:()=>_openStudyCourse(course)):const SizedBox.shrink();
   }),
  ],
 )));

 Future<void> _syncCourseSelection()async{
   if(workspace.canSync&&workspace.scope==profile?['id']?.toString())await workspace.load();
 }
 Widget _communityPage()=>StudentCommunity(api:api,accountId:profile?['id']?.toString(),currentCourses:()=>workspace.currentCourses,refreshCourses:_syncCourseSelection,onSignIn:() async {
   if(!await _signInForStudy())return null;
   return profile?['id']?.toString();
 });
 Future<void> _openStudyCourse(String code)async{
  if(!workspace.courses.contains(code))return;
  await _push(SavedMaterialPage(api:api,code:code,userId:profile?['id']?.toString()));
  if(mounted)setState(()=>_studyRevision++);
 }
 void _openStatusViews()=>_push(CommunityStatusViews(api:api,accountId:profile?['id']?.toString(),
  official:_statusFeed,officialFirst:widget.preview,
  onSignIn:() async { if (!await _signInForStudy()) return null; return profile?['id']?.toString(); },
  onCommunity:()async{await _push(_communityPage());}),introduction:guideForService('statuses'));
 Widget _dashboardStatus()=>DashboardShortcut(label:'Status Views',icon:Icons.donut_large_rounded,onTap:_openStatusViews);
 void _openReminders()=>_push(BasicReminders(
  scope:workspace.scope,calendar:_dashboardCalendar,
  nextExam:dashboardUpcomingExams(timetable,DateTime.now()).firstOrNull,
  loadCalendar:_loadDashboardCalendar,
  onCalendar:()=>_service({'id':'calendar','label':'Academic Calendar'}),
  onTimetable:()=>_service({'id':'personalized-timetable','label':'Personalised Timetable'}),
 ),introduction:guideForService('reminders'));
 Future<void> _refreshDashboard() async {
  final calendar=_loadDashboardCalendar();
  setState((){_dashboardCalendar=calendar;_dashboardQuoteRefresh++;_studyRevision++;});
  await Future.wait([
   _published.refresh(),_loadAccount(),_refreshStatusUpdates(),
   calendar.then<void>((_) {},onError:(Object _,StackTrace __) {}),
  ]);
  if(mounted)await _refreshTimetable();
 }
 Widget _glassHome(double dockInset)=>AcademicDashboard(
  avatar:Tooltip(message:'Open My Account',child:Stack(
   clipBehavior:Clip.none,
   children:[
    AccountPhoto(photos:photos,name:profile==null?'':_studentName,size:46,
     onTap:()=>setState(()=>tab=4)),
    if(profile!=null)PositionedDirectional(end:0,bottom:1,child:Container(
     width:12,height:12,
     decoration:BoxDecoration(shape:BoxShape.circle,
      color:Theme.of(context).colorScheme.primary,
      border:Border.all(color:Theme.of(context).scaffoldBackgroundColor,width:1.6)),
    )),
   ],
  )),
  statusShortcut:_dashboardStatus(),
  studyToday:StudyToday(api:api,scope:workspace.scope,courses:List<String>.from(workspace.courses),
    nextExamCode:dashboardUpcomingExams(timetable,DateTime.now()).firstOrNull?.courseCode,
    revision:_studyRevision,onOpen:_openStudyCourse),
  quoteDashboard:MotivationCard(api:api,preview:widget.preview,dashboard:true,
    refreshRevision:_dashboardQuoteRefresh),
  greeting:_dashboardGreeting,studentDetails:_dashboardStudentDetails,
  courseCount:workspace.courses.length,timetable:timetable,calendar:_dashboardCalendar,
  news:_published,bottomInset:dockInset,onRefresh:_refreshDashboard,
  onOpen:_dashboardAction,onRead:_openStory,onNews:_showUpdates,
  onReminders:_openReminders,
  timetableLoading:timetableLoading,timetableUnavailable:timetableError!=null,
  notice:Column(children:[
   _officialMedia(),
   WorkspaceConflictNotice(workspace:workspace),
   BirthdayBanner(name:'${profile?['name']??'Student'}'),
  ]),
 );
 void _openStory(PublishedPost post){
  unawaited(_published.markRead([post]));
  _openArticle(post.data);
 }
 void _openArticle(Map<String,dynamic> item)=>_push(ArticlePage(api:api,item:item));
 Future<void> _showUpdates([PostSource? source]) async {
  if(tab!=3&&!await _firstUse('news'))return;
  if(!mounted)return;
  setState((){tab=3;_updatesSource=source;});
  _refreshNotifications();
 }
 Widget _publishedFeed({bool withFilters=false,double dockInset=0})=>ListenableBuilder(listenable:_published,builder:(context,_){
  final source=withFilters?_updatesSource:null;
  final sources=PublishedUpdates.feedSources(source);
  final posts=_published.feedPosts(source);
  return RefreshIndicator(
   onRefresh:()=>_published.refresh(sources),
   child:ListView.builder(
    key:PageStorageKey('published-updates-${source?.name??'latest'}'),
    physics:const AlwaysScrollableScrollPhysics(),
    padding:EdgeInsets.fromLTRB(16,12,16,25+dockInset),
    itemCount:posts.length+1,
    itemBuilder:(context,index){
     if(index==0)return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(withFilters)...[
       if(!_glass)NuTitle(source?.label??'News & posts'),
       Wrap(spacing:7,runSpacing:5,children:[
        for(final option in <PostSource?>[null,...PostSource.values])ChoiceChip(
         showCheckmark:false,label:Text(option?.label??'Latest'),selected:option==source,
         onSelected:(_){if(option!=source)_showUpdates(option);}),
       ]),
      ],
      const SizedBox(height:12),
      if(posts.isEmpty&&_published.loading(sources))const LinearProgressIndicator(minHeight:2)
      else if(_published.failed(sources))AsyncError('Some stories could not load.',()=>_published.refresh(sources))
      else if(posts.isEmpty)const GlassSurface(padding:EdgeInsets.all(13),child:Text('No published stories here yet.')),
     ]);
     final post=posts[index-1];
     return Padding(padding:const EdgeInsets.only(bottom:12),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
       PublishedStoryCard(post:post,featured:index==1,onTap:()=>_openStory(post)),
       if(withFilters&&(source==null||source==PostSource.news)&&index==4&&!widget.preview)NewsFeedAd(api:api,accountId:profile?['id']?.toString()),
      ]));
    },
   ),
  );
 });
 Future<void> _refreshHome() async {
  await Future.wait([_loadAccount(),_refreshStatusUpdates()]);
  await _refreshTimetable();
  if(mounted)setState((){feed=_feed();_dashboardQuoteRefresh++;});
 }
 Widget _officialMedia()=>widget.preview?const SizedBox.shrink():MobileMediaGallery(api:api,revision:_dashboardQuoteRefresh);
 Widget _home({double dockInset=0}){
  if(_glass)return _glassHome(dockInset);
  if(_tech)return RefreshIndicator(onRefresh:_refreshHome,child:TechHomeLayout(
   services:services,api:api,courses:List<String>.from(workspace.courses),feed:feed,examSummary:_nextExamSubtitle,
   exam:timetable?.periodMismatch==false&&timetable?.nextExam!=null?{'course_code':timetable!.nextExam!.courseCode,'course_title':timetable!.nextExam!.courseTitle,'date':timetable!.nextExam!.date,'time':timetable!.nextExam!.time,'exam_datetime':timetable!.nextExam!.examDateTime?.toIso8601String()}:null,centre:workspace.details['Study centre'],userId:profile?['id']?.toString(),preview:widget.preview,
   onOpen:_service,onCourses:_courses,onSearch:_openSearch,onPremiumPapers:_openPremiumPapers,onExam:()=>_service({'id':'personalized-timetable','label':'Personalised Timetable'}),
   onArticle:(r)=>_push(ArticlePage(api:api,item:r)),extra:[_statusUpdates(),_officialMedia(),WorkspaceConflictNotice(workspace:workspace),BirthdayBanner(name:'${profile?['name']??'Student'}'),if(workspace.details.isEmpty)NuPanel(child:TextButton(onPressed:_setup,child:const Text('Set up your student details'))),MotivationCard(api:api,preview:widget.preview)]));
  if(SkinTokens.of(context).skin.isPremium){
    return RefreshIndicator(onRefresh:_refreshHome,child:PremiumHomeLayout(
      greeting:_greeting,meta:_meta,importantUpdate:_bold?BoldUpdateBanner(feed:feed,onOpen:(r)=>_push(ArticlePage(api:api,item:r))):const SizedBox.shrink(),onSearch:_openSearch,nextExam:timetable?.periodMismatch==false&&timetable?.nextExam!=null?{'course_code':timetable!.nextExam!.courseCode,'course_title':timetable!.nextExam!.courseTitle,'date':timetable!.nextExam!.date,'time':timetable!.nextExam!.time,'exam_datetime':timetable!.nextExam!.examDateTime?.toIso8601String()}:null,studyCentre:workspace.details['Study centre'],continueCourse:SkinTokens.of(context).skin==AppSkin.elegantEditorial?EditorialContinueCourse(api:api,preview:widget.preview,courseCode:workspace.courses.firstOrNull,userId:profile?['id']?.toString(),onTap:_courses):_bold?BoldContinueCourse(api:api,preview:widget.preview,courseCode:workspace.courses.firstOrNull,userId:profile?['id']?.toString(),onTap:_courses):null,workspaceStatus:Column(children:[_statusUpdates(),_officialMedia(),WorkspaceConflictNotice(workspace:workspace)]),nextExamSummary:_nextExamSubtitle,courseCount:workspace.courses.length,setupNeeded:workspace.details.isEmpty,quickServices:_quickServices,
      birthday:BirthdayBanner(name:'${profile?['name']??'Student'}'),motivation:MotivationCard(api:api,preview:widget.preview),latestUpdates:_news(compact:true),
      onSetup:_setup,onCourses:_courses,onExam:()=>_service({'id':'personalized-timetable','label':'Personalised Timetable'}),onStudy:()=>setState(()=>tab=1),onPremiumPapers:_openPremiumPapers,onOpen:_service,
    ));
  }
  return RefreshIndicator(onRefresh:_refreshHome,child:ListView(key:const PageStorageKey('home'),padding:const EdgeInsets.fromLTRB(20,20,20,28),children:[
   Text('YOUR STUDENT DASHBOARD',style:TextStyle(fontSize:11,letterSpacing:1.5,fontWeight:FontWeight.w700,color:Theme.of(context).colorScheme.primary)),
   NuTitle(_greeting,subtitle:_meta),_statusUpdates(),_officialMedia(),WorkspaceConflictNotice(workspace:workspace),BirthdayBanner(name:'${profile?['name']??'Student'}'),MotivationCard(api:api,preview:widget.preview),
   if(workspace.details.isEmpty)NuPanel(padding:0,child:_row('Make it your semester','Set up your student details',Icons.person_outline,_setup)),
   NuPanel(color:nuDeep,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('YOUR NEXT STEP',style:TextStyle(color:nuGold,fontSize:11,fontWeight:FontWeight.w800,letterSpacing:1.4)),const SizedBox(height:14),Text(workspace.courses.isEmpty?'Bring your courses together.':'Build a little progress today.',style:const TextStyle(color:Colors.white,fontSize:26,fontWeight:FontWeight.w800)),const SizedBox(height:10),Text(workspace.courses.isEmpty?'Add your registered courses to organise your study resources.':'${workspace.courses.length} courses saved. Choose a course and open its study resources.',style:const TextStyle(color:Colors.white70,height:1.5)),const SizedBox(height:18),FilledButton.icon(style:FilledButton.styleFrom(backgroundColor:nuGold,foregroundColor:nuDeep),onPressed:_courses,icon:const Icon(Icons.arrow_forward),label:Text(workspace.courses.isEmpty?'Add My Courses':'Open My Courses'))])),
   NuPanel(padding:0,child:_row('Next examination',_nextExamSubtitle,Icons.event_outlined,()=>_service({'id':'personalized-timetable','label':'Personalised Timetable'}))),
   NuTitle('Continue Studying'),NuPanel(padding:0,child:_row('Choose your next chapter','Open your course library to begin a study session.',Icons.auto_stories_outlined,()=>setState(()=>tab=1))),
   NuPanel(padding:0,child:_row('Premium Past Questions','Browse the catalogue and open your purchases',Icons.quiz_outlined,_openPremiumPapers)),
   NuTitle('My Courses',subtitle:'${workspace.courses.length} registered courses ${workspace.canSync?'synced with your account':'saved on this device'}'),if(workspace.courses.isNotEmpty)Wrap(spacing:8,children:[for(final c in workspace.courses.take(6))ActionChip(label:Text(c),onPressed:_courses)]),
   NuTitle('Quick access'),_grid(_quickServices,compact:true),NuTitle('Latest updates'),_news(compact:true),
  ]));
 }
 Widget _study({double dockInset=0}){
  if(_glass)return ListView(key:const PageStorageKey('glass-study'),padding:EdgeInsets.fromLTRB(13,12,13,22+dockInset),children:[
    const GlassHero(title:'Study smarter',subtitle:'Pick up where you left off, or find something new to revise.',
      photoAsset:'assets/images/skins/glass-student.webp'),
    const SizedBox(height:10),
    GlassRow(icon:Icons.menu_book_outlined,title:'My Courses',subtitle:'Your workspace and registered courses',onTap:_courses),
    GlassRow(icon:Icons.grid_view_outlined,title:'All tools',onTap:()=>_dashboardAction('search')),
    const NuTitle('Study resources'),
    _grid(_studyServices,compact:true),
    const NuTitle('Your collection'),
    GlassRow(icon:Icons.bookmark_border,title:'Saved resources',onTap:_saved),
    GlassRow(icon:Icons.download_outlined,title:'Downloads',onTap:()=>_push(NativeDownloads(api:api))),
    GlassRow(icon:Icons.groups_outlined,title:'Student Community',subtitle:'NOUN course and study-centre groups',
      onTap:()=>_dashboardAction('community')),
    GlassRow(icon:Icons.storage_rounded,title:'Storage & Data',subtitle:'Manage downloads and temporary files',onTap:()=>_push(StorageDataPage(api:api))),
    MotivationCard(api:api,preview:widget.preview),
  ]);
  if(_tech)return _techResources(_studyServices,true);
  if(SkinTokens.of(context).skin.isPremium){
    return PremiumStudyLayout(onSearch:_openSearch,motivation:MotivationCard(api:api,preview:widget.preview),courseCount:workspace.courses.length,services:_studyServices,onCourses:_courses,onOpen:_service,onSaved:_saved,onDownloads:()=>_push(NativeDownloads(api:api)),onFocus:()=>_push(const FocusTimer()));
  }
  return ListView(key:const PageStorageKey('study'),padding:const EdgeInsets.all(20),children:[
   const NuTitle('Study smarter',subtitle:'Your courses. Your pace. Your next step.'),const ServiceHero(title:'Make room for understanding',subtitle:'Your courses, notes and revision in one place.',icon:Icons.menu_book_rounded),
   const NuTitle('Continue Studying'),const NuPanel(child:Text('Choose a course below to open your study resources.')),NuPanel(padding:0,child:_row('My Courses','${workspace.courses.length} courses · open your course hubs',Icons.school_outlined,_courses)),
   NuTitle('Your study library'),_grid(_studyServices),NuTitle('Your collection'),NuPanel(padding:0,child:Column(children:[_row('Saved resources','Bookmarks and reading lists',Icons.bookmark_border,_saved),_row('Downloads','Offline study resources',Icons.download_outlined,()=>_push(NativeDownloads(api:api)))])),NuPanel(padding:0,child:_row('Focus timer','Make time for one focused session',Icons.timer_outlined,()=>_push(const FocusTimer()))),
  ]);
 }
 Widget _techResources(List<Map<String,dynamic>> rows,bool study)=>TechResourceLayout(services:rows,study:study,onOpen:_service,onCourses:_courses,onSearch:_openSearch,search:search,onSearchChanged:(v)=>setState(()=>search=v),pinned:workspace.pins,onUpdates:()=>setState(()=>tab=3),onTogglePin:(s)=>_run(()async{final id='${s['id']}',old=Set<String>.from(workspace.pins);if(!workspace.pins.add(id))workspace.pins.remove(id);try{await workspace.save();}catch(_){workspace.pins=old;rethrow;}if(mounted)setState((){});}));
 Widget _tools({double dockInset=0}){
  if(_glass)return StudyToolsCatalogue(services:services,pins:workspace.pins,onOpen:_service,bottomInset:dockInset,
    onPin:(id)=>_run(()async{
      final target=workspace,old=Set<String>.from(workspace.pins);
      if(!target.pins.add(id))target.pins.remove(id);
      try{await target.save();}catch(_){target.pins=old;rethrow;}
    }));
  final rows=services.where((s)=>'${s['label']} ${s['group']}'.toLowerCase().contains(search.toLowerCase())&&!['news','guides','scholarships','career','blog','wallet'].contains(s['id'])).toList();
  if(_tech)return _techResources(rows,false);
  if(_bold)return BoldToolsLayout(services:rows,balance:_walletLabel,signedIn:profile!=null,transactions:records(wallet?['transactions']),onOpen:_service,
    onTopUp:profile==null?_login:_fundDialog,onPremium:()=>_push(PremiumPage(api:api,onSignIn:_signInForStudy,onWalletChanged:_loadAccount)),onHistory:_walletHistory,onUpdates:()=>setState(()=>tab=3),search:search,onSearch:(v)=>setState(()=>search=v),pinned:workspace.pins,
    onTogglePin:(s)=>_run(()async{final id='${s['id']}',old=Set<String>.from(workspace.pins);if(!workspace.pins.add(id))workspace.pins.remove(id);try{await workspace.save();}catch(_){workspace.pins=old;rethrow;}if(mounted)setState((){});}));
  if(SkinTokens.of(context).skin.isPremium){
    return PremiumToolsLayout(rows:rows,pinned:workspace.pins,onSearch:(v)=>setState(()=>search=v),onOpen:_service,walletBalance:_walletLabel,onWallet:()=>setState(()=>tab=4),onTogglePin:(s)=>_run(()async{final id='${s['id']}',old=Set<String>.from(workspace.pins);if(!workspace.pins.add(id))workspace.pins.remove(id);try{await workspace.save();}catch(_){workspace.pins=old;rethrow;}if(mounted)setState((){});}));
  }
  final pinned=rows.where((s)=>workspace.pins.contains(s['id'])).toList();
  Widget tool(Map<String,dynamic> s){
   final id='${s['id']}';
   final pin=IconButton(tooltip:workspace.pins.contains(id)?'Unpin tool':'Pin tool',icon:Icon(workspace.pins.contains(id)?Icons.push_pin:Icons.push_pin_outlined),onPressed:()=>_run(()async{final old=Set<String>.from(workspace.pins);if(!workspace.pins.add(id))workspace.pins.remove(id);try{await workspace.save();}catch(_){workspace.pins=old;rethrow;}if(mounted)setState((){});}));
   return NuPanel(padding:0,child:ListTile(leading:GlossIcon(serviceIcon(id),color:serviceColour(id),size:42),title:Text(serviceLabel(id,'${s['label']}')),subtitle:Text(_glass&&studentRoute(id)==null?'Native service not connected yet':serviceCaption(id)),onTap:()=>_service(s),trailing:pin));
  }
  final groups=rows.map((s)=>'${s['group']??'Academic tools'}').toSet().toList();
  const groupOrder=['Academics','Study','Projects & services','AI tools','Student life','Help & tools','Account','Admission','Faculties','Updates'];
  int orderOf(String value){final i=groupOrder.indexOf(value);return i<0?999:i;}
  groups.sort((a,b)=>orderOf(a).compareTo(orderOf(b)));
  return ListView(key:const PageStorageKey('tools'),padding:const EdgeInsets.all(20),children:[const NuTitle('Tools',subtitle:'Useful shortcuts for every stage of your semester.'),TextField(onChanged:(v)=>setState(()=>search=v),decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'Find a tool')),const NuTitle('Pinned tools',subtitle:'Tap the pin beside any tool to keep it here.'),if(pinned.isEmpty)const NuPanel(child:Text('Your favourite tools will appear here.')),for(final s in pinned)tool(s),for(final group in groups)...[NuTitle(group),for(final s in rows.where((s)=>'${s['group']??'Academic tools'}'==group&&!workspace.pins.contains(s['id'])))tool(s)],if(rows.isEmpty)const NuPanel(child:Text('No tools match your search.'))]);
 }
 Widget _updates({double dockInset=0})=>_publishedFeed(withFilters:true,dockInset:dockInset);
 Widget _news({bool compact=false})=>FutureBuilder<Map<String,dynamic>>(future:feed,builder:(context,s){
  if(s.hasError)return AsyncError('Updates could not load. Please try again.',()=>setState(()=>feed=_feed()));
  if(!s.hasData)return const Padding(padding:EdgeInsets.all(24),child:Center(child:CircularProgressIndicator()));
  final rows=records(s.data!['items']);if(rows.isEmpty)return const NuPanel(child:Text('No published updates in this category yet.'));
  if(compact&&_bold)return BoldLatestUpdate(item:rows.first,onTap:()=>_push(ArticlePage(api:api,item:rows.first)));
  if(compact&&SkinTokens.of(context).skin==AppSkin.elegantEditorial){final r=rows.first;return EditorialPanel(onTap:()=>_push(ArticlePage(api:api,item:r)),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[const Icon(Icons.campaign_rounded,color:editorialRed,size:31),const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('Latest Update',style:editorialText(context,size:13,weight:FontWeight.w700)),const SizedBox(height:5),Text('${r['title']}',maxLines:2,overflow:TextOverflow.ellipsis,style:editorialText(context,size:13)),const SizedBox(height:5),Text('Check the latest published notice.',style:editorialText(context,size:10))])),const Icon(Icons.chevron_right,color:editorialRed)]));}
  return Column(children:[for(final r in compact?rows.take(3):rows)NuPanel(padding:0,child:ListTile(contentPadding:const EdgeInsets.all(14),leading:const GlossIcon(Icons.campaign_rounded,size:44),title:Text('${r['title']}',maxLines:3,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w700,fontSize:14)),subtitle:Text('${r['published_at']}',style:const TextStyle(fontSize:11)),onTap:()=>_push(ArticlePage(api:api,item:r))))]);
 });
 Widget _notifications()=>NativeNotifications(api:api,userId:profile?['id']?.toString(),
  updates:_published,onArticle:_openArticle);
 Future<void> _openNotifications()async{
  _refreshNotifications();
  if(_inboxOpen)return;
  _inboxOpen=true;
  try{await _push(NuPage(title:'Notifications',child:_notifications()));}
  finally{_inboxOpen=false;}
 }
 Widget _standardProfile()=>ListView(key:const PageStorageKey('profile'),padding:const EdgeInsets.all(20),children:[const NuTitle('Profile',subtitle:'Your student life, organised.'),NuPanel(padding:0,child:Column(children:[_row('Student details',workspace.details['Programme']??'Programme, level, centre and semester',Icons.badge_outlined,_setup),_row('My Courses','${workspace.courses.length} registered courses',Icons.school_outlined,_courses)])),
  if(profile==null)...[const NuTitle('One account. One balance.',subtitle:'Sign in to access your central wallet, purchases and saved study progress.'),FilledButton(onPressed:_login,child:const Text('Sign in')),OutlinedButton(onPressed:()=>_push<bool>(NativeAuth(api,initialMode:'register')).then((ok){if(ok==true)_loadAccount();}),child:const Text('Create an account'))]
  else ...[
   NuPanel(child:Row(children:[PremiumProfileAvatar(name:'${profile!['name']}',size:64),const SizedBox(width:15),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('${profile!['name']}',style:const TextStyle(fontSize:21,fontWeight:FontWeight.w800)),Text('${profile!['email']}',style:const TextStyle(fontSize:12))])),IconButton(tooltip:'Edit profile',onPressed:()=>_push(NativeProfile(api:api,name:'${profile!['name']}')).then((_)=>_loadAccount()),icon:const Icon(Icons.edit_outlined))])),
   if(accountError!=null)AsyncError(accountError!,_loadAccount),
   CentralWalletCard(balance:wallet==null?'—':naira(wallet!['balance_kobo']),onFund:_fundDialog,onTools:()=>setState(()=>tab=2),onHistory:_walletHistory),
   NuTitle('My tools & purchases'),NuPanel(padding:0,child:Column(children:[for(final t in [('course-summary','Smart Course Summary','Understand your course, unit by unit'),('exam-summary','Exam Summary','Focused resources for revision'),('study-hub','Study Hub','Your materials, notes and progress')])ListTile(leading:GlossIcon(serviceIcon(t.$1),color:serviceColour(t.$1),size:38),title:Text(t.$2,style:const TextStyle(fontSize:13,fontWeight:FontWeight.w800)),subtitle:Text(t.$3,style:const TextStyle(fontSize:10)),trailing:const Icon(Icons.chevron_right,size:18),onTap:()=>_service({'id':t.$1,'label':t.$2}))])),
   if(pendingReference!=null)NuPanel(child:Column(children:[const Text('A payment is awaiting confirmation.'),SelectableText(pendingReference!,style:const TextStyle(fontSize:11)),TextButton(onPressed:busy?null:()=>_run(_recheck),child:const Text('Recheck payment'))])),
   NuTitle('My account'),NuPanel(padding:0,child:Column(children:[ListTile(leading:Icon(Icons.description_outlined,color:Theme.of(context).colorScheme.primary),title:const Text('My Exam Summaries'),trailing:const Icon(Icons.chevron_right),onTap:()=>_push(OrdersPage(api:api))),ListTile(leading:Icon(Icons.person_outline,color:Theme.of(context).colorScheme.primary),title:const Text('Profile details'),trailing:const Icon(Icons.chevron_right),onTap:()=>_push(NativeProfile(api:api,name:'${profile!['name']}')).then((_)=>_loadAccount())),if(PremiumService.instance.isPremium)ListTile(leading:Icon(Icons.auto_awesome_outlined,color:Theme.of(context).colorScheme.primary),title:const Text('Profile style'),subtitle:const Text('Premium frame and profile appearance'),trailing:const Icon(Icons.chevron_right),onTap:()=>_push(ProfileCosmeticsPage(api:api,name:'${profile!['name']}')).then((_)=>setState((){})))])),
   OutlinedButton(onPressed:busy?null:()=>_run(_glassSignOut),child:const Text('Sign out')),
  ],const NuTitle('Library & membership'),NuPanel(padding:0,child:Column(children:[_row('Saved items','Your reading list',Icons.bookmark_border,_saved),_row('Downloads','Manage offline resources',Icons.download_outlined,()=>_push(NativeDownloads(api:api))),_row('Premium','Membership and benefits',Icons.workspace_premium_outlined,()=>_push(PremiumPage(api:api,onSignIn:_signInForStudy,onWalletChanged:_loadAccount)))])),if(profile!=null)NuPanel(padding:0,child:_row('Birthday','Let NOUN Update celebrate with you',Icons.cake_outlined,()=>_push(BirthdaySettings(api:api)).then((_){if(mounted)setState((){});}))),NuPanel(padding:0,child:_row('Saved Motivation','Your favourite quotes',Icons.favorite_border,()=>_push(SavedMotivation(api:api)))),const NuTitle('Preferences'),NuPanel(padding:0,child:ListTile(leading:const Icon(Icons.tune_rounded),title:const Text('Appearance & settings'),subtitle:const Text('Reading font, display mode and connection'),trailing:const Icon(Icons.chevron_right),onTap:()=>_push(AppearanceSettings(api:api),introduction:guideForService('settings')))),NuPanel(padding:0,child:Column(children:[_row('Notifications','Updates and notification preferences',Icons.notifications_outlined,_openNotifications),_row('Security','Account and session information',Icons.lock_outline,()=>_push(const NuPage(title:'Security',child:Center(child:Padding(padding:EdgeInsets.all(24),child:Text('Your login token is stored in secure device storage. Website passwords and payment keys are never stored in the app. Sign out from Profile to end your session.'))))))])),const NuTitle('Help & support'),_guideButton(),const WhatsAppSupport(),const NuPanel(child:SelectableText('NOUN Update Educational Consultant\ninfo@nounupdate.com\nWhatsApp: +234 916 627 2869\n\nIndependent student support. Not an official arm of the National Open University of Nigeria.')),
  if(_glass)NuPanel(padding:0,child:Column(children:[
   _row('About NOUN Update','Who we are',Icons.info_outline,()=>_service({'id':'about','label':'About NOUN Update'})),
   _row('Privacy Policy','How your data is handled',Icons.privacy_tip_outlined,()=>_service({'id':'privacy-policy','label':'Privacy Policy'})),
   _row('Terms of Use','Using NOUN Update',Icons.gavel_outlined,()=>_service({'id':'terms-of-use','label':'Terms of Use'})),
  ])),
 ]);
 Future<void> _glassSignOut()async{
  final scope=profile?['id']?.toString()??workspace.scope;
  final revoked=await api.signOut();
  if(scope!='guest')await StudyActivity.clear(scope);
  PremiumService.instance.clear();
  if(!mounted)return;
  unawaited(photos.sync(null,null));
  setState((){profile=null;wallet=null;photoAvailable=false;pendingReference=null;accountError=null;});
  _published.setUser(null);
  _walletUpdates.value++;
  await NotificationService.activateReminders('guest');
  await NotificationService.logoutStudent();
  await _workspace('guest');
  if(!revoked&&mounted)nuMessage(context,'Signed out on this device. The server could not confirm session revocation.');
 }
 Future<void> _openAccountDeletion()async{
  if(await _signInForStudy()&&mounted)await _push(AccountDeletionPage(api:api));
 }
 Future<void> _openReferrals()async{
  final hasSession=await api.hasSession();
  if(!mounted||(!hasSession&&!await _signInForStudy()))return;
  if(mounted)await _push(ReferralPage(api:api));
 }
 Widget _glassProfile(double dockInset){
  final student=profile;
  final name='${student?['name']??'Your NOUN Update account'}';
  final joined=DateTime.tryParse('${student?['created_at']??''}');
  return ListView(key:const PageStorageKey('glass-account'),padding:EdgeInsets.fromLTRB(13,8,13,25+dockInset),children:[
   ListenableBuilder(
    listenable:Listenable.merge([Appearance.instance,PremiumService.instance]),
    builder:(context,_)=>ScholarCard(
    name:name,style:Appearance.instance.scholarStyle??switch(PremiumService.instance.effectiveProfileFrame){
     'academicGold'=>ScholarStyle.gold,'campusGreen'=>ScholarStyle.emerald,'futureGlow'=>ScholarStyle.midnight,
     'editorialInk'=>ScholarStyle.minimalist,_=>ScholarStyle.classic,
    },
    details:student==null?['Sign in to sync your workspace and purchases.']:[
      if(_dashboardStudentDetails.isNotEmpty)_dashboardStudentDetails,
      if((workspace.details['Study centre']??'').isNotEmpty)workspace.details['Study centre']!,
      if(joined!=null)'Joined ${MaterialLocalizations.of(context).formatMonthYear(joined)}',

    ],
    caption:student!=null&&PremiumService.instance.isPremium?'NOUN Update Premium':null,
    photo:student==null?null:AccountPhoto(photos:photos,name:name,size:55,camera:photoAvailable,onTap:_managePhoto),
    onEdit:student==null?null:_editGlassProfile,
   )),

   const SizedBox(height:10),
   if(student!=null)FutureBuilder(
    future:StudyActivity.read(workspace.scope),
    builder:(context,snapshot){
     final streak=snapshot.data?.streak(DateTime.now())??0;
     final registered=workspace.courses.length;
     if(registered==0&&streak==0)return const SizedBox.shrink();
     return Padding(padding:const EdgeInsets.only(bottom:8),child:Wrap(
      spacing:6,runSpacing:6,children:[
       if(registered>0)Chip(avatar:const Icon(Icons.menu_book_outlined,size:16),label:Text('$registered registered courses')),
       if(streak>0)Chip(avatar:const Icon(Icons.local_fire_department_outlined,size:16),label:Text('$streak-day study streak')),
      ],
     ));
    },
   ),
   if(student==null)...[
    GlassAction(label:'Sign in',onPressed:_login,icon:Icons.login_rounded),
    TextButton(onPressed:()=>_push<bool>(NativeAuth(api,initialMode:'register')).then((ok){if(ok==true)_loadAccount();}),child:const Text('Create an account')),
   ],
   if(accountError!=null)AsyncError(accountError!,_loadAccount),
   GlassRow(icon:Icons.menu_book_outlined,title:'My Courses',compact:true,onTap:_courses),
   GlassRow(icon:Icons.badge_outlined,title:'Student details',compact:true,onTap:_setup),
   if(student!=null)GlassRow(icon:Icons.shopping_bag_outlined,title:'My Exam Summaries',compact:true,onTap:()=>_push(OrdersPage(api:api))),
   GlassRow(icon:Icons.account_balance_wallet_outlined,title:'Wallet & transactions',compact:true,onTap:_openWallet),
   GlassRow(icon:Icons.local_library_outlined,title:'Bookshelf',compact:true,onTap:_bookshelf),
   GlassRow(icon:Icons.bookmark_outline,title:'Saved resources',compact:true,onTap:_saved),
   GlassRow(icon:Icons.download_outlined,title:'Downloads',compact:true,onTap:()=>_push(NativeDownloads(api:api))),
   GlassRow(icon:Icons.tune_rounded,title:'App Settings',compact:true,onTap:()=>_push(AppearanceSettings(api:api),introduction:guideForService('settings'))),
   GlassRow(icon:Icons.notifications_none_rounded,title:'Notifications',compact:true,onTap:_openNotifications),
   GlassRow(icon:Icons.person_add_alt_outlined,title:'Refer & Earn',compact:true,onTap:_openReferrals),
   if(student!=null)GlassRow(icon:Icons.person_remove_outlined,title:'Account deletion',compact:true,onTap:_openAccountDeletion),
   GlassRow(icon:Icons.workspace_premium_outlined,title:'Premium',compact:true,onTap:()=>_push(PremiumPage(api:api,onSignIn:_signInForStudy,onWalletChanged:_loadAccount))),
   if(student!=null)GlassRow(icon:Icons.cake_outlined,title:'Birthday preferences',compact:true,onTap:()=>_push(BirthdaySettings(api:api)).then((_){if(mounted)setState((){});})),
   GlassRow(icon:Icons.auto_awesome_outlined,title:'Profile styles',compact:true,
      onTap:()=>_push(StyleCustomizer(api:api,profileOnly:true,name:name))),
   GlassRow(icon:Icons.palette_outlined,title:'Premium styles',compact:true,
      onTap:()=>_push(StyleCustomizer(api:api))),
   GlassRow(icon:Icons.favorite_border,title:'Saved Motivation',compact:true,onTap:()=>_push(SavedMotivation(api:api))),
   GlassRow(icon:Icons.help_outline_rounded,title:'App guide',subtitle:'Step-by-step help with the app',compact:true,onTap:_openAppGuide),
   GlassRow(icon:Icons.support_agent_rounded,title:'Help & Support',compact:true,
    onTap:()=>_openSupport()),
   for(final item in [('about','About NOUN Update',Icons.info_outline),('privacy-policy','Privacy Policy',Icons.privacy_tip_outlined),('terms-of-use','Terms of Use',Icons.gavel_outlined)])
    GlassRow(icon:item.$3,title:item.$2,compact:true,onTap:()=>_service({'id':item.$1,'label':item.$2})),
   Text('App version ${AppConfig.version}',style:Theme.of(context).textTheme.bodySmall),
   if(student!=null)FilledButton.icon(
    onPressed:busy?null:()=>_run(_glassSignOut),
    style:FilledButton.styleFrom(backgroundColor:Theme.of(context).colorScheme.errorContainer,
     foregroundColor:Theme.of(context).colorScheme.onErrorContainer),
    icon:const Icon(Icons.logout_rounded),label:const Text('Log out')),
  ]);
 }
 Widget _profile({double dockInset=0}){
  if(_glass)return _glassProfile(dockInset);
  if(SkinTokens.of(context).skin!=AppSkin.elegantEditorial)return _standardProfile();
  void settings()=>_push(AppearanceSettings(api:api),introduction:guideForService('settings'));
  void edit()=>profile==null?_setup():_push(NativeProfile(api:api,name:'${profile!['name']}')).then((_)=>_loadAccount());
  void history()=>_walletHistory();
  return ListView(key:const PageStorageKey('profile'),padding:const EdgeInsets.fromLTRB(16,14,16,28),children:[
   EditorialWallet(balance:wallet==null?'—':editorialMoney(wallet!['balance_kobo']),signedIn:profile!=null,onFund:profile==null?_login:_fundDialog,onPremium:()=>_push(PremiumPage(api:api,onSignIn:_signInForStudy,onWalletChanged:_loadAccount)),onHistory:history,transactions:records(wallet?['transactions'])),
   if(accountError!=null)AsyncError(accountError!,_loadAccount),
   if(pendingReference!=null)NuPanel(child:Column(children:[const Text('A payment is awaiting confirmation.'),SelectableText(pendingReference!,style:const TextStyle(fontSize:11)),TextButton(onPressed:busy?null:()=>_run(_recheck),child:const Text('Recheck payment'))])),
   EditorialProfileDetails(profile:profile,details:workspace.details,onEdit:edit),
   if(profile==null)...[const SizedBox(height:14),FilledButton(onPressed:_login,child:const Text('Sign in')),OutlinedButton(onPressed:()=>_push<bool>(NativeAuth(api,initialMode:'register')).then((ok){if(ok==true)_loadAccount();}),child:const Text('Create an account'))],
   const EditorialHeading('My account'),EditorialPanel(padding:EdgeInsets.zero,child:Column(children:[
    _row('Student details','Programme, level, centre and semester',Icons.badge_outlined,_setup),
    _row('My Courses','${workspace.courses.length} registered courses',Icons.school_outlined,_courses),
    if(profile!=null)_row('My Exam Summaries','Your central-wallet purchases',Icons.description_outlined,()=>_push(OrdersPage(api:api))),
    _row('Saved items','Your reading list',Icons.bookmark_border,_saved),
    _row('Downloads','Manage offline resources',Icons.download_outlined,()=>_push(NativeDownloads(api:api))),
    if(profile!=null)_row('Birthday','Let NOUN Update celebrate with you',Icons.cake_outlined,()=>_push(BirthdaySettings(api:api))),
    _row('Saved Motivation','Your favourite quotes',Icons.favorite_border,()=>_push(SavedMotivation(api:api))),
    if(PremiumService.instance.isPremium)_row('Profile style','Premium frame and profile appearance',Icons.auto_awesome_outlined,()=>_push(ProfileCosmeticsPage(api:api,name:'${profile!['name']}')).then((_)=>setState((){}))),
   ])),
   const EditorialHeading('Preferences'),EditorialPanel(padding:EdgeInsets.zero,child:Column(children:[
    _row('Appearance & settings','Display mode and connection',Icons.tune_rounded,settings),
    _row('Notifications','Updates and notification preferences',Icons.notifications_outlined,_openNotifications),
    _row('Refer & Earn','Your invite code and rewards',Icons.person_add_alt_outlined,_openReferrals),
    if(profile!=null)_row('Account deletion','Request deletion of your account',Icons.person_remove_outlined,_openAccountDeletion),
    _row('Security','Account and session information',Icons.lock_outline,()=>_push(const NuPage(title:'Security',child:Center(child:Padding(padding:EdgeInsets.all(24),child:Text('Your login token is stored in secure device storage. Sign out from Profile to end your session.')))))),
   ])),
   if(profile!=null)...[const SizedBox(height:16),OutlinedButton(onPressed:busy?null:()=>_run(_glassSignOut),child:const Text('Sign out'))],
   const EditorialHeading('Help & support'),_guideButton(),const WhatsAppSupport(),const EditorialPanel(child:SelectableText('NOUN Update Educational Consultant\ninfo@nounupdate.com\nWhatsApp: +234 916 627 2869\n\nIndependent student support. Not an official arm of the National Open University of Nigeria.')),
  ]);
 }
 void _walletHistory() async {
  if(!await _signInForStudy()||!mounted)return;
  final account=profile?['id']?.toString();if(account==null)return;
  await _push(WalletHistoryPage(api:api,accountId:account,initial:records(wallet?['transactions'])));
 }
 Widget _boldWallet()=>ListView(key:const PageStorageKey('wallet'),padding:const EdgeInsets.fromLTRB(16,8,16,24),children:[
  BoldBalanceStrip(balance:_walletLabel,signedIn:profile!=null,onTopUp:profile==null?_login:_fundDialog),const SizedBox(height:14),
  BoldMembershipBanner(onOpen:()=>_push(PremiumPage(api:api,onSignIn:_signInForStudy,onWalletChanged:_loadAccount))),
  if(accountError!=null)AsyncError(accountError!,_loadAccount),
  if(pendingReference!=null)NuPanel(child:Column(children:[const Text('A payment is awaiting confirmation.'),SelectableText(pendingReference!,style:const TextStyle(fontSize:11)),TextButton(onPressed:busy?null:()=>_run(_recheck),child:const Text('Recheck payment'))])),
  BoldTransactions(rows:records(wallet?['transactions']),onAll:_walletHistory),
  const BoldHeading('Your account'),BoldPanel(onTap:()=>setState(()=>tab=4),child:Row(children:[const Icon(Icons.person_outline),const SizedBox(width:10),Expanded(child:Text('Profile, purchases & preferences',style:boldText(context))),const Icon(Icons.chevron_right)])),
 ]);
 Future<void> _fundDialog() async {
  if(AppConfig.playStoreEdition||busy||_fundDialogOpen)return;
  if(profile==null){await _login();return;}
  if(pendingReference!=null){await _run(_recheck);return;}
  _fundDialogOpen=true;
  final account=profile!['id'];
  try {
    final generation=api.sessionGeneration;
    final config=_data(await api.getJson('/wallet/methods'));
    if(!mounted||generation!=api.sessionGeneration)return;
    final methods=records(config['items']);
    if(methods.isEmpty){
      final open=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Add funds'),
        content:const Text('No payment method is available in the app right now.'),actions:[
        TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Close')),
        FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Open website wallet'))]));
      if(open==true)await openContentLink(Uri.https('nounupdate.com','/wallet.php'));
      return;
    }
    final minimum=(config['minimum_kobo'] as int)~/100;
    final maximum=(config['maximum_kobo'] as int)~/100;
    final prefs=await SharedPreferences.getInstance();
    if(!mounted||generation!=api.sessionGeneration)return;
    final slot='nu_fund_$account';
    final priorAmount=prefs.getInt('${slot}_amount');
    final priorProvider=prefs.getString('${slot}_provider');
    if(priorAmount!=null&&priorAmount>=minimum&&priorAmount<=maximum)amount.text='$priorAmount';
    var provider=methods.any((gateway)=>gateway['code']==priorProvider)?priorProvider!:'${methods.first['code']}';
    final choice=await showDialog<(int,String)>(context:context,builder:(c)=>StatefulBuilder(builder:(context,update)=>AlertDialog(
      title:const Text('Add funds'),content:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:amount,keyboardType:TextInputType.number,inputFormatters:[FilteringTextInputFormatter.digitsOnly],
          decoration:InputDecoration(labelText:'Amount (₦)',helperText:'₦$minimum to ₦$maximum'),onChanged:(_)=>update((){})),
        DropdownButtonFormField<String>(initialValue:provider,isExpanded:true,decoration:const InputDecoration(labelText:'Payment method'),
          items:[for(final method in methods)DropdownMenuItem(value:'${method['code']}',child:Text('${method['name']}'))],
          onChanged:(value){if(value!=null)update(()=>provider=value);}),
      ]),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Cancel')),
        FilledButton(onPressed:widget.preview||(int.tryParse(amount.text)??0)<minimum||(int.tryParse(amount.text)??0)>maximum
          ?null:()=>Navigator.pop(c,(int.parse(amount.text),provider)),child:const Text('Continue'))],
    )));
    if(choice!=null&&mounted&&generation==api.sessionGeneration)await _run(()=>_fund(choice.$1,choice.$2));
  }catch(error){
    if(mounted)nuMessage(context,error);
  }finally{
    _fundDialogOpen=false;
  }
 }
 SupportIdentity _withSupport(Widget child)=>SupportIdentity(
  api:api,name:profile==null?null:_studentName,programme:workspace.details['Programme'],
  level:workspace.details['Level'],child:child,
 );
 Future<T?> _push<T>(Widget page,{FeatureHelp? introduction})=>pushNu<T>(context,_withSupport(page),
  introduction:introduction??(page is FeatureHelpScope?page.guide:null));
 void _openSupport([SupportContext? details])=>_push(SupportCentre(
  api:api,identity:_withSupport(const SizedBox.shrink()),details:details,
 ));
 @override Widget build(BuildContext context)=>_withSupport(Builder(builder:_portal));

 Widget _connect(double dockInset)=>ListView(
  key:const PageStorageKey('connect-tab'),
  padding:EdgeInsets.fromLTRB(15,12,15,24+dockInset),
  children:[
   const GlassHero(title:'Connect',subtitle:'NOUN students, campus updates and support',icon:Icons.forum_outlined),
   const SizedBox(height:10),
   GlassRow(icon:Icons.groups_outlined,title:'Student Community',onTap:()=>_dashboardAction('community')),
   GlassRow(icon:Icons.view_carousel_outlined,title:'Status Views',
     onTap:_openStatusViews),
   GlassRow(icon:Icons.support_agent_rounded,title:'Support Centre',onTap:()=>_openSupport()),
   GlassRow(icon:Icons.newspaper_rounded,title:'News & posts',onTap:()=>_showUpdates(null)),
   GlassRow(icon:Icons.campaign_outlined,title:'Announcements',onTap:()=>_showUpdates(PostSource.announcements)),
   GlassRow(icon:Icons.school_outlined,title:'Scholarships',onTap:()=>_showUpdates(PostSource.scholarships)),
  ],
 );
 Widget _portal(BuildContext context){
  final premium=SkinTokens.of(context).skin.isPremium;
  final appBar=_glass?(tab==0?AppBar(
   toolbarHeight:46,titleSpacing:0,automaticallyImplyLeading:false,
   actions:[IconButton(tooltip:'Search NOUN Update',onPressed:_openSearch,icon:const Icon(Icons.search)),
    const WhatsAppSupport(iconOnly:true)],
   title:DashboardHeader(
    onMenu:()=>_scaffoldKey.currentState?.openDrawer(),
    notifications:NotificationBell(updates:_published,onTap:_openNotifications,compactDot:true),
   ),
  ):AppBar(
   leading:IconButton(tooltip:'Back to Home',onPressed:()=>setState(()=>tab=0),
    icon:const Icon(Icons.chevron_left_rounded,size:28),color:Theme.of(context).colorScheme.primary),
   title:Text(switch(tab){1=>'Study',2=>'Tools',3=>_updatesSource?.label??'News & posts',8=>'Connect',6=>'Scholar AI',7=>'Academic Calendar',_=>'My Account'}),
   actions:[
    if(tab==1||tab==2||tab==3||tab==8)IconButton(tooltip:'Search NOUN Update',onPressed:_openSearch,icon:const Icon(Icons.search)),
    IconButton(tooltip:'App guide',onPressed:_openAppGuide,icon:const Icon(Icons.help_outline_rounded)),
    NotificationBell(updates:_published,onTap:_openNotifications),
   ],
  )):_tech?TechTopBar(page:tab,name:'${workspace.details['Name']??profile?['name']??'NOUN Student'}',scale:MediaQuery.textScalerOf(context).scale(14)/14,onNotifications:_openNotifications,onSettings:()=>_push(AppearanceSettings(api:api),introduction:guideForService('settings'))):_bold?BoldTopBar(page:tab,name:'${workspace.details['Name']??profile?['name']??'NOUN Student'}',textScale:MediaQuery.textScalerOf(context).scale(14)/14,onNotifications:_openNotifications,onSettings:()=>_push(AppearanceSettings(api:api),introduction:guideForService('settings'))):SkinTokens.of(context).skin==AppSkin.elegantEditorial?EditorialTopBar(page:tab,textScale:MediaQuery.textScalerOf(context).scale(14)/14,greeting:_editorialGreeting,onNotifications:_openNotifications,onSettings:()=>_push(AppearanceSettings(api:api),introduction:guideForService('settings'))):premium?PremiumTopBar(onTools:()=>setState(()=>tab=2),onRefresh:()=>_run(()async{await Future.wait([_loadAccount(),_refreshStatusUpdates()]);await _refreshTimetable();if(mounted)setState(()=>feed=_feed());}),onNotifications:_openNotifications):AppBar(backgroundColor:nuDeep,foregroundColor:Colors.white,title:Row(children:[const BrandLogo(size:38),const SizedBox(width:10),Expanded(child:FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerLeft,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('NOUN Update',style:TextStyle(fontSize:21,fontWeight:FontWeight.w800)),Text('Your academic companion',style:TextStyle(fontSize:9,color:const Color(0xffc9e9dc)))])))]),actions:[IconButton(tooltip:'Search tools',onPressed:()=>setState(()=>tab=2),icon:const Icon(Icons.search)),IconButton(tooltip:'Refresh',onPressed:()=>_run(()async{await Future.wait([_loadAccount(),_refreshStatusUpdates()]);await _refreshTimetable();if(mounted)setState(()=>feed=_feed());}),icon:const Icon(Icons.refresh,size:21)),IconButton(tooltip:'Notifications',onPressed:_openNotifications,icon:const Icon(Icons.notifications_none_rounded))]);
  if(_glass){
   return ListenableBuilder(listenable:Appearance.instance,builder:(context,_){
   // Collapse the overlay while the keyboard is present, and leave enough
   // scroll area to bring the last control clear of the floating dock.
   final keyboard=MediaQuery.viewInsetsOf(context).bottom>0;
   final translucent=Appearance.instance.transparentDock&&!keyboard&&!Appearance.instance.performanceMode;
   final dockInset=translucent?GlassDock.scrollInset(context):0.0;
   return Scaffold(key:_scaffoldKey,drawer:_glassDrawer(),appBar:appBar,extendBody:translucent,
   body:SkinBackdrop(child:SafeArea(top:false,bottom:!translucent,child:Column(children:[
    if(_offline)_networkNotice,if(busy)const LinearProgressIndicator(minHeight:2),
    Expanded(child:switch(tab){
     0=>_home(dockInset:dockInset),1=>_study(dockInset:dockInset),
     2=>_tools(dockInset:dockInset),3=>_updates(dockInset:dockInset),
     6=>ScholarStudy(nextExam:dashboardUpcomingExams(timetable,DateTime.now()).firstOrNull,
      hasCourses:workspace.courses.isNotEmpty,onOpen:_dashboardAction,bottomInset:dockInset),
     7=>NativeCalendar(api,embedded:true,initialCalendar:_dashboardCalendar,bottomInset:dockInset),
     8=>_connect(dockInset),
     _=>_profile(dockInset:dockInset),
    }),
   ]))),bottomNavigationBar:keyboard?null:GlassDock(
    translucent:translucent,
    selected:switch(tab){
     0=>GlassDockTab.home,1=>GlassDockTab.study,4=>GlassDockTab.account,
     2=>GlassDockTab.tools,3||8=>GlassDockTab.connect,_=>null,
    },
    onSelected:(destination)=>_openTab(switch(destination){
     GlassDockTab.home=>0,GlassDockTab.study=>1,GlassDockTab.account=>4,
     GlassDockTab.tools=>2,GlassDockTab.connect=>8,
    }),
   ));
   });
  }
  return Scaffold(backgroundColor:SkinTokens.of(context).skin==AppSkin.elegantEditorial?const Color(0xff003c29):premium?SkinTokens.of(context).background:nuDeep,appBar:appBar,
   body:ClipRRect(borderRadius:BorderRadius.vertical(top:Radius.circular((_bold||_tech)?0:premium?SkinTokens.of(context).radius:25)),child:SkinBackdrop(child:Column(children:[if(_offline)_networkNotice,if(busy)const LinearProgressIndicator(minHeight:2),Expanded(child:SafeArea(top:false,child:switch(tab){0=>_home(),1=>_study(),2=>_tools(),3=>_updates(),5=>_bold?_boldWallet():_profile(),_=>_profile()}))]))),
   bottomNavigationBar:_tech?TechNavigation(index:_visibleTab,onChanged:_openTab,onCourses:_courses):premium?PremiumBottomNavigation(index:_visibleTab,onChanged:_openTab):NavigationBar(height:64,selectedIndex:_visibleTab,onDestinationSelected:_openTab,destinations:[NavigationDestination(icon:const Icon(Icons.home_outlined),selectedIcon:Icon(Icons.home_rounded,color:Theme.of(context).colorScheme.primary),label:'Home'),const NavigationDestination(icon:Icon(Icons.menu_book_outlined),label:'Study'),const NavigationDestination(icon:Icon(Icons.grid_view_rounded),label:'Tools'),const NavigationDestination(icon:Icon(Icons.newspaper_outlined),label:'Updates'),const NavigationDestination(icon:Icon(Icons.person_outline_rounded),label:'Profile')]),
  );
 }
}
