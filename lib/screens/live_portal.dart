import '../widgets/glass_components.dart';
import '../widgets/glass_dock.dart';
import '../widgets/home_news_carousel.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/api_client.dart';
import '../core/notification_service.dart';
import '../core/premium_service.dart';
import '../core/profile_photo.dart';
import '../core/published_updates.dart';
import 'profile_photo.dart';
import 'native_mock.dart';
import 'native_past_questions.dart';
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
import 'native_pop_practice.dart';
import '../core/native_routes.dart';
import '../core/green_glass.dart';
import 'native_account.dart';
import 'native_notifications.dart';
import 'native_saved_resources.dart';
import 'appearance_settings.dart';
import 'student_workspace.dart';

String _money(dynamic v)=>naira(v);
Map<String,dynamic> _data(Map<String,dynamic> v)=>unpack(v);
List<Map<String,dynamic>> _items(dynamic v)=>records(v);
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
 Future<void> _workspace(String scope,{Map<String,dynamic>? bootstrapRemote})async{final request=++_workspaceLoad,generation=api.sessionGeneration;final next=StudentWorkspace(scope,api:api);await next.load(bootstrapRemote:bootstrapRemote);if(mounted&&request==_workspaceLoad&&generation==api.sessionGeneration){setState(()=>workspace=next);await _refreshTimetable();}}
 void _courses()=>pushNu(context,MyCoursesPage(workspace:workspace,openResource:(id,label)=>_service({'id':id,'label':label}))).then((_) async {if(mounted){setState((){});await _refreshTimetable();}});
 void _setup()=>pushNu(context,StudentSetup(workspace:workspace)).then((_) {if(mounted)setState((){});});
 void _saved()=>pushNu(context,NativeSavedResourcesPage(api:api,userId:profile?['id']?.toString(),onOpen:(item){
  final code='${item['course_code']??''}'.replaceAll(' ','').toUpperCase();
  if(RegExp(r'^[A-Z]{2,5}[0-9]{3}$').hasMatch(code)){
   final type=item['resource_type'];
   if(type=='course_summary'){pushNu(context,NativeSummary(api:api,code:code,signedIn:profile!=null,userId:profile?['id']?.toString()));return;}
   if(type=='course_material'){pushNu(context,SavedMaterialPage(api:api,code:code,userId:profile?['id']?.toString()));return;}
  }
  final route='${item['route']??''}'.trim();if(route.isNotEmpty)_service({'id':route,'label':'${item['title']??'Saved resource'}'});
 }));
 Widget _row(String title,String subtitle,IconData icon,VoidCallback tap)=>ListTile(leading:Icon(icon,color:Theme.of(context).colorScheme.primary),title:Text(title),subtitle:Text(subtitle),trailing:const Icon(Icons.chevron_right),onTap:tap);

 List<Map<String,dynamic>> services=[];
 Map<String,dynamic>? profile,wallet;
 int tab=0;bool busy=false,walletFundingAvailable=false;String search='',category='news';
 String? accountError,pendingReference;
 late Future<Map<String,dynamic>> feed=_feed();
 late final PublishedUpdates _published;
 Timer? _notificationPoll;
 bool _inboxOpen=false;
 PostSource? _updatesSource;
 final amount=TextEditingController(text:'1000');
 @override void initState(){
  super.initState();
  api=widget.apiClient??ApiClient();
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
    final exam=sample['next_exam'];
    if(exam is Map)timetable=TimetableSnapshot(currentPeriod:'sample',sourcePeriod:'sample',periodMismatch:false,items:[],missingCourses:[],nextExam:TimetableEntry.fromJson(Map<String,dynamic>.from(exam)));
   }
  }
  _published=PublishedUpdates(api:api,userId:profile?['id']?.toString());
  unawaited(_published.refresh(widget.preview?PublishedUpdates.homeSources:PostSource.values));
  _loadServices();
  if(!widget.preview){
   _workspace('guest');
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
   unawaited(_published.refresh(_inboxOpen?PostSource.values:PublishedUpdates.homeSources));
  });
 }
 void _refreshNotifications()=>unawaited(_published.refresh());
 bool _handleNotificationTap(){
  if(!mounted||!NotificationService.takeInboxOpen())return false;
  unawaited(_openNotifications());
  return true;
 }
 @override void dispose(){
  WidgetsBinding.instance.removeObserver(this);
  _notificationPoll?.cancel();
  NotificationService.inboxUpdates.removeListener(_refreshNotifications);
  NotificationService.inboxOpens.removeListener(_handleNotificationTap);
  _published.dispose();
  amount.dispose();_walletUpdates.dispose();photos.dispose();super.dispose();
 }
 @override void didChangeAppLifecycleState(AppLifecycleState state){
  if(widget.preview)return;
  if(state==AppLifecycleState.resumed){
   _startNotificationPoll();
   _refreshNotifications();
   if(profile!=null)_loadAccount();
  }else{
   _notificationPoll?.cancel();
  }
 }
 Future<Map<String,dynamic>> _feed()=>api.getJson('/posts/$category').then(unpack);
 Future<void> _refreshTimetable()async{
  if(widget.preview)return;
  final request=++_timetableLoad,targetWorkspace=workspace;
  if(workspace.courses.isEmpty){if(mounted)setState((){timetable=null;timetableError=null;timetableLoading=false;});return;}
  if(mounted)setState(()=>timetableLoading=true);
  try{final value=await TimetableSnapshot.fetch(api,List<String>.from(targetWorkspace.courses),faculty:targetWorkspace.details['Faculty']);if(mounted&&request==_timetableLoad&&identical(workspace,targetWorkspace))setState((){timetable=value;timetableError=null;});}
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
  if(mounted)setState(()=>services=rows.where((s)=>s['id']!='quizly').toList());
  try{final d=unpack(await api.getJson('/services'));if(mounted)setState(()=>services=records(d['items']).where((s)=>s['id']!='quizly').toList());}catch(_){/* Retain bundled directory. */}
 }
 Future<void> _loadAccount()async{if(widget.preview)return;final generation=api.sessionGeneration;try{
  if(!await api.hasSession())return;
  final b=unpack(await api.getJson('/app/bootstrap'));if(!mounted||generation!=api.sessionGeneration)return;final p=b['profile']==null?null:Map<String,dynamic>.from(b['profile'] as Map);
  final rawWorkspace=b['workspace'];
  final bootstrapWorkspace=rawWorkspace is Map?Map<String,dynamic>.from(rawWorkspace):null;
  final flags=b['feature_flags'] as Map?;
  final prefs=await SharedPreferences.getInstance();
  if(!mounted||generation!=api.sessionGeneration)return;
  unawaited(photos.sync(p?['id']?.toString(),p?['photo_revision'] as String?));
  if(p!=null){
   final scope='${p['id']}';
   await PremiumService.instance.refresh(api,scope);
   if(!mounted||generation!=api.sessionGeneration)return;
   if(workspace.scope!=scope){await _workspace(scope,bootstrapRemote:bootstrapWorkspace);}else{await workspace.load(bootstrapRemote:bootstrapWorkspace);await _refreshTimetable();}
  }
  if(mounted&&generation==api.sessionGeneration){setState((){profile=p;wallet=b['wallet']==null?null:Map<String,dynamic>.from(b['wallet'] as Map);pendingReference=p==null?null:prefs.getString('nu_pending_${p['id']}');accountError=b['wallet_warning'] as String?;walletFundingAvailable=flags?['wallet_funding']==true;photoAvailable=flags?['profile_photo']==true;});_published.setUser(p?['id']?.toString());_walletUpdates.value++;}
 }catch(e){
  if(!mounted)return;
  final currentGeneration=api.sessionGeneration;
  final hasSession=await api.hasSession();
  if(!mounted||currentGeneration!=api.sessionGeneration||(generation!=currentGeneration&&hasSession))return;
  if(e is ApiException&&e.statusCode==401){
   if(hasSession)await api.clearSession();PremiumService.instance.clear();
   unawaited(photos.sync(null,null));
   if(mounted)setState((){profile=null;wallet=null;photoAvailable=false;walletFundingAvailable=false;pendingReference=null;accountError='$e';});
   if(mounted){_published.setUser(null);_walletUpdates.value++;}
   await _workspace('guest');
  }else{setState(()=>accountError='$e');}
 }finally{
  // Renewal can expire the session while optional personalisation is loading.
  final currentGeneration=api.sessionGeneration;
  final stillSignedIn=await api.hasSession();
  if(mounted&&currentGeneration==api.sessionGeneration&&!stillSignedIn&&(profile!=null||PremiumService.instance.accountId!=null)){
   PremiumService.instance.clear();
   unawaited(photos.sync(null,null));
   setState((){profile=null;wallet=null;photoAvailable=false;walletFundingAvailable=false;pendingReference=null;accountError='Your session has expired. Please sign in again.';});
   _published.setUser(null);
   _walletUpdates.value++;
   await _workspace('guest');
  }
 }}
 Future<void> _run(Future<void> Function() action)async{if(busy)return;setState(()=>busy=true);try{await action();}catch(e){if(mounted)nuMessage(context,e);}finally{if(mounted)setState(()=>busy=false);}}
 Future<void> _login()async{if(!mounted)return;final ok=await pushNu<bool>(context,NativeAuth(api));if(ok==true)await _loadAccount();}
 Future<void> _fund() async {
  if(profile==null)return;
  final naira=int.tryParse(amount.text.trim());
  if(naira==null||naira<1)throw const ApiException('Enter a whole-naira amount.');
  final prefs=await SharedPreferences.getInstance();final slot='nu_fund_${profile!['id']}';
  String key=prefs.getString('${slot}_key')??_key();
  final oldAmount=prefs.getInt('${slot}_amount');
  if(oldAmount!=null&&oldAmount!=naira)key=_key();
  await prefs.setString('${slot}_key',key);await prefs.setInt('${slot}_amount',naira);
  final d=_data(await api.postJson('/wallet/fund',{'amount_kobo':naira*100},idempotencyKey:key));
  final ref=d['reference'] as String;
  await prefs.setString('nu_pending_${profile!['id']}',ref);
  if(mounted){setState(()=>pendingReference=ref);_walletUpdates.value++;}
  if(d['status']=='credited'){await _recheck();return;}
  if(mounted)await pushNu(context,NativeCheckout(d['authorization_url'] as String));
  await _recheck();
 }
 Future<void> _recheck() async {
  final ref=pendingReference;if(ref==null||profile==null)return;
  final d=_data(await api.postJson('/wallet/fund/$ref/verify',{}));
  if(d['status']=='credited'){
    final prefs=await SharedPreferences.getInstance();
    await prefs.remove('nu_pending_${profile!['id']}');await prefs.remove('nu_fund_${profile!['id']}_key');await prefs.remove('nu_fund_${profile!['id']}_amount');
    if(mounted)setState(()=>pendingReference=null);
  }else if(mounted){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Payment is not confirmed yet. Recheck this payment; do not pay again.')));}
  await _loadAccount();
 }
 void _service(Map<String,dynamic> s){
  final id='${s['id']}',title=serviceLabel('${s['id']}','${s['label']}');
  final route=studentRoute(id),uid=profile?['id']?.toString();
  switch(route){
   case StudentRoute.home: setState(()=>tab=0);return;
   case StudentRoute.account: setState(()=>tab=4);return;
   case StudentRoute.tools: setState((){tab=2;search='';});return;
   case StudentRoute.wallet: _openWallet();return;
   case StudentRoute.courses: _courses();return;
   case StudentRoute.feed:
    if(_glass){
     _showUpdates(PostSource.values.where((source)=>source.name==(id=='career-hub'?'career':id)).firstOrNull);
     return;
    }
    setState((){tab=3;category=id=='career-hub'?'career':id;feed=_feed();});return;
   default: break;
  }
  final page=switch(route){
   StudentRoute.materials=>MaterialLibrary(api:api,userId:uid),
   StudentRoute.studyHub=>NativeStudyHub(scope:workspace.scope,onMaterials:()=>_service({'id':'courses','label':'Course Materials'}),
    onCourses:_courses,onSaved:_saved,onFocus:()=>pushNu(context,const FocusTimer()),
    onNews:()=>pushNu(context,NuPage(title:'NOUN News and Updates',child:_glass
      ?_glassUpdatesFeed()
      :ListView(padding:const EdgeInsets.all(14),children:[_news()]))),
    onTips:()=>pushNu(context,NuPage(title:'Study Tips',child:ListView(padding:const EdgeInsets.all(14),children:[
      GlassRow(icon:Icons.computer_outlined,title:'Practise e-Exam timing',subtitle:'Try a timed mock, then review the questions you missed.',
        onTap:()=>_service({'id':'mock','label':'Mock E-Exam'})),
      GlassRow(icon:Icons.edit_note_rounded,title:'Prepare for POP',subtitle:'Write full answers by hand, then compare them with published guidance.',
        onTap:()=>_service({'id':'pop-practice','label':popTitle})),
    ]))),
    onPop:()=>_service({'id':'pop-practice','label':popTitle})),
   StudentRoute.courseSummary=>MaterialLibrary(api:api,userId:uid,summaries:true),
   StudentRoute.examSummary=>ExamShop(api:api,signedIn:profile!=null,onWallet:(){Navigator.pop(context);_openWallet();}),
   StudentRoute.timetable=>NativeTimetable(api:api,scope:workspace.scope,faculty:workspace.details['Faculty'],matric:profile?['matric_number'] as String?,courses:List<String>.from(workspace.courses),onManageCourses:(){Navigator.of(context).pop();_courses();}),
   StudentRoute.calendar=>NativeCalendar(api),StudentRoute.fees=>NativeFees(api),
   StudentRoute.pastQuestions=>NativePastQuestions(api:api),
   StudentRoute.mock=>NativeMockSetup(api:api,signedIn:profile!=null,onLogin:()async{
     await _login();return mounted&&profile!=null;
   }),
   StudentRoute.popPractice=>NativePopPractice(api:api,scope:workspace.scope,courses:workspace.courses),
   StudentRoute.cgpa=>const NativeCgpa(),StudentRoute.premium=>PremiumPage(api:api),
   StudentRoute.info=>NativeInformation(api:api,id:id,title:title),
   _=>NativeUnavailable(title),
  };
  pushNu(context,page).then((_)async{if(!mounted)return;await _loadAccount();await _refreshTimetable();});
 }
 Widget _grid(List<Map<String,dynamic>> entries,{bool compact=false})=>LayoutBuilder(builder:(context,box){
  final scale=MediaQuery.textScalerOf(context).scale(14)/14;
  final columns=compact?(_glass?(scale>=1.35?2:3):box.maxWidth>=350&&scale<1.3?5:4):(box.maxWidth>=330&&scale<1.3?3:2);
  return GridView.builder(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),itemCount:entries.length,
   gridDelegate:SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount:columns,crossAxisSpacing:compact?8:10,mainAxisSpacing:_glass&&compact?8:12,mainAxisExtent:(compact?(_glass?(box.maxWidth*.256).clamp(77.0,106.0):100):154)+math.max(0,scale-1)*78),
   itemBuilder:(c,i){final s=entries[i],id='${s['id']}';
    if(_glass&&compact){
      final tone=switch(id){
        'mock'=>const Color(0xff733ac5),
        'courses'||'pas-status'=>const Color(0xff11863a),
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
        'pas-status'=>Icons.fact_check_outlined,'project-seminar'=>Icons.border_color_rounded,_=>serviceIcon(id),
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
  if(photoAvailable){pushNu(context,ProfilePhotoPage(photos:photos,name:_studentName));}
  else{_editGlassProfile();}
 }
 void _editGlassProfile()=>pushNu(context,EditStudentProfile(name:_studentName,photos:photos,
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
    (Icons.grid_view_rounded,'All tools',()=>setState(()=>tab=2)),
    (Icons.person_outline,'My Account',()=>setState(()=>tab=4)),
    (Icons.menu_book_outlined,'My Courses',_courses),
    (Icons.account_balance_wallet_outlined,'Wallet & transactions',_openWallet),
    (Icons.campaign_outlined,'NOUN News and Updates',()=>_service({'id':'news','label':'News'})),
    (Icons.tune_rounded,'App Settings',()=>pushNu(context,AppearanceSettings(api:api))),
   ])GlassRow(icon:row.$1,title:row.$2,compact:true,onTap:(){Navigator.pop(context);row.$3();}),
   if(profile==null)GlassAction(label:'Sign in',onPressed:(){Navigator.pop(context);_login();}),
  ])));
 bool get _tech=>SkinTokens.of(context).skin==AppSkin.futureTech;
 bool get _bold=>SkinTokens.of(context).skin==AppSkin.boldPremium;
 int get _visibleTab=>tab==5&&!_bold?4:tab;
 bool get _glass=>GreenGlass.of(context)!=null;
 void _openWallet(){if(_glass){pushNu(context,NuPage(title:'Wallet & Transactions',child:_glassWallet()));}else{setState(()=>tab=_bold?5:4);}}
 String get _walletLabel=>wallet==null?'—':(_bold||_tech)?editorialMoney(wallet!['balance_kobo']):naira(wallet!['balance_kobo']);
 List<Map<String,dynamic>> get _quickServices=>[for(final id in (SkinTokens.of(context).skin==AppSkin.elegantEditorial?['past-questions','courses','personalized-timetable','result']:_bold?['fees','past-questions','mock','result']:['fees','calendar','courses','exam-summary']))...services.where((s)=>s['id']==id).take(1)];
 List<Map<String,dynamic>> get _studyServices=>services.where((s)=>['courses','course-summary','exam-summary','past-questions','mock','study-hub','pop-practice','exam-practice.html'].contains(s['id'])).toList();

 Widget _glassWallet()=>ListenableBuilder(listenable:_walletUpdates,builder:(context,_){
   final scheme=Theme.of(context).colorScheme;
   final history=records(wallet?['transactions']);
   String type(Map row)=>'${row['type']??''}'.toLowerCase();
   bool payment(Map row)=>type(row)=='debit'||'${row['service']??''}'.contains('fund');
   final items=history.where((item)=>_walletFilter==0||(_walletFilter==1?type(item)=='credit':
     _walletFilter==2?type(item)=='debit':payment(item))).toList();
   return ListView(padding:const EdgeInsets.fromLTRB(14,8,14,26),children:[
    Stack(children:[
     GlassHero(title:wallet==null?'Balance unavailable':_balanceVisible?naira(wallet!['balance_kobo']):'••••••',
       subtitle:profile==null?'Sign in to see your central wallet.':'Available wallet balance',
       artwork:wallet==null?const Icon(Icons.account_balance_wallet_rounded,color:Color(0xffffd346),size:43):const SizedBox(),
       compact:true),
     if(wallet!=null)Positioned(top:12,right:11,child:IconButton(
       tooltip:_balanceVisible?'Hide balance':'Show balance',
       onPressed:(){_balanceVisible=!_balanceVisible;_walletUpdates.value++;},
       icon:Icon(_balanceVisible?Icons.visibility_outlined:Icons.visibility_off_outlined,color:Colors.white))),
    ]),
    const SizedBox(height:12),
    if(accountError!=null)NuPanel(child:Text(accountError!)),
    if(profile==null)GlassAction(label:'Sign in',onPressed:()async{Navigator.of(context).pop();await _login();}),
    if(profile!=null)...[
     if(walletFundingAvailable)GlassAction(label:'Fund Wallet',icon:Icons.add,onPressed:busy?null:_fundDialog),
     GlassRow(icon:Icons.receipt_long_outlined,title:'Purchased Resources',subtitle:'My Exam Summaries',compact:true,
       onTap:()=>pushNu(context,OrdersPage(api:api))),
     if(pendingReference!=null)OutlinedButton(onPressed:busy?null:()=>_run(_recheck),child:const Text('Check pending payment')),
     const NuTitle('Transaction History'),
     GlassSegments(labels:const ['All','Credits','Debits','Payments'],selected:_walletFilter,
       onSelected:(i){_walletFilter=i;_walletUpdates.value++;}),
     const SizedBox(height:7),
     if(wallet!=null&&items.isEmpty)const NuPanel(child:Text('No transactions match this filter.')),
     for(final entry in items)GlassRow(icon:type(entry)=='credit'?Icons.south_west_rounded:
        type(entry)=='debit'?Icons.north_east_rounded:Icons.receipt_long_outlined,
       title:'${entry['title']??'Wallet transaction'}',subtitle:'${entry['created_at']??''}',
       compact:true,
       end:Text('${type(entry)=='credit'?'+':type(entry)=='debit'?'−':''}${naira(entry['amount_kobo'])}',
         style:TextStyle(fontSize:12,fontWeight:FontWeight.w800,
           color:type(entry)=='credit'?scheme.primary:type(entry)=='debit'?scheme.error:scheme.onSurface)),
       onTap:()=>pushNu(context,NuPage(title:'Transaction details',child:ListView(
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
 Widget _glassHome(){
  const shortcuts=[
    ('mock','Mock e-Exam'),('courses','Course Materials'),('past-questions','Past Questions'),
    ('exam-summary','Exam Summary'),('personalized-timetable','Timetable'),('study-hub','Study Hub'),
    ('pas-status','PAS Status'),('calendar','Academic Calendar'),('project-seminar','Hire a Writer'),
  ];
  final enabled={for(final row in services)row['id']:row};
  return RefreshIndicator(onRefresh:()async{
    await Future.wait([_published.refresh(),_loadAccount()]);
    await _refreshTimetable();
   },
   child:ListView(key:const PageStorageKey('glass-home'),physics:const AlwaysScrollableScrollPhysics(),
     padding:const EdgeInsets.only(bottom:20),children:[
    _homeStories(),
    Padding(padding:const EdgeInsets.fromLTRB(13,7,13,0),child:Column(
     crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    WorkspaceConflictNotice(workspace:workspace),
    BirthdayBanner(name:'${profile?['name']??'Student'}'),
    const GlassHero(title:'Prepare Smarter\nfor your POP & E-Exam',
      subtitle:'Materials · Summaries · Mock · Past Questions',artwork:BookStackArt(),compact:true),
    const SizedBox(height:8),
    _grid([for(final item in shortcuts)
      if(enabled.containsKey(item.$1)||studentRoute(item.$1)!=null)
        {...?enabled[item.$1],'id':item.$1,'label':item.$2}],compact:true),
    const SizedBox(height:12),
    GlassRow(icon:Icons.edit_note_rounded,title:popTitle,subtitle:'Pen-on-Paper · 300 level and above',
      onTap:()=>_service({'id':'pop-practice','label':popTitle})),
    GlassRow(icon:Icons.event_outlined,title:'Next examination',subtitle:_nextExamSubtitle,
      onTap:()=>_service({'id':'personalized-timetable','label':'Personalised Timetable'})),
    GlassRow(icon:Icons.school_outlined,title:'My Courses',subtitle:'${workspace.courses.length} registered courses',onTap:_courses),
    if(workspace.details.isEmpty)NuPanel(padding:0,child:_row('Set up your student details','Programme, level and study centre',Icons.badge_outlined,_setup)),
    MotivationCard(api:api,preview:widget.preview),
    ])),
  ]));
 }
 Widget _homeStories()=>ListenableBuilder(listenable:_published,builder:(context,_){
  const sources=PublishedUpdates.homeSources;
  final latest=_published.posts(sources);
  final highlights=latest.take(3).toList();
  if(highlights.isNotEmpty&&highlights.every((post)=>post.source==highlights.first.source)){
   final other=latest.where((post)=>post.source!=highlights.first.source).firstOrNull;
   if(other!=null)highlights[highlights.length-1]=other;
  }
  final hour=DateTime.now().hour;
  final firstName=(profile?['name']??workspace.details['Name']??'').toString().trim()
    .split(RegExp(r'\s+')).first;
  return HomeNewsCarousel(
   greeting:hour<12?'Good Morning':hour<18?'Good Afternoon':'Good Evening',
   firstName:firstName.isEmpty?null:firstName,
   subtitle:_studentMeta.isEmpty?'Study · Prepare · Succeed at NOUN':_studentMeta,
   posts:highlights,
   onRead:_openStory,
   onAll:_showUpdates,
   empty:_published.loading(sources)
    ?const Padding(padding:EdgeInsets.symmetric(vertical:18),child:LinearProgressIndicator(minHeight:2))
    :_published.failed(sources)
     ?AsyncError('News and posts could not load.',()=>_published.refresh(sources))
     :const GlassSurface(padding:EdgeInsets.all(12),child:Text('No published stories yet.')),
  );
 });
 void _openStory(PublishedPost post){
  unawaited(_published.markRead([post]));
  _openArticle(post.data);
 }
 void _openArticle(Map<String,dynamic> item)=>pushNu(context,ArticlePage(api:api,item:item));
 void _showUpdates([PostSource? source]){
  setState((){tab=3;_updatesSource=source;});
  _refreshNotifications();
 }
 Widget _glassUpdatesFeed({bool withFilters=false})=>ListenableBuilder(listenable:_published,builder:(context,_){
  final source=withFilters?_updatesSource:null;
  final sources=source==null?PublishedUpdates.homeSources:[source];
  final posts=_published.posts(sources);
  return RefreshIndicator(
   onRefresh:()=>_published.refresh(sources),
   child:ListView.builder(
    key:PageStorageKey('glass-updates-${source?.name??'latest'}'),
    physics:const AlwaysScrollableScrollPhysics(),
    padding:const EdgeInsets.fromLTRB(13,7,13,25),
    itemCount:posts.length+1,
    itemBuilder:(context,index){
     if(index==0)return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(withFilters)...[
       const NuTitle('News & posts',subtitle:'The latest from NOUN Update'),
       Wrap(spacing:6,children:[
        for(final option in <PostSource?>[null,...PostSource.values])ChoiceChip(
         showCheckmark:false,label:Text(option?.label??'Latest'),selected:option==source,
         onSelected:(_){if(option!=source)_showUpdates(option);}),
       ]),
      ],
      const SizedBox(height:7),
      if(posts.isEmpty&&_published.loading(sources))const LinearProgressIndicator(minHeight:2)
      else if(_published.failed(sources))AsyncError('Some stories could not load.',()=>_published.refresh(sources))
      else if(posts.isEmpty)const GlassSurface(padding:EdgeInsets.all(13),child:Text('No published stories here yet.')),
     ]);
     final post=posts[index-1];
     return Padding(padding:const EdgeInsets.only(bottom:8),
      child:PublishedStoryCard(post:post,featured:index==1,onTap:()=>_openStory(post)));
    },
   ),
  );
 });
 Widget _home(){
  if(_glass)return _glassHome();
  if(_tech)return RefreshIndicator(onRefresh:()async{await _loadAccount();await _refreshTimetable();if(mounted)setState(()=>feed=_feed());},child:TechHomeLayout(
   services:services,api:api,courses:List<String>.from(workspace.courses),balance:_walletLabel,feed:feed,examSummary:_nextExamSubtitle,
   exam:timetable?.periodMismatch==false&&timetable?.nextExam!=null?{'course_code':timetable!.nextExam!.courseCode,'course_title':timetable!.nextExam!.courseTitle,'date':timetable!.nextExam!.date,'time':timetable!.nextExam!.time,'exam_datetime':timetable!.nextExam!.examDateTime?.toIso8601String()}:null,centre:workspace.details['Study centre'],userId:profile?['id']?.toString(),preview:widget.preview,
   onOpen:_service,onCourses:_courses,onSearch:()=>setState(()=>tab=2),onFund:profile==null?_login:_fundDialog,onExam:()=>_service({'id':'personalized-timetable','label':'Personalised Timetable'}),
   onArticle:(r)=>pushNu(context,ArticlePage(api:api,item:r)),extra:[WorkspaceConflictNotice(workspace:workspace),BirthdayBanner(name:'${profile?['name']??'Student'}'),if(workspace.details.isEmpty)NuPanel(child:TextButton(onPressed:_setup,child:const Text('Set up your student details'))),MotivationCard(api:api,preview:widget.preview)]));
  if(SkinTokens.of(context).skin.isPremium){
    return RefreshIndicator(onRefresh:()async{await _loadAccount();await _refreshTimetable();if(mounted)setState(()=>feed=_feed());},child:PremiumHomeLayout(
      greeting:_greeting,meta:_meta,onTopUp:profile==null?_login:_fundDialog,importantUpdate:_bold?BoldUpdateBanner(feed:feed,onOpen:(r)=>pushNu(context,ArticlePage(api:api,item:r))):const SizedBox.shrink(),onSearch:()=>setState(()=>tab=2),nextExam:timetable?.periodMismatch==false&&timetable?.nextExam!=null?{'course_code':timetable!.nextExam!.courseCode,'course_title':timetable!.nextExam!.courseTitle,'date':timetable!.nextExam!.date,'time':timetable!.nextExam!.time,'exam_datetime':timetable!.nextExam!.examDateTime?.toIso8601String()}:null,studyCentre:workspace.details['Study centre'],continueCourse:SkinTokens.of(context).skin==AppSkin.elegantEditorial?EditorialContinueCourse(api:api,preview:widget.preview,courseCode:workspace.courses.firstOrNull,userId:profile?['id']?.toString(),onTap:_courses):_bold?BoldContinueCourse(api:api,preview:widget.preview,courseCode:workspace.courses.firstOrNull,userId:profile?['id']?.toString(),onTap:_courses):null,workspaceStatus:WorkspaceConflictNotice(workspace:workspace),nextExamSummary:_nextExamSubtitle,courseCount:workspace.courses.length,walletBalance:_walletLabel,setupNeeded:workspace.details.isEmpty,quickServices:_quickServices,
      birthday:BirthdayBanner(name:'${profile?['name']??'Student'}'),motivation:MotivationCard(api:api,preview:widget.preview),latestUpdates:_news(compact:true),
      onSetup:_setup,onCourses:_courses,onExam:()=>_service({'id':'personalized-timetable','label':'Personalised Timetable'}),onStudy:()=>setState(()=>tab=1),onWallet:_openWallet,onOpen:_service,
    ));
  }
  return RefreshIndicator(onRefresh:()async{await _loadAccount();await _refreshTimetable();if(mounted)setState(()=>feed=_feed());},child:ListView(key:const PageStorageKey('home'),padding:const EdgeInsets.fromLTRB(20,20,20,28),children:[
   Text('YOUR STUDENT DASHBOARD',style:TextStyle(fontSize:11,letterSpacing:1.5,fontWeight:FontWeight.w700,color:Theme.of(context).colorScheme.primary)),
   NuTitle(_greeting,subtitle:_meta),WorkspaceConflictNotice(workspace:workspace),BirthdayBanner(name:'${profile?['name']??'Student'}'),MotivationCard(api:api,preview:widget.preview),
   if(workspace.details.isEmpty)NuPanel(padding:0,child:_row('Make it your semester','Set up your student details',Icons.person_outline,_setup)),
   NuPanel(color:nuDeep,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('YOUR NEXT STEP',style:TextStyle(color:nuGold,fontSize:11,fontWeight:FontWeight.w800,letterSpacing:1.4)),const SizedBox(height:14),Text(workspace.courses.isEmpty?'Bring your courses together.':'Build a little progress today.',style:const TextStyle(color:Colors.white,fontSize:26,fontWeight:FontWeight.w800)),const SizedBox(height:10),Text(workspace.courses.isEmpty?'Add your registered courses to organise your study resources.':'${workspace.courses.length} courses saved. Choose a course and open its study resources.',style:const TextStyle(color:Colors.white70,height:1.5)),const SizedBox(height:18),FilledButton.icon(style:FilledButton.styleFrom(backgroundColor:nuGold,foregroundColor:nuDeep),onPressed:_courses,icon:const Icon(Icons.arrow_forward),label:Text(workspace.courses.isEmpty?'Add My Courses':'Open My Courses'))])),
   NuPanel(padding:0,child:_row('Next examination',_nextExamSubtitle,Icons.event_outlined,()=>_service({'id':'personalized-timetable','label':'Personalised Timetable'}))),
   NuTitle('Continue Studying'),NuPanel(padding:0,child:_row('Choose your next chapter','Open your course library to begin a study session.',Icons.auto_stories_outlined,()=>setState(()=>tab=1))),
   NuTitle('Your wallet'),NuPanel(padding:0,child:_row(wallet==null?'Sign in to view your balance':naira(wallet!['balance_kobo']),'One account across NOUN Update',Icons.account_balance_wallet_outlined,()=>setState(()=>tab=4))),
   NuTitle('My Courses',subtitle:'${workspace.courses.length} registered courses ${workspace.canSync?'synced with your account':'saved on this device'}'),if(workspace.courses.isNotEmpty)Wrap(spacing:8,children:[for(final c in workspace.courses.take(6))ActionChip(label:Text(c),onPressed:_courses)]),
   NuTitle('Quick access'),_grid(_quickServices,compact:true),NuTitle('Latest updates'),_news(compact:true),
  ]));
 }
 Widget _study(){
  if(_tech)return _techResources(_studyServices,true);
  if(SkinTokens.of(context).skin.isPremium){
    return PremiumStudyLayout(onSearch:()=>setState(()=>tab=2),motivation:MotivationCard(api:api,preview:widget.preview),courseCount:workspace.courses.length,services:_studyServices,onCourses:_courses,onOpen:_service,onSaved:_saved,onDownloads:()=>pushNu(context,NativeDownloads(api:api)),onFocus:()=>pushNu(context,const FocusTimer()));
  }
  return ListView(key:const PageStorageKey('study'),padding:const EdgeInsets.all(20),children:[
   const NuTitle('Study smarter',subtitle:'Your courses. Your pace. Your next step.'),const ServiceHero(title:'Make room for understanding',subtitle:'Your courses, notes and revision in one place.',icon:Icons.menu_book_rounded),
   const NuTitle('Continue Studying'),const NuPanel(child:Text('Choose a course below to open your study resources.')),NuPanel(padding:0,child:_row('My Courses','${workspace.courses.length} courses · open your course hubs',Icons.school_outlined,_courses)),
   NuTitle('Your study library'),_grid(_studyServices),NuTitle('Your collection'),NuPanel(padding:0,child:Column(children:[_row('Saved resources','Bookmarks and reading lists',Icons.bookmark_border,_saved),_row('Downloads','Offline study resources',Icons.download_outlined,()=>pushNu(context,NativeDownloads(api:api)))])),NuPanel(padding:0,child:_row('Focus timer','Make time for one focused session',Icons.timer_outlined,()=>pushNu(context,const FocusTimer()))),
  ]);
 }
 Widget _techResources(List<Map<String,dynamic>> rows,bool study)=>TechResourceLayout(services:rows,study:study,onOpen:_service,onCourses:_courses,onSearch:()=>setState(()=>tab=2),search:search,onSearchChanged:(v)=>setState(()=>search=v),pinned:workspace.pins,onUpdates:()=>setState(()=>tab=3),onTogglePin:(s)=>_run(()async{final id='${s['id']}',old=Set<String>.from(workspace.pins);if(!workspace.pins.add(id))workspace.pins.remove(id);try{await workspace.save();}catch(_){workspace.pins=old;rethrow;}if(mounted)setState((){});}));
 Widget _tools(){
  final rows=services.where((s)=>'${s['label']} ${s['group']}'.toLowerCase().contains(search.toLowerCase())&&!['news','guides','scholarships','career','blog','wallet'].contains(s['id'])).toList();
  if(_tech)return _techResources(rows,false);
  if(_bold)return BoldToolsLayout(services:rows,balance:_walletLabel,signedIn:profile!=null,transactions:records(wallet?['transactions']),onOpen:_service,
    onTopUp:profile==null?_login:_fundDialog,onPremium:()=>pushNu(context,PremiumPage(api:api)),onHistory:_walletHistory,onUpdates:()=>setState(()=>tab=3),search:search,onSearch:(v)=>setState(()=>search=v),pinned:workspace.pins,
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
 Widget _updates()=>_glass?_glassUpdatesFeed(withFilters:true):ListView(key:const PageStorageKey('updates'),padding:const EdgeInsets.all(20),children:[const NuTitle('Updates',subtitle:'Stay informed. Know what matters.'),Wrap(spacing:8,runSpacing:6,children:[for(final c in [('news','News'),('guides','Guides'),('scholarships','Scholarships'),('career','Careers')])ChoiceChip(label:Text(c.$2),selected:category==c.$1,onSelected:(_)=>setState((){category=c.$1;feed=_feed();}))]),const SizedBox(height:18),_news()]);
 Widget _news({bool compact=false})=>FutureBuilder<Map<String,dynamic>>(future:feed,builder:(context,s){
  if(s.hasError)return AsyncError('Updates could not load. Please try again.',()=>setState(()=>feed=_feed()));
  if(!s.hasData)return const Padding(padding:EdgeInsets.all(24),child:Center(child:CircularProgressIndicator()));
  final rows=records(s.data!['items']);if(rows.isEmpty)return const NuPanel(child:Text('No published updates in this category yet.'));
  if(compact&&_bold)return BoldLatestUpdate(item:rows.first,onTap:()=>pushNu(context,ArticlePage(api:api,item:rows.first)));
  if(compact&&SkinTokens.of(context).skin==AppSkin.elegantEditorial){final r=rows.first;return EditorialPanel(onTap:()=>pushNu(context,ArticlePage(api:api,item:r)),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[const Icon(Icons.campaign_rounded,color:editorialRed,size:31),const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('Latest Update',style:editorialText(context,size:13,weight:FontWeight.w700)),const SizedBox(height:5),Text('${r['title']}',maxLines:2,overflow:TextOverflow.ellipsis,style:editorialText(context,size:13)),const SizedBox(height:5),Text('Check the latest published notice.',style:editorialText(context,size:10))])),const Icon(Icons.chevron_right,color:editorialRed)]));}
  return Column(children:[for(final r in compact?rows.take(3):rows)NuPanel(padding:0,child:ListTile(contentPadding:const EdgeInsets.all(14),leading:const GlossIcon(Icons.campaign_rounded,size:44),title:Text('${r['title']}',maxLines:3,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w700,fontSize:14)),subtitle:Text('${r['published_at']}',style:const TextStyle(fontSize:11)),onTap:()=>pushNu(context,ArticlePage(api:api,item:r))))]);
 });
 Widget _notifications()=>NativeNotifications(api:api,userId:profile?['id']?.toString(),
  updates:_published,onArticle:_openArticle);
 Future<void> _openNotifications()async{
  _refreshNotifications();
  if(_inboxOpen)return;
  _inboxOpen=true;
  try{await pushNu(context,NuPage(title:'Notifications',child:_notifications()));}
  finally{_inboxOpen=false;}
 }
 Widget _standardProfile()=>ListView(key:const PageStorageKey('profile'),padding:const EdgeInsets.all(20),children:[const NuTitle('Profile',subtitle:'Your student life, organised.'),NuPanel(padding:0,child:Column(children:[_row('Student details',workspace.details['Programme']??'Programme, level, centre and semester',Icons.badge_outlined,_setup),_row('My Courses','${workspace.courses.length} registered courses',Icons.school_outlined,_courses)])),
  if(profile==null)...[const NuTitle('One account. One balance.',subtitle:'Sign in to access your central wallet, purchases and saved study progress.'),FilledButton(onPressed:_login,child:const Text('Sign in')),OutlinedButton(onPressed:()=>pushNu<bool>(context,NativeAuth(api,initialMode:'register')).then((ok){if(ok==true)_loadAccount();}),child:const Text('Create an account'))]
  else ...[
   NuPanel(child:Row(children:[PremiumProfileAvatar(name:'${profile!['name']}',size:64),const SizedBox(width:15),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('${profile!['name']}',style:const TextStyle(fontSize:21,fontWeight:FontWeight.w800)),Text('${profile!['email']}',style:const TextStyle(fontSize:12))])),IconButton(tooltip:'Edit profile',onPressed:()=>pushNu(context,NativeProfile(api:api,name:'${profile!['name']}')).then((_)=>_loadAccount()),icon:const Icon(Icons.edit_outlined))])),
   if(accountError!=null)AsyncError(accountError!,_loadAccount),
   CentralWalletCard(balance:wallet==null?'—':naira(wallet!['balance_kobo']),onFund:_glass&&!walletFundingAvailable?()=>nuMessage(context,'Wallet funding is not enabled for the app yet.'):_fundDialog,onTools:()=>setState(()=>tab=2),onHistory:()=>pushNu(context,NuPage(title:'Wallet history',child:ListView(padding:const EdgeInsets.all(18),children:[for(final t in records(wallet?['transactions']))NuPanel(child:ListTile(title:Text('${t['title']}'),subtitle:Text('${t['created_at']}'),trailing:Text(naira(t['amount_kobo'])))),if(records(wallet?['transactions']).isEmpty)const Text('No wallet transactions yet.')])))),
   NuTitle('My tools & purchases'),NuPanel(padding:0,child:Column(children:[for(final t in [('course-summary','Course Summary','Understand your course, unit by unit'),('exam-summary','Exam Summary','Focused resources for revision'),('study-hub','Study Hub','Your materials, notes and progress')])ListTile(leading:GlossIcon(serviceIcon(t.$1),color:serviceColour(t.$1),size:38),title:Text(t.$2,style:const TextStyle(fontSize:13,fontWeight:FontWeight.w800)),subtitle:Text(t.$3,style:const TextStyle(fontSize:10)),trailing:const Icon(Icons.chevron_right,size:18),onTap:()=>_service({'id':t.$1,'label':t.$2}))])),
   if(pendingReference!=null)NuPanel(child:Column(children:[const Text('A payment is awaiting confirmation.'),SelectableText(pendingReference!,style:const TextStyle(fontSize:11)),TextButton(onPressed:busy?null:()=>_run(_recheck),child:const Text('Recheck payment'))])),
   NuTitle('My account'),NuPanel(padding:0,child:Column(children:[ListTile(leading:Icon(Icons.description_outlined,color:Theme.of(context).colorScheme.primary),title:const Text('My Exam Summaries'),trailing:const Icon(Icons.chevron_right),onTap:()=>pushNu(context,OrdersPage(api:api))),ListTile(leading:Icon(Icons.person_outline,color:Theme.of(context).colorScheme.primary),title:const Text('Profile details'),trailing:const Icon(Icons.chevron_right),onTap:()=>pushNu(context,NativeProfile(api:api,name:'${profile!['name']}')).then((_)=>_loadAccount())),if(PremiumService.instance.isPremium)ListTile(leading:Icon(Icons.auto_awesome_outlined,color:Theme.of(context).colorScheme.primary),title:const Text('Profile style'),subtitle:const Text('Premium frame and profile appearance'),trailing:const Icon(Icons.chevron_right),onTap:()=>pushNu(context,ProfileCosmeticsPage(api:api,name:'${profile!['name']}')).then((_)=>setState((){})))])),
   OutlinedButton(onPressed:busy?null:()=>_run(()async{final revoked=await api.signOut();PremiumService.instance.clear();if(mounted)setState((){profile=null;wallet=null;walletFundingAvailable=false;pendingReference=null;accountError=null;});if(mounted)_published.setUser(null);await _workspace('guest');if(!revoked&&mounted)nuMessage(context,'Signed out on this device. The server could not confirm session revocation.');}),child:const Text('Sign out')),
  ],const NuTitle('Library & membership'),NuPanel(padding:0,child:Column(children:[_row('Saved items','Your reading list',Icons.bookmark_border,_saved),_row('Downloads','Manage offline resources',Icons.download_outlined,()=>pushNu(context,NativeDownloads(api:api))),_row('Premium','Membership and benefits',Icons.workspace_premium_outlined,()=>pushNu(context,PremiumPage(api:api)))])),if(profile!=null)NuPanel(padding:0,child:_row('Birthday','Let NOUN Update celebrate with you',Icons.cake_outlined,()=>pushNu(context,BirthdaySettings(api:api)).then((_){if(mounted)setState((){});}))),NuPanel(padding:0,child:_row('Saved Motivation','Your favourite quotes',Icons.favorite_border,()=>pushNu(context,SavedMotivation(api:api)))),const NuTitle('Preferences'),NuPanel(padding:0,child:ListTile(leading:const Icon(Icons.tune_rounded),title:const Text('Appearance & settings'),subtitle:const Text('Reading font, display mode and connection'),trailing:const Icon(Icons.chevron_right),onTap:()=>pushNu(context,AppearanceSettings(api:api)))),NuPanel(padding:0,child:Column(children:[_row('Notifications','Updates and notification preferences',Icons.notifications_outlined,_openNotifications),_row('Security','Account and session information',Icons.lock_outline,()=>pushNu(context,const NuPage(title:'Security',child:Center(child:Padding(padding:EdgeInsets.all(24),child:Text('Your login token is stored in secure device storage. Website passwords and payment keys are never stored in the app. Sign out from Profile to end your session.'))))))])),const NuTitle('Help & support'),const NuPanel(child:SelectableText('NOUN Update Educational Consultant\ninfo@nounupdate.com\nWhatsApp: +234 916 627 2869\n\nIndependent student support. Not an official arm of the National Open University of Nigeria.')),
  if(_glass)NuPanel(padding:0,child:Column(children:[
   _row('About NOUN Update','Who we are',Icons.info_outline,()=>_service({'id':'about','label':'About NOUN Update'})),
   _row('Privacy Policy','How your data is handled',Icons.privacy_tip_outlined,()=>_service({'id':'privacy-policy','label':'Privacy Policy'})),
   _row('Terms of Use','Using NOUN Update',Icons.gavel_outlined,()=>_service({'id':'terms-of-use','label':'Terms of Use'})),
  ])),
 ]);
 Future<void> _glassSignOut()async{
  final revoked=await api.signOut();
  PremiumService.instance.clear();
  if(!mounted)return;
  unawaited(photos.sync(null,null));
  setState((){profile=null;wallet=null;photoAvailable=false;walletFundingAvailable=false;pendingReference=null;accountError=null;});
  _published.setUser(null);
  _walletUpdates.value++;
  await _workspace('guest');
  if(!revoked&&mounted)nuMessage(context,'Signed out on this device. The server could not confirm session revocation.');
 }
 Widget _glassProfile(){
  final student=profile;
  final name='${student?['name']??'Your NOUN Update account'}';
  return ListView(key:const PageStorageKey('glass-account'),padding:const EdgeInsets.fromLTRB(13,8,13,25),children:[
   NuPanel(color:nuTint(context),padding:10,child:Row(children:[
    if(student!=null)AccountPhoto(photos:photos,name:name,size:60,camera:photoAvailable,onTap:_managePhoto)else const GlassLineIcon(Icons.person_outline_rounded,size:52),
    const SizedBox(width:11),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
     Text(name,style:const TextStyle(fontSize:17,fontWeight:FontWeight.w800)),
     const SizedBox(height:2),Text(student==null?'Sign in to sync your workspace and purchases.':_studentMeta.isEmpty?'${student['email']??''}':_studentMeta,
      style:TextStyle(fontSize:12,color:nuMuted(context))),
    ])),
    if(student!=null)IconButton(tooltip:'Edit profile',onPressed:_editGlassProfile,
     icon:const Icon(Icons.edit_outlined)),
   ])),
   if(student==null)...[
    GlassAction(label:'Sign in',onPressed:_login,icon:Icons.login_rounded),
    TextButton(onPressed:()=>pushNu<bool>(context,NativeAuth(api,initialMode:'register')).then((ok){if(ok==true)_loadAccount();}),child:const Text('Create an account')),
   ],
   if(accountError!=null)AsyncError(accountError!,_loadAccount),
   GlassRow(icon:Icons.menu_book_outlined,title:'My Courses',compact:true,onTap:_courses),
   GlassRow(icon:Icons.badge_outlined,title:'Student details',compact:true,onTap:_setup),
   if(student!=null)GlassRow(icon:Icons.shopping_bag_outlined,title:'My Exam Summaries',compact:true,onTap:()=>pushNu(context,OrdersPage(api:api))),
   GlassRow(icon:Icons.account_balance_wallet_outlined,title:'Wallet & transactions',compact:true,onTap:_openWallet),
   GlassRow(icon:Icons.bookmark_outline,title:'Saved resources',compact:true,onTap:_saved),
   GlassRow(icon:Icons.download_outlined,title:'Downloads',compact:true,onTap:()=>pushNu(context,NativeDownloads(api:api))),
   GlassRow(icon:Icons.tune_rounded,title:'App Settings',compact:true,onTap:()=>pushNu(context,AppearanceSettings(api:api))),
   GlassRow(icon:Icons.notifications_none_rounded,title:'Notifications',compact:true,onTap:_openNotifications),
   GlassRow(icon:Icons.workspace_premium_outlined,title:'Premium',compact:true,onTap:()=>pushNu(context,PremiumPage(api:api))),
   if(student!=null)GlassRow(icon:Icons.cake_outlined,title:'Birthday preferences',compact:true,onTap:()=>pushNu(context,BirthdaySettings(api:api)).then((_){if(mounted)setState((){});})),
   if(student!=null&&PremiumService.instance.isPremium)GlassRow(icon:Icons.auto_awesome_outlined,title:'Profile style',compact:true,
      onTap:()=>pushNu(context,ProfileCosmeticsPage(api:api,name:name)).then((_){if(mounted)setState((){});})),
   GlassRow(icon:Icons.favorite_border,title:'Saved Motivation',compact:true,onTap:()=>pushNu(context,SavedMotivation(api:api))),
   GlassRow(icon:Icons.support_agent_rounded,title:'Help & Support',compact:true,onTap:()=>pushNu(context,const NuPage(title:'Help & Support',
    child:Padding(padding:EdgeInsets.all(18),child:NuPanel(child:SelectableText('NOUN Update Educational Consultant\ninfo@nounupdate.com\nWhatsApp: +234 916 627 2869')))))),
   for(final item in [('about','About NOUN Update',Icons.info_outline),('privacy-policy','Privacy Policy',Icons.privacy_tip_outlined),('terms-of-use','Terms of Use',Icons.gavel_outlined)])
    GlassRow(icon:item.$3,title:item.$2,compact:true,onTap:()=>_service({'id':item.$1,'label':item.$2})),
   if(student!=null)FilledButton.icon(
    onPressed:busy?null:()=>_run(_glassSignOut),
    style:FilledButton.styleFrom(backgroundColor:Theme.of(context).colorScheme.errorContainer,
     foregroundColor:Theme.of(context).colorScheme.onErrorContainer),
    icon:const Icon(Icons.logout_rounded),label:const Text('Log out')),
  ]);
 }
 Widget _profile(){
  if(_glass)return _glassProfile();
  if(SkinTokens.of(context).skin!=AppSkin.elegantEditorial)return _standardProfile();
  void settings()=>pushNu(context,AppearanceSettings(api:api));
  void edit()=>profile==null?_setup():pushNu(context,NativeProfile(api:api,name:'${profile!['name']}')).then((_)=>_loadAccount());
  void history()=>pushNu(context,NuPage(title:'Wallet history',child:ListView(padding:const EdgeInsets.all(18),children:[for(final t in records(wallet?['transactions']))NuPanel(child:ListTile(title:Text('${t['title']}'),subtitle:Text('${t['created_at']}'),trailing:Text(naira(t['amount_kobo'])))),if(records(wallet?['transactions']).isEmpty)const Text('No wallet transactions yet.')])));
  return ListView(key:const PageStorageKey('profile'),padding:const EdgeInsets.fromLTRB(16,14,16,28),children:[
   EditorialWallet(balance:wallet==null?'—':editorialMoney(wallet!['balance_kobo']),signedIn:profile!=null,onFund:profile==null?_login:_fundDialog,onPremium:()=>pushNu(context,PremiumPage(api:api)),onHistory:history,transactions:records(wallet?['transactions'])),
   if(accountError!=null)AsyncError(accountError!,_loadAccount),
   if(pendingReference!=null)NuPanel(child:Column(children:[const Text('A payment is awaiting confirmation.'),SelectableText(pendingReference!,style:const TextStyle(fontSize:11)),TextButton(onPressed:busy?null:()=>_run(_recheck),child:const Text('Recheck payment'))])),
   EditorialProfileDetails(profile:profile,details:workspace.details,onEdit:edit),
   if(profile==null)...[const SizedBox(height:14),FilledButton(onPressed:_login,child:const Text('Sign in')),OutlinedButton(onPressed:()=>pushNu<bool>(context,NativeAuth(api,initialMode:'register')).then((ok){if(ok==true)_loadAccount();}),child:const Text('Create an account'))],
   const EditorialHeading('My account'),EditorialPanel(padding:EdgeInsets.zero,child:Column(children:[
    _row('Student details','Programme, level, centre and semester',Icons.badge_outlined,_setup),
    _row('My Courses','${workspace.courses.length} registered courses',Icons.school_outlined,_courses),
    if(profile!=null)_row('My Exam Summaries','Your central-wallet purchases',Icons.description_outlined,()=>pushNu(context,OrdersPage(api:api))),
    _row('Saved items','Your reading list',Icons.bookmark_border,_saved),
    _row('Downloads','Manage offline resources',Icons.download_outlined,()=>pushNu(context,NativeDownloads(api:api))),
    if(profile!=null)_row('Birthday','Let NOUN Update celebrate with you',Icons.cake_outlined,()=>pushNu(context,BirthdaySettings(api:api))),
    _row('Saved Motivation','Your favourite quotes',Icons.favorite_border,()=>pushNu(context,SavedMotivation(api:api))),
    if(PremiumService.instance.isPremium)_row('Profile style','Premium frame and profile appearance',Icons.auto_awesome_outlined,()=>pushNu(context,ProfileCosmeticsPage(api:api,name:'${profile!['name']}')).then((_)=>setState((){}))),
   ])),
   const EditorialHeading('Preferences'),EditorialPanel(padding:EdgeInsets.zero,child:Column(children:[
    _row('Appearance & settings','Display mode and connection',Icons.tune_rounded,settings),
    _row('Notifications','Updates and notification preferences',Icons.notifications_outlined,_openNotifications),
    _row('Security','Account and session information',Icons.lock_outline,()=>pushNu(context,const NuPage(title:'Security',child:Center(child:Padding(padding:EdgeInsets.all(24),child:Text('Your login token is stored in secure device storage. Sign out from Profile to end your session.')))))),
   ])),
   if(profile!=null)...[const SizedBox(height:16),OutlinedButton(onPressed:busy?null:()=>_run(()async{final revoked=await api.signOut();PremiumService.instance.clear();if(mounted)setState((){profile=null;wallet=null;walletFundingAvailable=false;pendingReference=null;accountError=null;});if(mounted)_published.setUser(null);await _workspace('guest');if(!revoked&&mounted)nuMessage(context,'Signed out on this device. The server could not confirm session revocation.');}),child:const Text('Sign out'))],
   const EditorialHeading('Help & support'),const EditorialPanel(child:SelectableText('NOUN Update Educational Consultant\ninfo@nounupdate.com\nWhatsApp: +234 916 627 2869\n\nIndependent student support. Not an official arm of the National Open University of Nigeria.')),
  ]);
 }
 void _walletHistory()=>pushNu(context,NuPage(title:'Wallet history',child:ListView(padding:const EdgeInsets.all(16),children:[BoldTransactions(rows:records(wallet?['transactions']),onAll:()=>Navigator.pop(context))])));
 Widget _boldWallet()=>ListView(key:const PageStorageKey('wallet'),padding:const EdgeInsets.fromLTRB(16,8,16,24),children:[
  BoldBalanceStrip(balance:_walletLabel,signedIn:profile!=null,onTopUp:profile==null?_login:_fundDialog),const SizedBox(height:14),
  BoldMembershipBanner(onOpen:()=>pushNu(context,PremiumPage(api:api))),
  if(accountError!=null)AsyncError(accountError!,_loadAccount),
  if(pendingReference!=null)NuPanel(child:Column(children:[const Text('A payment is awaiting confirmation.'),SelectableText(pendingReference!,style:const TextStyle(fontSize:11)),TextButton(onPressed:busy?null:()=>_run(_recheck),child:const Text('Recheck payment'))])),
  BoldTransactions(rows:records(wallet?['transactions']),onAll:_walletHistory),
  const BoldHeading('Your account'),BoldPanel(onTap:()=>setState(()=>tab=4),child:Row(children:[const Icon(Icons.person_outline),const SizedBox(width:10),Expanded(child:Text('Profile, purchases & preferences',style:boldText(context))),const Icon(Icons.chevron_right)])),
 ]);
 Future<void> _fundDialog()async{await showDialog<void>(context:context,builder:(c)=>AlertDialog(title:const Text('Add funds'),content:TextField(controller:amount,keyboardType:TextInputType.number,inputFormatters:[FilteringTextInputFormatter.digitsOnly],decoration:const InputDecoration(labelText:'Amount (₦)')),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Cancel')),FilledButton(onPressed:(){Navigator.pop(c);_run(_fund);},child:const Text('Continue'))]));}
 @override Widget build(BuildContext context){
  final premium=SkinTokens.of(context).skin.isPremium;
  final appBar=_glass?AppBar(
   backgroundColor:tab==0?homeMastheadColor:null,
   foregroundColor:tab==0?Colors.white:null,
   titleTextStyle:tab==0?Theme.of(context).appBarTheme.titleTextStyle?.copyWith(color:Colors.white):null,
   systemOverlayStyle:tab==0?Theme.of(context).appBarTheme.systemOverlayStyle?.copyWith(
    statusBarIconBrightness:Brightness.light,statusBarBrightness:Brightness.dark):null,
   leading:tab==0?IconButton(tooltip:'Open navigation menu',onPressed:()=>_scaffoldKey.currentState?.openDrawer(),icon:const Icon(Icons.menu_rounded)):
     IconButton(tooltip:'Back to Home',onPressed:()=>setState(()=>tab=0),icon:const Icon(Icons.arrow_back_rounded)),
   title:tab==0?const Row(mainAxisSize:MainAxisSize.min,children:[BrandLogo(size:29),SizedBox(width:7),Flexible(child:Text('NOUN Update',maxLines:1,overflow:TextOverflow.ellipsis))]):
     Text(switch(tab){1=>'Study',2=>'Tools',3=>'Updates',_=>'My Account'}),
   actions:[
    NotificationBell(updates:_published,onTap:_openNotifications,onDarkMasthead:tab==0),
    if(tab==0)Padding(padding:const EdgeInsets.only(right:5),child:Tooltip(
     message:'Open My Account',
     child:AccountPhoto(photos:photos,name:profile==null?'':_studentName,size:34,
       onTap:()=>setState(()=>tab=4)),
    )),
   ]):_tech?TechTopBar(page:tab,name:'${workspace.details['Name']??profile?['name']??'NOUN Student'}',scale:MediaQuery.textScalerOf(context).scale(14)/14,onNotifications:_openNotifications,onSettings:()=>pushNu(context,AppearanceSettings(api:api))):_bold?BoldTopBar(page:tab,name:'${workspace.details['Name']??profile?['name']??'NOUN Student'}',textScale:MediaQuery.textScalerOf(context).scale(14)/14,onNotifications:_openNotifications,onSettings:()=>pushNu(context,AppearanceSettings(api:api))):SkinTokens.of(context).skin==AppSkin.elegantEditorial?EditorialTopBar(page:tab,textScale:MediaQuery.textScalerOf(context).scale(14)/14,greeting:_editorialGreeting,onNotifications:_openNotifications,onSettings:()=>pushNu(context,AppearanceSettings(api:api))):premium?PremiumTopBar(onTools:()=>setState(()=>tab=2),onRefresh:()=>_run(()async{await _loadAccount();await _refreshTimetable();if(mounted)setState(()=>feed=_feed());}),onNotifications:_openNotifications):AppBar(backgroundColor:nuDeep,foregroundColor:Colors.white,title:Row(children:[const BrandLogo(size:38),const SizedBox(width:10),Expanded(child:FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerLeft,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('NOUN Update',style:TextStyle(fontSize:21,fontWeight:FontWeight.w800)),Text('Your academic companion',style:TextStyle(fontSize:9,color:const Color(0xffc9e9dc)))])))]),actions:[IconButton(tooltip:'Search tools',onPressed:()=>setState(()=>tab=2),icon:const Icon(Icons.search)),IconButton(tooltip:'Refresh',onPressed:()=>_run(()async{await _loadAccount();await _refreshTimetable();if(mounted)setState(()=>feed=_feed());}),icon:const Icon(Icons.refresh,size:21)),IconButton(tooltip:'Notifications',onPressed:_openNotifications,icon:const Icon(Icons.notifications_none_rounded))]);
  if(_glass){
   return Scaffold(key:_scaffoldKey,drawer:_glassDrawer(),appBar:appBar,body:SkinBackdrop(child:SafeArea(top:false,child:Column(children:[
    if(busy)const LinearProgressIndicator(minHeight:2),
    Expanded(child:switch(tab){0=>_home(),1=>_study(),2=>_tools(),3=>_updates(),_=>_profile()}),
   ]))),bottomNavigationBar:GlassDock(
    selected:switch(tab){0=>GlassDockTab.home,1=>GlassDockTab.study,4=>GlassDockTab.account,_=>null},
    onSelected:(destination){
     switch(destination){
      case GlassDockTab.home:setState(()=>tab=0);
      case GlassDockTab.courses:_courses();
      case GlassDockTab.study:setState(()=>tab=1);
      case GlassDockTab.timetable:_service({'id':'personalized-timetable','label':'Personalised Timetable'});
      case GlassDockTab.account:setState(()=>tab=4);
     }
    },
   ));
  }
  return Scaffold(backgroundColor:SkinTokens.of(context).skin==AppSkin.elegantEditorial?const Color(0xff003c29):premium?SkinTokens.of(context).background:nuDeep,appBar:appBar,
   body:ClipRRect(borderRadius:BorderRadius.vertical(top:Radius.circular((_bold||_tech)?0:premium?SkinTokens.of(context).radius:25)),child:SkinBackdrop(child:Column(children:[if(busy)const LinearProgressIndicator(minHeight:2),Expanded(child:SafeArea(top:false,child:switch(tab){0=>_home(),1=>_study(),2=>_tools(),3=>_updates(),5=>_bold?_boldWallet():_profile(),_=>_profile()}))]))),
   bottomNavigationBar:_tech?TechNavigation(index:_visibleTab,onChanged:(v)=>setState(()=>tab=v),onCourses:_courses):premium?PremiumBottomNavigation(index:_visibleTab,onChanged:(v)=>setState(()=>tab=v)):NavigationBar(height:64,selectedIndex:_visibleTab,onDestinationSelected:(v)=>setState(()=>tab=v),destinations:[NavigationDestination(icon:const Icon(Icons.home_outlined),selectedIcon:Icon(Icons.home_rounded,color:Theme.of(context).colorScheme.primary),label:'Home'),const NavigationDestination(icon:Icon(Icons.menu_book_outlined),label:'Study'),const NavigationDestination(icon:Icon(Icons.grid_view_rounded),label:'Tools'),const NavigationDestination(icon:Icon(Icons.newspaper_outlined),label:'Updates'),const NavigationDestination(icon:Icon(Icons.person_outline_rounded),label:'Profile')]),
  );
 }
}
class ArticlePage extends StatefulWidget {
 const ArticlePage({required this.api,required this.item,super.key});
 final ApiClient api;
 final Map<String,dynamic> item;
 @override State<ArticlePage> createState()=>_ArticlePageState();
}
class _ArticlePageState extends State<ArticlePage> {
 late Future<Map<String,dynamic>> _article=_load();
 Future<Map<String,dynamic>> _load()=>widget.api.getJson(
  '/posts/${widget.item['category']}/${widget.item['id']}').then(unpack);

 @override Widget build(BuildContext context)=>NuPage(
  title:'NOUN Update',
  child:FutureBuilder<Map<String,dynamic>>(
   future:_article,
   builder:(context,snapshot){
    final data=snapshot.data??widget.item;
    final url=publishedImageUrl(data['image_url'])??publishedImageUrl(widget.item['image_url']);
    final date=publishedDate(context,DateTime.tryParse('${data['published_at']??''}'));
    final content='${data['content_text']??''}'.trim();
    return ListView(padding:const EdgeInsets.fromLTRB(15,9,15,25),children:[
     if(url!=null)ClipRRect(
      borderRadius:BorderRadius.circular(15),
      child:AspectRatio(aspectRatio:1.8,child:StoryArtwork(url:url,cacheWidth:1000)),
     ),
     NuTitle('${data['title']??widget.item['title']}',subtitle:date.isEmpty?null:date),
     if(snapshot.hasError)AsyncError('The full story could not load.',()=>setState(()=>_article=_load()))
     else if(snapshot.connectionState!=ConnectionState.done)const LinearProgressIndicator(minHeight:2)
     else if(content.isNotEmpty)SelectableText(content,style:const TextStyle(fontSize:16,height:1.65))
     else Text('${widget.item['excerpt']??''}'),
    ]);
   },
  ),
 );
}
class ExamShop extends StatefulWidget {
 const ExamShop({required this.api,required this.signedIn,required this.onWallet,super.key});
 final ApiClient api;final bool signedIn;final VoidCallback onWallet;
 @override State<ExamShop> createState()=>_ExamShopState();
}
class _ExamShopState extends State<ExamShop> {
 List<Map<String,dynamic>> rows=[];final selected=<int>{};String query='';int page=1;bool more=false,busy=false;String? error;
 Map<String,dynamic>? pendingQuote;
 @override void initState(){super.initState();_load();}
 Future<void> _load({bool next=false})async{if(busy)return;setState(()=>busy=true);try{final p=next?page+1:1;final d=_data(await widget.api.getJson('/exam-summaries?q=${Uri.encodeQueryComponent(query)}&page=$p'));if(mounted)setState((){rows=next?[...rows,..._items(d['items'])]:_items(d['items']);page=p;more=d['has_more']==true;error=null;});}catch(e){if(mounted)setState(()=>error=e.toString());}finally{if(mounted)setState(()=>busy=false);}}
 Future<void> _checkout()async{
  if(!widget.signedIn){widget.onWallet();return;}if(busy)return;setState(()=>busy=true);
  try{pendingQuote??=_data(await widget.api.postJson('/exam-summaries/quote',{'file_ids':selected.toList()}));if(!mounted)return;final q=pendingQuote!;final yes=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(title:const Text('Review Exam Summary order'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[for(final i in _items(q['items']))Padding(padding:const EdgeInsets.only(bottom:8),child:Text('${i['name']} · ${_money(i['price_kobo'])}')),const Divider(),Text('Subtotal: ${_money(q['subtotal_kobo'])}'),Text('Service charge: ${_money(q['fee_kobo'])}'),const SizedBox(height:10),Text('Total: ${_money(q['total_kobo'])}',style:const TextStyle(fontWeight:FontWeight.w800))])),actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Pay from wallet'))]));if(yes!=true)return;final order=_data(await widget.api.postJson('/exam-summaries/purchase',{'quote_id':q['quote_id']},idempotencyKey:'app-${q['quote_id']}'));pendingQuote=null;selected.clear();if(mounted)await pushNu(context,OrderPage(api:widget.api,id:'${order['id']}'));}catch(e){if(e is ApiException&&e.code=='QUOTE_EXPIRED')pendingQuote=null;if(mounted)setState(()=>error=e.toString());}finally{if(mounted)setState(()=>busy=false);}
 }
 @override Widget build(BuildContext context)=>NuPage(title:'Exam Summary',child:Column(children:[Padding(padding:const EdgeInsets.all(18),child:TextField(onChanged:(v)=>query=v,onSubmitted:(_)=>_load(),decoration:InputDecoration(hintText:'Search a course or summary',prefixIcon:const Icon(Icons.search),suffixIcon:IconButton(onPressed:()=>_load(),icon:const Icon(Icons.arrow_forward))))),if(busy)const LinearProgressIndicator(),if(error!=null)Padding(padding:const EdgeInsets.all(14),child:Text(error!,style:const TextStyle(color:Colors.red))),Expanded(child:ListView(children:[for(final r in rows)CheckboxListTile(value:selected.contains((r['id'] as num).toInt()),onChanged:busy?null:(v)=>setState((){pendingQuote=null;final id=(r['id'] as num).toInt();if(v==true){selected.add(id);}else{selected.remove(id);}}),title:Text(r['name'] as String),subtitle:Text(_money(r['price_kobo'])),secondary:const GlossIcon(Icons.description_rounded,size:44,color:nuRed)),if(more)TextButton(onPressed:busy?null:()=>_load(next:true),child:const Text('Load more')),if(rows.isEmpty&&!busy)TextButton(onPressed:()=>_load(),child:const Text('No summaries loaded. Retry'))])),SafeArea(top:false,child:Padding(padding:const EdgeInsets.all(18),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[FilledButton(onPressed:busy||selected.isEmpty?null:_checkout,child:Text(widget.signedIn?'Review ${selected.length} selected':'Sign in to purchase')),TextButton(onPressed:widget.onWallet,child:const Text('Open central wallet'))])))]));
}
class OrdersPage extends StatelessWidget {
 const OrdersPage({required this.api,super.key});final ApiClient api;
 @override Widget build(BuildContext context)=>NuPage(title:'My Exam Summaries',child:FutureBuilder<Map<String,dynamic>>(future:api.getJson('/orders').then(_data),builder:(context,s){if(s.hasError)return const Center(child:Text('Unable to load purchases. Please reopen this page.'));if(!s.hasData)return const Center(child:CircularProgressIndicator());final rows=_items(s.data!['items']);if(rows.isEmpty)return const Center(child:Text('No central-wallet purchases yet.'));return ListView(children:[for(final r in rows)ListTile(leading:const GlossIcon(Icons.description_rounded,size:46,color:nuRed),title:Text('Order #${r['id']}'),subtitle:Text('${r['created_at']}'),trailing:Text(_money(r['total_kobo'])),onTap:()=>pushNu(context,OrderPage(api:api,id:'${r['id']}')))]);}));
}
class OrderPage extends StatelessWidget {
 const OrderPage({required this.api,required this.id,super.key});final ApiClient api;final String id;
 @override Widget build(BuildContext context)=>NuPage(title:'Order #$id',child:FutureBuilder<Map<String,dynamic>>(future:api.getJson('/orders/$id').then(_data),builder:(context,s){if(s.hasError)return const Center(child:Text('Unable to load this order. Please reopen it.'));if(!s.hasData)return const Center(child:CircularProgressIndicator());return ListView(padding:const EdgeInsets.all(20),children:[const Text('Your Exam Summaries',style:TextStyle(fontSize:24,fontWeight:FontWeight.w800)),const SizedBox(height:18),for(final r in _items(s.data!['items']))Card(child:ListTile(title:Text(r['name'] as String),trailing:IconButton(tooltip:'Download',icon:const Icon(Icons.download),onPressed:()async{try{final d=_data(await api.postJson('/downloads/${r['id']}',{}));if(context.mounted)await pushNu(context,NativePdf(api:api,path:d['url'] as String,title:r['name'] as String));}catch(e){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('$e')));}})))]);}));
}


