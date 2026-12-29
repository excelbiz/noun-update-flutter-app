import 'dart:async';
import 'package:noun_update_student_app/screens/student_search.dart';
import 'package:noun_update_student_app/screens/study_daily_revision.dart';
import 'package:noun_update_student_app/screens/community/community_statuses.dart';
import 'package:noun_update_student_app/screens/storage_data.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/painting.dart' show debugNetworkImageHttpClientProvider;
import 'package:flutter/rendering.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;
import 'package:noun_update_student_app/core/api_client.dart';
import 'package:noun_update_student_app/core/app_theme.dart';
import 'package:noun_update_student_app/core/appearance.dart';
import 'package:noun_update_student_app/core/green_glass.dart';
import 'package:noun_update_student_app/core/study_state_store.dart';
import 'package:noun_update_student_app/widgets/native_ui.dart';
import 'package:noun_update_student_app/widgets/glass_dock.dart';
import 'package:noun_update_student_app/widgets/academic_dashboard.dart';
import 'package:noun_update_student_app/widgets/status_updates.dart';
import 'package:noun_update_student_app/core/academic_period.dart';
import 'package:noun_update_student_app/core/website_statuses.dart';
import 'package:noun_update_student_app/screens/student_workspace.dart';
import 'package:noun_update_student_app/app/noun_update_app.dart';
import 'package:noun_update_student_app/screens/appearance_settings.dart';
import 'package:noun_update_student_app/screens/live_portal.dart';
import 'package:noun_update_student_app/screens/native_tools.dart';
import 'package:noun_update_student_app/screens/glass_welcome.dart';
import 'package:noun_update_student_app/screens/native_account.dart';
import 'package:noun_update_student_app/screens/native_mock.dart';
import 'package:noun_update_student_app/screens/native_exam_summaries.dart';
import 'package:noun_update_student_app/screens/native_past_questions.dart';
import 'package:noun_update_student_app/screens/study_tools_catalogue.dart';
import 'package:noun_update_student_app/screens/personalisation.dart';
import 'package:noun_update_student_app/widgets/study_ui.dart';
import 'package:noun_update_student_app/screens/native_notifications.dart';
import 'package:noun_update_student_app/screens/native_timetable.dart';

class CompanionPreviewApi extends ApiClient{
 @override Future<String?> coachCacheScope({bool create=false})async=>null;
 @override Future<Map<String,dynamic>> getJson(String path)async{
   if(path=='/community/statuses'){
     final now=DateTime.now().millisecondsSinceEpoch~/1000;
     return {'data':{'posting_enabled':true,'audiences':[{'id':'course-gst111','title':'GST111','kind':'course'}],
       'items':[{'id':'a'*32,'room':'course-gst111','sender_id':'2','sender':'Study partner','text':'Revision reminder','kind':'text','time':now,'expires_at':now+86400,'mine':false,'audience':'GST111'}]}};
   }
   return {'data':{'counts_ready':true,'items':[{'course':'GST111','cards':4,'mistakes':2}]}};
 }
}

class DirectoryApi extends ApiClient {
  DirectoryApi(this.services,{this.signedIn=false});
  final bool signedIn;
  final List<dynamic> services;
  @override
  Future<Map<String, dynamic>> getJson(String path) async {
    if(path=='/app/bootstrap')return {'data':{'profile':signedIn?{'id':'12','name':'Preview Student','email':'student@example.test'}:null,'wallet':signedIn?{'balance_kobo':525000,'transactions':[]}:null}};
    if(path=='/study/GST302')return {'data':{'sections':[
      for(var i=0;i<5;i++){'index':i,'module_title':'Module ${i+1}','unit_title':['Introduction to Entrepreneurship','Opportunity Identification','Business Planning','Financing New Ventures','Venture Growth and Sustainability'][i],'source_text':'Preview course content used only by the widget test fixture.'}
    ]}};
    if(path=='/posts/news')return {'data':{'items':[
      {'id':1,'category':'news','title':'TMA study reminder','excerpt':'Plan time to review your course material before assessment.','published_at':DateTime.now().toIso8601String()},
      {'id':2,'category':'news','title':'Examination preparation guide','excerpt':'Organise your revision and check your academic calendar.','published_at':DateTime.now().subtract(const Duration(days:2)).toIso8601String()},
      {'id':3,'category':'news','title':'General student update','excerpt':'Find study materials and revision resources in the app.','published_at':DateTime.now().subtract(const Duration(days:9)).toIso8601String()},
    ]}};
    return {'data': {'items': path == '/services' ? services : <dynamic>[]}};
  }
}

class SemesterDirectoryApi extends DirectoryApi {
  SemesterDirectoryApi(super.services);
  @override
  Future<Map<String,dynamic>> getJson(String path) async {
    if (path == '/semester-learning/status') {
      return {'data': {'account_id':'12','semester':'2027_1','price_kobo':700000,
        'active':false,'courses':['PHS401'],'offline_until':'2027-01-01T00:00:00Z'}};
    }
    if (path == '/semester-learning/lessons') {
      return {'data': {'semester':'2027_1','items':<dynamic>[]} };
    }
    return super.getJson(path);
  }
}

class GlassVisualApi extends DirectoryApi{
  GlassVisualApi(super.services);
  @override Future<Map<String,dynamic>> getJson(String path)async{
    if(path.startsWith('/materials?'))return {'data':{'items':[{'id':14,'course_code':'CIT411','title':'Internet Programming'}]}};
    if(path=='/calendar')return {'data':{'events':[
      {'semester':'2026_2','title':'Registration closes','start_at':'2026-11-12','category':'Registration'},
      {'semester':'2026_2','title':'E-Exam begins','start_at':'2026-11-18','category':'Examinations'},
    ]}};
    if(path.startsWith('/timetable?'))return {'data':{
      'current_period':'2026_2','source_period':'2026_2','items':[
        {'course_code':'CIT411','course_title':'Internet Programming','date':'2026-11-26','time':'9:00 AM','exam_type':'POP'},
        {'course_code':'GST302','course_title':'Business Creation and Growth','date':'2026-11-27','time':'11:00 AM','exam_type':'CBT'},
      ],
    }};
    return super.getJson(path);
  }
}

class _ReferralDirectoryApi extends DirectoryApi {
  _ReferralDirectoryApi(super.services) : super(signedIn: true);

  @override
  Future<Map<String, dynamic>> getJson(String path) async {
    if (path == '/referrals') return {'data': {'code': 'FE82453000AB', 'invite_count': 1, 'history': []}};
    return super.getJson(path);
  }
}

class ServiceBundle extends CachingAssetBundle {
  ServiceBundle(this.json);
  final String json;
  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    expect(key, 'assets/data/services.json');
    return json;
  }
  @override
  Future<ByteData> load(String key) => rootBundle.load(key);
}

class IllustratedFeedApi extends DirectoryApi {
  IllustratedFeedApi(List<dynamic> services) : super(services, signedIn: true);
  bool hasNewPost = false, offline = false, hasStatus = true;
  int newsRequests = 0;
  late final Uint8List avatar;
  static const campus = 'https://nounupdate.com/latestnews_images/campus.webp';
  static const study = 'https://nounupdate.com/blog_images/study.webp';
  final now = DateTime.now();

  @override
  Future<List<WebsiteStatus>> getWebsiteStatuses() async => [
    if (hasStatus) const WebsiteStatus(id: 'notice-1', title: 'NOUN Update',
      caption: 'Revision support is live', postedAt: '', kind: StatusMedia.text),
  ];

  @override
  Future<Map<String, dynamic>> getJson(String path) async {
    final period = AcademicPeriod.forDate(now);
    if (path == '/app/bootstrap') return {'data': {
      'profile': {'id': '12', 'name': 'Jacob', 'photo_revision': 'sample-photo'},
      'feature_flags': {'profile_photo': true},
      'wallet': {'balance_kobo': 485000, 'transactions': []},
      'workspace': {'exists': true, 'revision': 1,
        'details': {'Name': 'Jacob', 'Programme': 'B.Sc Chemistry', 'Level': '300',
          'Session': period.sessionKey, 'Semester': period.semesterLabel},
        'courses': ['CHM310', 'CHM314', 'CHM302', 'CHM306', 'GST302', 'CHM318'],
      },
    }};
    if (path == '/calendar') return {'data': {'events': [
      {'title': 'Semester examinations', 'category': 'Examinations',
        'start_at': now.subtract(const Duration(days: 10)).toIso8601String(),
        'end_at': now.add(const Duration(days: 25)).toIso8601String()},
      {'title': 'Course registration', 'category': 'Registration',
        'start_at': now.subtract(const Duration(days: 2)).toIso8601String(),
        'end_at': now.add(const Duration(days: 3)).toIso8601String()},
    ]}};
    if (path.startsWith('/timetable?')) return {'data': {
      'current_period': period.sessionKey,
      'source_period': period.sessionKey,
      'items': [
        {'course_code': 'CHM310', 'course_title': 'Organic Chemistry II',
          'time': '10:00 AM – 12:00 PM',
          'exam_datetime': now.add(const Duration(days: 12)).toIso8601String(),
          'assessment_format': 'e_exam'},
        {'course_code': 'CHM314', 'course_title': 'Physical Chemistry II',
          'time': '2:00 PM – 4:00 PM',
          'exam_datetime': now.add(const Duration(days: 15)).toIso8601String(),
          'assessment_format': 'pop'},
      ],
    }};
    final news = {
      'id': 32, 'category': 'news', 'title': 'What to check before exam week',
      'excerpt': 'Confirm your timetable and get your study materials ready for the week ahead.',
      'published_at': '2026-11-28 10:30:00', 'image_url': campus,
    };
    final announcement = {
      'id': 451, 'category': 'announcements', 'title': 'New library hours',
      'excerpt': 'The library opens at 8 am.',
      'published_at': now.toUtc().toIso8601String(),
    };
    final exam = {
      'id': 452, 'category': 'exams', 'title': 'New examination instructions',
      'published_at': now.toUtc().toIso8601String(),
    };
    if (path == '/posts/announcements') return {'data': {'items': [announcement]}};
    if (path == '/posts/announcements/451') {
      return {'data': {...announcement, 'content_text': 'Bring your student ID.'}};
    }
    if (path == '/posts/exams') return {'data': {'items': [exam]}};
    if (path == '/motivation/today') return {'data': {'quote': {
      'id': 20, 'quote': 'Progress grows with practice.', 'author': 'NOUN Update',
      'date': DateTime.now().toUtc().add(const Duration(hours: 1)).toIso8601String().substring(0,10),
    }}};
    if (path == '/posts/news') {
      newsRequests++;
      if (offline) throw const ApiException('Connection interrupted');
      return {'data': {'items': [news, {
        'id': 31, 'title': 'TMA submission dates for 300 level',
        'excerpt': 'Plan your semester around important dates.',
        'published_at': '2026-11-26 08:00:00',
      }]}};
    }
    if (path == '/posts/blog') {
      return {'data': {'items': [
        if (hasNewPost) {
          'id': 42, 'title': 'A new academic update',
          'published_at': '2026-11-28 11:00:00', 'image_url': campus,
        },
        {
          'id': 41, 'title': 'Build a study routine that works for you',
          'published_at': '2026-11-27 09:00:00', 'image_url': '/blog_images/study.webp',
        },
      ]}};
    }
    if (path == '/posts/news/32') {
      return {'data': {...news, 'body_blocks': [
        {'type':'paragraph','text':'Make a short revision plan and check your timetable.'},
        {'type':'table','caption':{'text':'Revision schedule'},'rows':[
          [{'text':'Course','header':true},{'text':'Day','header':true}],
          [{'text':'GST101'},{'text':'Monday'}],
        ]},
      ]}};
    }
    return super.getJson(path);
  }

  @override
  Future<Uint8List?> getProfilePhoto() async => avatar;
}

class _StoryClient extends Fake implements HttpClient {
  _StoryClient(this.images);
  final Map<String, Uint8List> images;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _StoryRequest(images[url.toString()]!);
}

class _StoryRequest extends Fake implements HttpClientRequest {
  _StoryRequest(this.bytes);
  final Uint8List bytes;

  @override
  Future<HttpClientResponse> close() async => _StoryResponse(bytes);
}

class _StoryResponse extends Stream<List<int>> implements HttpClientResponse {
  _StoryResponse(this.bytes);
  final Uint8List bytes;

  @override
  int get statusCode => HttpStatus.ok;
  @override
  int get contentLength => bytes.length;
  @override
  HttpClientResponseCompressionState get compressionState => HttpClientResponseCompressionState.notCompressed;
  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
      {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
    Stream<List<int>>.value(bytes).listen(onData,
      onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class StudyReviewApi extends DirectoryApi {
  StudyReviewApi(super.services);
  int courseOpens=0, examPurchases=0;
  String? pdfPath;
  @override
  Future<Uint8List> getPdf(String path) async {
    pdfPath=path;
    throw const ApiException('The test runner does not render platform PDFs.');
  }
  @override
  Future<Map<String,dynamic>> getJson(String path) async {
    if(path=='/mock/active')return {'data':{'attempt':null}};
    if(path.startsWith('/mock/courses'))return {'data':{'items':[
      {'id':4,'code':'GST101','title':'The Use of English','units':2,'available':true},
    ]}};
    if(path.startsWith('/materials'))return {'data':{'items':[
      {'id':17,'course_code':'GST101','title':'The Use of English'},
      {'id':18,'course_code':'CIT411','title':'Internet Programming'},
      {'id':19,'course_code':'MTH101','title':'Elementary Mathematics I'},
    ]}};
    if(path.startsWith('/course-summaries/catalogue'))return {'data':{'items':[
      {'course_code':'GST101','title':'Unit-by-unit revision'},
    ]}};
    if(path.startsWith('/past-questions'))return {'data':{'items':[
      {'title':'GST101 · November practice','exam':'E-Exam','period':'2026_2','pdf_path':'/past-questions/pdf?q=GST101&document=fixture'},
      {'title':'GST101 · Previous semester','exam':'E-Exam','period':'2026_1','pdf_path':'/past-questions/pdf?q=GST101&document=fixture2'},
    ]}};
    if(path.startsWith('/course-summary?'))return {'data':{'price':500,'has_access':false}};
    if(path.startsWith('/exam-summaries?'))return {'data':{'items':[
      {'id':37,'name':'GST101 Exam Summary','price_kobo':120000},
      {'id':38,'name':'CIT411 Exam Summary','price_kobo':150000},
    ]}};
    if(path.startsWith('/exam-summaries/ownership'))return {'data':{'items':[
      {'id':6,'file_id':38,'name':'CIT411 Exam Summary','reader_path':'/downloads/6'},
    ]}};
    if(path=='/orders/8')return {'data':{'items':[
      {'id':5,'name':'GST101 Exam Summary','price_kobo':120000},
    ]}};
    return super.getJson(path);
  }
  @override
  Future<Map<String,dynamic>> postJson(String path,Map<String,dynamic> body,{String? idempotencyKey}) async {
    if(path.startsWith('/course-summary?action=summarize_init')){
      courseOpens++;
      return {'data':{'last_revealed_section':-1,'sections':[
        {'index':0,'module_title':'Module 1','unit_title':'Introduction to English'},
        {'index':1,'module_title':'Module 1','unit_title':'Reading skills'},
        {'index':2,'module_title':'Module 2','unit_title':'Writing skills'},
      ]}};
    }
    if(path=='/exam-summaries/quote')return {'data':{
      'quote_id':'1234567890abcdef1234567890abcdef','fee_kobo':1800,'total_kobo':121800,
      'items':[{'name':'GST101 Exam Summary','price_kobo':120000}],
    }};
    if(path=='/exam-summaries/purchase'){examPurchases++;return {'data':{'id':8}};}
    return super.postJson(path,body,idempotencyKey:idempotencyKey);
  }
}

void main() {
  setUp(() => Appearance.instance.guidedHelp = false);
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<dynamic> services;
  setUpAll(() async {
    services = jsonDecode(File('assets/data/services.json').readAsStringSync()) as List<dynamic>;
    final font = File('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf');
    if(font.existsSync()){for(final family in ['sans-serif','Roboto']){final loader=FontLoader(family)..addFont(Future.value(ByteData.sublistView(font.readAsBytesSync())));await loader.load();}}
    for(final f in [('NUSans','NUSans-Regular.ttf'),('NUReading','NUReading.ttf')]){await (FontLoader(f.$1)..addFont(Future.value(ByteData.sublistView(File('assets/fonts/${f.$2}').readAsBytesSync())))).load();}
    final icons=File('${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if(!icons.existsSync())throw StateError('Material icon font missing from preview environment');
    await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
    await (FontLoader('packages/cupertino_icons/CupertinoIcons')
      ..addFont(rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf'))).load();
  });
  for (final scenario in [(320.0,1.0,false),(390.0,1.0,false),(430.0,1.0,false),(320.0,1.5,false),(390.0,1.0,true),(320.0,1.5,true)]) {
    final width=scenario.$1,scale=scenario.$2;final dark=scenario.$3;
    testWidgets('Native navigation and summaries fit a $width phone at text scale $scale dark=$dark', (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({Appearance.storageKey: jsonEncode({'featureIntroductions': false})});
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = DirectoryApi(services);
      final captureKey=GlobalKey();
      await tester.pumpWidget(RepaintBoundary(key:captureKey,child:MaterialApp(debugShowCheckedModeBanner:false,builder:(context,child)=>MediaQuery(data:MediaQuery.of(context).copyWith(textScaler:TextScaler.linear(scale)),child:child!),theme: buildAppTheme(brightness:dark?Brightness.dark:Brightness.light,fontFamily:dark&&width==320?'NUReading':width==430?null:'NUSans'), home: LivePortal(apiClient: api, serviceBundle: ServiceBundle(jsonEncode(services))))));
      await tester.runAsync(()async{for(final path in ['assets/images/noun_update_logo.png','assets/images/student-hero.webp']){await precacheImage(AssetImage(path),tester.element(find.byType(LivePortal)));}});
      await tester.pumpAndSettle();
      expect(find.text('YOUR STUDENT DASHBOARD'), findsOneWidget);
      if(width==390)await capture(tester,captureKey,'${dark?'dark-':''}home');
      await tester.tap(find.text('Study').last);await tester.pumpAndSettle();
      expect(find.text('Study smarter'),findsOneWidget);
      if(width==390)await capture(tester,captureKey,'${dark?'dark-':''}study');
      expect(tester.takeException(),isNull);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Tools').last);
      await tester.pumpAndSettle();
      if(width==390)await capture(tester,captureKey,'${dark?'dark-':''}tools');
      await tester.enterText(find.byType(TextField), 'summary');
      await tester.pumpAndSettle();
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Exam Summary'), 150, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(find.text('Exam Summary'), findsOneWidget);
      expect(find.text('Smart Course Summary'), findsOneWidget);
      await tester.tap(find.text('Exam Summary'));await tester.pumpAndSettle();
      expect(find.text('Open central wallet'),findsOneWidget);
      await tester.tap(find.text('Open central wallet'));await tester.pumpAndSettle();
      expect(find.text('One account. One balance.'),findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Updates').last);await tester.pumpAndSettle();
      if(width==390)await capture(tester,captureKey,'${dark?'dark-':''}updates');
      await tester.tap(find.byTooltip('Notifications').first);await tester.pumpAndSettle();
      expect(find.text('Published updates from NOUN Update'),findsOneWidget);
      if(width==390)await capture(tester,captureKey,'${dark?'dark-':''}notifications');
      expect(tester.takeException(),isNull);
      await tester.pageBack();await tester.pumpAndSettle();
      await tester.tap(find.text('Profile').last);
      await tester.pumpAndSettle();
      if(width==390)await capture(tester,captureKey,'${dark?'dark-':''}profile');
      await tester.scrollUntilVisible(find.text('Sign in'),120,scrollable:find.byType(Scrollable).first);
      expect(find.text('Sign in'), findsOneWidget);
      expect(find.text('One account. One balance.'), findsOneWidget);
      expect(find.text('₦0.00'), findsNothing);
      await tester.ensureVisible(find.text('Sign in'));await tester.tap(find.text('Sign in'));await tester.pumpAndSettle();
      expect(find.text('Welcome back!'),findsOneWidget);
      if(width==390)await capture(tester,captureKey,'${dark?'dark-':''}login');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  testWidgets('My Courses persists and opens a course hub',(tester)async{
    SharedPreferences.setMockInitialValues({Appearance.storageKey: jsonEncode({'featureIntroductions': false})});
    final workspace=StudentWorkspace('test-student');await workspace.load();
    tester.view.physicalSize=const Size(390,844);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    final key=GlobalKey();
    await tester.pumpWidget(RepaintBoundary(key:key,child:MaterialApp(debugShowCheckedModeBanner:false,theme:buildAppTheme(),home:MyCoursesPage(workspace:workspace,openResource:(_,__){}))));
    await tester.enterText(find.byType(TextField),'CIT411');
    await tester.tap(find.text('Add course'));await tester.pumpAndSettle();
    final restored=StudentWorkspace('test-student');await restored.load();expect(restored.courses,['CIT411']);
    await capture(tester,key,'my-courses');
    await tester.tap(find.text('CIT411'));await tester.pumpAndSettle();
    expect(find.text('CIT411 Course Hub'),findsOneWidget);expect(tester.takeException(),isNull);
    await capture(tester,key,'course-hub');await tester.pumpWidget(const SizedBox.shrink());
    workspace.dispose();restored.dispose();
  });
  testWidgets('Green Glass renders native Home, Study Hub and a live-theme service route',(tester)async{
    SharedPreferences.setMockInitialValues({Appearance.storageKey: jsonEncode({'featureIntroductions': false})});
    FlutterSecureStorage.setMockInitialValues({});
    await Appearance.instance.load();
    await Appearance.instance.change(mode:ThemeMode.light);
    tester.view.physicalSize=const Size(390,844);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final key=GlobalKey();
    await tester.pumpWidget(RepaintBoundary(key:key,child:NounUpdateApp(
      home:LivePortal(apiClient:SemesterDirectoryApi(services),serviceBundle:ServiceBundle(jsonEncode(services))))));
    await tester.runAsync(()=>precacheImage(const AssetImage('assets/images/noun_update_logo.png'),tester.element(find.byType(LivePortal))));
    await tester.pumpAndSettle();
    expect(GreenGlass.of(tester.element(find.byType(LivePortal))),isNotNull);
    await capture(tester,key,'green-glass-home-light');
    await Appearance.instance.change(mode:ThemeMode.dark);
    await tester.pumpAndSettle();
    await capture(tester,key,'green-glass-home-dark');
    await tester.tap(find.text('Mock E-Exam').hitTestable().first);
    await tester.pumpAndSettle();
    expect(find.byType(NativeMockSetup),findsOneWidget);
    await Appearance.instance.change(mode:ThemeMode.light);
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(find.byType(NativeMockSetup))).brightness,Brightness.light);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Study Hub').hitTestable().first);
    await tester.pumpAndSettle();
    expect(find.text('Active semester · 2027_1'),findsOneWidget);
    expect(find.text('Select my courses (1)'),findsOneWidget);
    expect(find.text('Activate Study Hub · ₦7,000'),findsOneWidget);
    await tester.ensureVisible(find.text('Study Hub activities'));
    await tester.tap(find.text('Study Hub activities'));
    await tester.pumpAndSettle();
    expect(find.text('Study with Timi'),findsOneWidget);
    await tester.ensureVisible(find.text('Daily Study Tools'));
    await tester.tap(find.text('Daily Study Tools'));
    await tester.pumpAndSettle();
    expect(find.text('Daily Study Plan'),findsOneWidget);
    await tester.runAsync(()=>precacheImage(
      const ResizeImage(AssetImage('assets/images/skins/glass-student.webp'),width:640),
      tester.element(find.text('Daily Study Plan'))));
    await tester.pumpAndSettle();
    await capture(tester,key,'green-glass-study-hub-light');
    await Appearance.instance.change(mode:ThemeMode.dark);
    await tester.pumpAndSettle();
    await capture(tester,key,'green-glass-study-hub-dark');
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('Green Glass dock navigates and respects reduced motion', (tester) async {
    SharedPreferences.setMockInitialValues({Appearance.storageKey: jsonEncode({'featureIntroductions': false})});
    FlutterSecureStorage.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(bottom: 24);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);

    final key = GlobalKey();
    final portal = LivePortal(
      apiClient: GlassVisualApi(services),
      serviceBundle: ServiceBundle(jsonEncode(services)),
      preview: true,
      previewData: const {
        'profile': {'id': '12', 'name': 'Preview Student'},
        'courses': ['CIT411'],
      },
    );
    Future<void> render({bool reduced = false, bool dark = false}) async {
      await tester.pumpWidget(RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildGreenGlass(brightness: dark ? Brightness.dark : Brightness.light),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: reduced,
              textScaler: TextScaler.linear(reduced ? 1.65 : 1),
            ),
            child: child!,
          ),
          home: portal,
        ),
      ));
      await tester.pumpAndSettle();
    }

    Finder tab(String label) => find.descendant(
      of: find.byType(GlassDock),
      matching: find.bySemanticsLabel(label),
    );
    bool isSelected(String label) => tester.getSemantics(tab(label))
        .hasFlag(ui.SemanticsFlag.isSelected);
    await render();
    expect(isSelected('Home'), isTrue);
    await capture(tester, key, 'green-glass-dock-home-light');
    await tester.tap(tab('Study'));
    await tester.pumpAndSettle();
    expect(find.text('Study smarter'), findsOneWidget);
    expect(isSelected('Study'), isTrue);
    await capture(tester, key, 'green-glass-dock-study-light');

    await tester.tap(find.text('My Courses').hitTestable().first);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'My Courses'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(isSelected('Study'), isTrue);

    await tester.tap(tab('Tools'));
    await tester.pumpAndSettle();
    expect(isSelected('Tools'), isTrue);
    await capture(tester,key,'companion-tools');
    await tester.tap(tab('Connect'));
    await tester.pumpAndSettle();
    expect(find.text('Support Centre'), findsOneWidget);
    expect(isSelected('Connect'), isTrue);
    await capture(tester,key,'companion-connect');
    await tester.tap(find.text('News & posts').last);
    await tester.pumpAndSettle();
    expect(find.text('Latest'),findsWidgets);
    expect(isSelected('Connect'),isTrue);
    await tester.tap(tab('Study'));
    await tester.pumpAndSettle();

    await render(dark: true);
    await capture(tester, key, 'green-glass-dock-study-dark');
    await Appearance.instance.setTransparentDock(true);
    await tester.pumpAndSettle();
    expect(tester.widget<GlassDock>(find.byType(GlassDock)).translucent, isTrue);
    expect(tester.widget<Scaffold>(find.byType(Scaffold).first).extendBody, isTrue);
    expect(find.descendant(of: find.byType(GlassDock), matching: find.byType(BackdropFilter)), findsOneWidget);
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
    scroll.position.jumpTo(175);
    await tester.pumpAndSettle();
    await capture(tester, key, 'green-glass-transparent-dock-dark');
    await render();
    await capture(tester, key, 'green-glass-transparent-dock-light');
    await Appearance.instance.setTransparentDock(false);
    await tester.pumpAndSettle();
    expect(tester.widget<Scaffold>(find.byType(Scaffold).first).extendBody, isFalse);
    tester.view.physicalSize = const Size(320, 690);
    await render(dark: true, reduced: true);
    final animation = tester.widgetList<AnimatedContainer>(
      find.descendant(of: find.byType(GlassDock), matching: find.byType(AnimatedContainer)),
    );
    expect(animation.every((widget) => widget.duration == Duration.zero), isTrue);

    await tester.tap(tab('Profile'));
    await tester.pumpAndSettle();
    expect(isSelected('Profile'), isTrue);
    expect(find.widgetWithText(AppBar, 'My Account'), findsOneWidget);
    await tester.tap(tab('Home'));
    await tester.pumpAndSettle();
    expect(isSelected('Home'), isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('Academic Home connects status, editorial posts, reminders and the daily quote', (tester) async {
    SharedPreferences.setMockInitialValues({
      Appearance.storageKey: jsonEncode({'featureIntroductions': false}),
      'nu-read-notices-12': ['news:31', 'announcements:451', 'exams:452'],
    });
    FlutterSecureStorage.setMockInitialValues({'noun_central_access_token': 'fixture-token'});
    await Appearance.instance.load();
    await Appearance.instance.change(mode: ThemeMode.light);
    tester.view.physicalSize = const Size(390, 897);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 20);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    final originalProvider = debugNetworkImageHttpClientProvider;
    final client = _StoryClient({
      IllustratedFeedApi.campus: File('assets/images/skins/glass-campus.webp').readAsBytesSync(),
      IllustratedFeedApi.study: File('assets/images/skins/glass-student.webp').readAsBytesSync(),
    });
    debugNetworkImageHttpClientProvider = () => client;
    final key = GlobalKey();
    final student = im.decodeWebP(client.images[IllustratedFeedApi.study]!)!;
    final api = IllustratedFeedApi(services)..avatar = im.encodeJpg(im.copyCrop(
      student, x: 308, y: 73, width: 229, height: 229,
    ));
    try {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(RepaintBoundary(key: key, child: NounUpdateApp(
        home: LivePortal(apiClient: api, serviceBundle: ServiceBundle(jsonEncode(services))),
      )));
      await tester.pumpAndSettle();
      final bell = find.byTooltip('Notifications');
      Finder shortcut(String label) => find.descendant(of: find.byType(DashboardShortcut), matching: find.text(label));
      Future<void> closeFeed() async {
        await tester.tap(find.byTooltip('Back to Home'));
        await tester.pumpAndSettle();
      }
      Finder badge(int count) => find.byWidgetPredicate((widget) =>
        widget is Semantics && widget.properties.value == '$count unread updates');
      final avatar = find.byTooltip('Open My Account');
      expect(tester.getCenter(bell).dy, lessThan(tester.getCenter(avatar).dy));
      expect(tester.getCenter(avatar).dx, lessThan(tester.getCenter(bell).dx));
      expect(find.descendant(of: avatar, matching: find.byWidgetPredicate(
        (widget) => widget is Image && widget.image is MemoryImage,
      )), findsOneWidget);
      final story = find.text('What to check before exam week');
      final general = find.text('TMA submission dates for 300 level');
      expect(find.byType(AcademicDashboard), findsOneWidget);
      expect(find.byWidgetPredicate((widget) => widget is Image && widget.image is AssetImage &&
        (widget.image as AssetImage).assetName == 'assets/images/noun_update_logo.png'), findsOneWidget);
      expect(find.text('₦4,850.00'), findsNothing);
      expect(find.byTooltip('Open wallet'), findsNothing);
      expect(find.text('Academic Phase: Examination'), findsOneWidget);
      expect(find.text('Revise CHM310'), findsOneWidget);
      final dashboardScroll = find.descendant(of: find.byType(AcademicDashboard), matching: find.byType(Scrollable)).first;
      await tester.scrollUntilVisible(find.text('E-Exam'), 110, scrollable: dashboardScroll);
      expect(find.text('E-Exam'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('POP'), 110, scrollable: dashboardScroll);
      expect(find.text('POP'), findsOneWidget);
      tester.state<ScrollableState>(dashboardScroll).position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(find.text('Upcoming Exams'), findsOneWidget);
      expect(badge(2), findsOneWidget);

      await tester.runAsync(() async {
        final context = tester.element(find.byType(LivePortal));
        for (final image in tester.widgetList<Image>(find.byType(Image))) {
          await precacheImage(image.image, context);
        }
      });
      await tester.pumpAndSettle();
      expect(find.byWidgetPredicate((widget) =>
        widget is RawImage && (widget.image?.width ?? 0) >= 180), findsAtLeastNWidgets(1));
      expect(shortcut('General News'), findsOneWidget);
      await capture(tester, key, 'academic-dashboard-light');
      await Appearance.instance.change(mode: ThemeMode.dark);
      await tester.pumpAndSettle();
      await capture(tester, key, 'academic-dashboard-dark');

      final papers = find.byTooltip('Premium Past Questions');
      await tester.scrollUntilVisible(papers, 110, scrollable: dashboardScroll);
      await tester.tap(papers);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Premium Past Questions'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      tester.state<ScrollableState>(dashboardScroll).position.jumpTo(0);
      await tester.pumpAndSettle();

      await tester.tap(shortcut('Status Views'));
      await tester.pumpAndSettle();
      expect(find.text('Community'), findsWidgets);
      await tester.tap(find.widgetWithText(Tab, 'NOUN Update'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Revision support is live').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 430));
      expect(find.byType(StatusViewer), findsOneWidget);
      expect(find.descendant(of: find.byType(StatusViewer), matching: find.text('Revision support is live')), findsOneWidget);
      await tester.tap(find.byTooltip('Close status'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(shortcut('Announcement Posts'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Announcement Posts'), findsOneWidget);
      expect(find.text('New examination instructions'), findsNothing);
      await tester.tap(find.text('New library hours'));
      await tester.pumpAndSettle();
      expect(find.text('Bring your student ID.'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await closeFeed();

      await tester.tap(shortcut('General News'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'General News'), findsOneWidget);
      expect(general, findsOneWidget);
      expect(story, findsNothing);
      await closeFeed();

      await tester.tap(shortcut('Exam Posts'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Exam Posts'), findsOneWidget);
      expect(find.text('New examination instructions'), findsOneWidget);
      await tester.scrollUntilVisible(story, 120, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      await tester.tap(story.hitTestable());
      await tester.pumpAndSettle();
      expect(find.byType(ArticlePage), findsOneWidget);
      expect(find.text('Make a short revision plan and check your timetable.'), findsOneWidget);
      expect(find.text('Revision schedule'), findsOneWidget);
      expect(find.text('Monday'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await closeFeed();
      expect(badge(1), findsOneWidget);

      await tester.tap(shortcut('Reminders'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Reminders'), findsOneWidget);
      expect(find.text('Next exam · CHM310'), findsOneWidget);
      expect(find.text('Course registration closes'), findsOneWidget);
      await tester.tap(find.text('Add reminder'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'Review test notes');
      await tester.tap(find.text('Save reminder'));
      await tester.pumpAndSettle();
      expect(find.text('Review test notes'), findsOneWidget);
      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      expect(find.textContaining('Completed ·'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(shortcut('Reminders'));
      await tester.pumpAndSettle();
      expect(find.text('Review test notes'), findsOneWidget);
      expect(find.textContaining('Completed ·'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(bell);
      await tester.pumpAndSettle();
      expect(find.text('1 unread update'), findsOneWidget);
      await tester.tap(find.text('Mark all read'));
      await tester.pumpAndSettle();
      expect(find.text('0 unread updates'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.notifications_none_rounded), findsOneWidget);
      expect((await SharedPreferences.getInstance()).getStringList('nu-read-notices-12'),
        unorderedEquals(['news:31', 'news:32', 'blog:41', 'announcements:451', 'exams:452']));

      api.offline = true;
      api.hasNewPost = true;
      api.hasStatus = false;
      final requests = api.newsRequests;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 61));
      expect(api.newsRequests, requests);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(badge(1), findsOneWidget);
      await tester.tap(shortcut('Status Views'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(Tab, 'NOUN Update'));
      await tester.pumpAndSettle();
      expect(find.text('No active status updates'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      // A failed fetch does not discard the cached news.
      await tester.scrollUntilVisible(general, 130, scrollable: find.byType(Scrollable).first);
      expect(general, findsOneWidget);
      await tester.scrollUntilVisible(find.text('Quote of the Day'), 130, scrollable: find.byType(Scrollable).first);
      expect(find.text('“Progress grows with practice.”'), findsOneWidget);
      expect(find.byTooltip('Quote actions'), findsOneWidget);

      api.offline = false;
      final resumedRequests = api.newsRequests;
      await tester.pump(const Duration(seconds: 61));
      await tester.pumpAndSettle();
      expect(api.newsRequests, greaterThan(resumedRequests));
      tester.view.physicalSize = const Size(320, 710);
      tester.platformDispatcher.textScaleFactorTestValue = 1.65;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(general, 130, scrollable: find.byType(Scrollable).first);
      expect(general, findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      debugNetworkImageHttpClientProvider = originalProvider;
    }
  });
  testWidgets('Green Glass welcome completes once and persists on relaunch',(tester)async{
    SharedPreferences.setMockInitialValues({Appearance.storageKey: jsonEncode({'featureIntroductions': false})});
    tester.view.physicalSize=const Size(390,844);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    final key=GlobalKey();
    Widget app()=>RepaintBoundary(key:key,child:MaterialApp(debugShowCheckedModeBanner:false,theme:buildGreenGlass(),
      home:const GlassWelcomeGate(home:Scaffold(body:Text('Dashboard ready')))));
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.runAsync(()async{
      final context=tester.element(find.byType(GlassWelcomeGate));
      await precacheImage(const AssetImage('assets/images/noun_update_logo.png'),context);
      if(context.mounted)await precacheImage(const ResizeImage(AssetImage('assets/images/skins/glass-campus.webp'),width:880),context);
    });
    await tester.pumpAndSettle();
    expect(find.text('NOUN Update'),findsOneWidget);
    await capture(tester,key,'green-glass-welcome');
    await tester.ensureVisible(find.text('Next'));
    await tester.tap(find.text('Next'));await tester.pumpAndSettle();
    expect(find.text('All your NOUN study tools'),findsOneWidget);
    await capture(tester,key,'green-glass-onboarding');
    await tester.ensureVisible(find.text('Get started'));
    await tester.tap(find.text('Get started'));await tester.pumpAndSettle();
    expect(find.text('Dashboard ready'),findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());await tester.pumpAndSettle();
    await tester.pumpWidget(app());await tester.pumpAndSettle();
    expect(find.text('Dashboard ready'),findsOneWidget);
  });
  for(final dark in [false,true]){
    testWidgets('The branded production splash hands off to the next native screen, dark=$dark',(tester)async{
      tester.view.physicalSize=const Size(390,844);tester.view.devicePixelRatio=1;
      addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
      final key=GlobalKey();
      await tester.pumpWidget(RepaintBoundary(key:key,child:MaterialApp(
        theme:buildGreenGlass(brightness:dark?Brightness.dark:Brightness.light),
        debugShowCheckedModeBanner:false,home:const GlassWelcomeGate(autoLaunch:true,home:Text('Native home ready')))));
      await tester.runAsync(()async{
        final context=tester.element(find.byType(GlassWelcomeGate));
        await precacheImage(const AssetImage('assets/images/noun_update_logo.png'),context);
        await precacheImage(const ResizeImage(AssetImage('assets/images/skins/glass-campus.webp'),width:880),context);
      });
      await tester.pump();
      expect(find.text('Excellence in Your Academics'),findsOneWidget);
      await capture(tester,key,'green-glass-splash-${dark?'dark':'light'}');
      await tester.pump(const Duration(milliseconds:1600));await tester.pumpAndSettle();
      expect(find.text('Native home ready'),findsOneWidget);
      expect(tester.takeException(),isNull);
    });
  }
  for(final (width,scaling) in [(320.0,1.5),(360.0,1.0),(375.0,1.0),(390.0,1.0),(412.0,1.0),(430.0,1.0)]){
    testWidgets('Green Glass inner routes fit at $width with $scaling text',(tester)async{
      SharedPreferences.setMockInitialValues({Appearance.storageKey: jsonEncode({'featureIntroductions': false})});
      FlutterSecureStorage.setMockInitialValues({});
      tester.view.physicalSize=Size(width,844);tester.view.devicePixelRatio=1;
      addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
      final workspace=StudentWorkspace('glass-test',api:GlassVisualApi(services))
        ..courses=['CIT411','GST302']
        ..details={'Programme':'BSc Computer Science','Faculty':'Faculty of Computing'};
      addTearDown(workspace.dispose);
      final reading=StudyStateStore(api:workspace.api,courseCode:'CIT411');
      expect(await reading.cachedProgress(),isNull);
      await reading.rememberUnitCount(4);
      await reading.save({0,1,2},'');
      expect(await reading.cachedProgress(),.75);
      expect(await StudyStateStore(api:workspace.api,courseCode:'CIT411',userId:'other').cachedProgress(),isNull);
      final key=GlobalKey();
      Future<void> render(Widget screen,String name)async{
        final host=RepaintBoundary(key:key,child:MaterialApp(debugShowCheckedModeBanner:false,theme:buildGreenGlass(),darkTheme:buildGreenGlass(brightness:Brightness.dark),
          themeMode:ThemeMode.light,builder:(context,child)=>MediaQuery(
            data:MediaQuery.of(context).copyWith(textScaler:TextScaler.linear(scaling)),child:child!),home:screen));
        await tester.pumpWidget(host);await tester.pumpAndSettle();
        if(screen is NativeAuth){
          await tester.runAsync(()=>precacheImage(const AssetImage('assets/images/noun_update_logo.png'),tester.element(find.byType(NativeAuth))));
          await tester.pumpAndSettle();
        }
        if(screen is MyCoursesPage)expect(find.text('75%'),scaling==1?findsOneWidget:findsNothing);
        expect(tester.takeException(),isNull,reason:name);
        if(width==390)await capture(tester,key,'green-glass-$name-light');
        if(screen is GlassCourseOverview) {
          await tester.tap(find.text('Materials'));
          await tester.pumpAndSettle();
          expect(find.text('Open in Reader'),findsOneWidget);
          if(width==390)await capture(tester,key,'green-glass-course-material-light');
          await tester.tap(find.text('Overview'));
          await tester.pumpAndSettle();
        }
        await tester.pumpWidget(RepaintBoundary(key:key,child:MaterialApp(debugShowCheckedModeBanner:false,
          theme:buildGreenGlass(brightness:Brightness.dark),builder:(context,child)=>MediaQuery(
            data:MediaQuery.of(context).copyWith(textScaler:TextScaler.linear(scaling)),child:child!),home:screen)));
        await tester.pumpAndSettle();
        expect(tester.takeException(),isNull,reason:'$name dark');
        if(width==390)await capture(tester,key,'green-glass-$name-dark');
        await tester.pumpWidget(const SizedBox.shrink());await tester.pumpAndSettle();
      }
      await render(NativeAuth(workspace.api),'login');
      await render(MyCoursesPage(workspace:workspace,openResource:(_,__){}),'registered');
      await render(GlassCourseOverview(api:workspace.api,code:'CIT411',programme:workspace.details['Programme'],
        faculty:workspace.details['Faculty'],openResource:(_,__){}),'course-overview');
      await render(NativeTimetable(api:workspace.api,courses:workspace.courses,onManageCourses:(){}),'timetable');
      await render(NativeCalendar(workspace.api),'calendar');
      await render(NuPage(title:'Notifications',child:NativeNotifications(api:workspace.api,onArticle:(_){})),'inbox');
    });
  }
  testWidgets('Green Glass account opens the native wallet in both appearances',(tester)async{
    SharedPreferences.setMockInitialValues({Appearance.storageKey: jsonEncode({'featureIntroductions': false})});
    FlutterSecureStorage.setMockInitialValues({});
    await Appearance.instance.load();
    await Appearance.instance.change(mode:ThemeMode.light);
    tester.view.physicalSize=const Size(390,844);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    final key=GlobalKey();
    await tester.pumpWidget(RepaintBoundary(key:key,child:NounUpdateApp(home:LivePortal(
      apiClient:GlassVisualApi(services),serviceBundle:ServiceBundle(jsonEncode(services)),preview:true,previewData:const{
        'profile':{'id':'12','name':'Preview Student','email':'student@example.test','matric_number':'NOU000000000'},
        'details':{'Programme':'BSc Computer Science','Faculty':'Faculty of Computing'},
        'wallet':{'balance_kobo':250000,'transactions':[
          {'title':'Wallet funding','amount_kobo':350000,'created_at':'19 Nov 2026'},
          {'title':'Exam Summary','amount_kobo':-100000,'created_at':'18 Nov 2026'},
        ]},
      }))));
    await tester.runAsync(()=>precacheImage(const AssetImage('assets/images/noun_update_logo.png'),tester.element(find.byType(LivePortal))));
    await tester.pumpAndSettle();
    await capture(tester,key,'green-glass-dashboard-signed-in-light');
    await Appearance.instance.change(mode:ThemeMode.dark);await tester.pumpAndSettle();
    await capture(tester,key,'green-glass-dashboard-signed-in-dark');
    await Appearance.instance.change(mode:ThemeMode.light);await tester.pumpAndSettle();
    await tester.tap(find.text('Profile'));await tester.pumpAndSettle();
    expect(find.text('Preview Student'),findsOneWidget);
    await capture(tester,key,'green-glass-account-light');
    await Appearance.instance.change(mode:ThemeMode.dark);await tester.pumpAndSettle();
    await capture(tester,key,'green-glass-account-dark');
    await tester.tap(find.text('Wallet & transactions'));await tester.pumpAndSettle();
    expect(find.text('₦2500.00'),findsOneWidget);
    await capture(tester,key,'green-glass-wallet-dark');
    await Appearance.instance.change(mode:ThemeMode.light);await tester.pumpAndSettle();
    await capture(tester,key,'green-glass-wallet-light');
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('Refer & Earn opens on the existing account without showing sign-in again', (tester) async {
    FlutterSecureStorage.setMockInitialValues({'noun_central_access_token': 'fixture-token'});
    SharedPreferences.setMockInitialValues({Appearance.storageKey: jsonEncode({'featureIntroductions': false})});
    await Appearance.instance.load();
    await Appearance.instance.change(mode: ThemeMode.light);
    tester.view.physicalSize = const Size(420, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(NounUpdateApp(home: LivePortal(apiClient: _ReferralDirectoryApi(services),
      serviceBundle: ServiceBundle(jsonEncode(services)))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profile').last);
    await tester.pumpAndSettle();
    final referral = find.text('Refer & Earn');
    await tester.scrollUntilVisible(referral, 160, scrollable: find.byType(Scrollable).first);
    await tester.tap(referral.hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Invite a NOUN student'), findsOneWidget);
    expect(find.text('FE82453000AB'), findsOneWidget);
    expect(find.byType(NativeAuth), findsNothing);
  });
  testWidgets('Appearance applies immediately and survives a reload',(tester)async{
    SharedPreferences.setMockInitialValues({Appearance.storageKey: jsonEncode({'featureIntroductions': false})});await Appearance.instance.load();
    tester.view.physicalSize=const Size(390,844);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    final key=GlobalKey();
    await tester.pumpWidget(RepaintBoundary(key:key,child:NounUpdateApp(home:AppearanceSettings(api:DirectoryApi(services)))));await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mode-dark')));await tester.pumpAndSettle();
    expect(Theme.of(tester.element(find.byType(AppearanceSettings))).brightness,Brightness.dark);
    await tester.scrollUntilVisible(find.text('Classic serif'),150,scrollable:find.byType(Scrollable).first);await Scrollable.ensureVisible(tester.element(find.text('Classic serif')),alignment:0.5);await tester.pumpAndSettle();await tester.tap(find.text('Classic serif').hitTestable());await tester.pumpAndSettle();
    expect(Theme.of(tester.element(find.byType(AppearanceSettings))).textTheme.bodyMedium?.fontFamily,'NUReading');
    final restored=Appearance();await restored.load();expect(restored.mode,ThemeMode.dark);expect(restored.font,'Classic serif');expect(find.text('Accent colour'),findsNothing);restored.dispose();
    await tester.drag(find.byType(ListView).first,const Offset(0,1000));await tester.pumpAndSettle();
    expect(tester.takeException(),isNull);await capture(tester,key,'settings-dark-serif');
    await Appearance.instance.change(mode:ThemeMode.light,font:'Modern sans',accent:'Emerald');await tester.pumpAndSettle();
    await capture(tester,key,'settings-light');
    await Appearance.instance.change(textSize:'Extra Large');await tester.pumpAndSettle();
    expect(tester.takeException(),isNull);
    await Appearance.instance.change(textSize:'Default');await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('Course layout and signed-in wallet render with fixture data',(tester)async{
    FlutterSecureStorage.setMockInitialValues({'noun_central_access_token':'fixture-token'});
    SharedPreferences.setMockInitialValues({Appearance.storageKey: jsonEncode({'featureIntroductions': false})});
    tester.view.physicalSize=const Size(390,844);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    final key=GlobalKey(),api=DirectoryApi(services,signedIn:true);
    await tester.pumpWidget(RepaintBoundary(key:key,child:MaterialApp(debugShowCheckedModeBanner:false,theme:buildAppTheme(),home:LivePortal(apiClient:api,serviceBundle:ServiceBundle(jsonEncode(services))))));
    await tester.pumpAndSettle();await tester.tap(find.text('Profile').last);await tester.pumpAndSettle();
    expect(find.text('₦5250.00'),findsOneWidget);expect(tester.takeException(),isNull);
    await capture(tester,key,'wallet');
    await tester.pumpWidget(RepaintBoundary(key:key,child:MaterialApp(debugShowCheckedModeBanner:false,theme:buildAppTheme(),home:NativeStudy(api:api,row:const {'id':1,'course_code':'GST302','title':'Entrepreneurship'}))));
    await tester.pumpAndSettle();expect(find.text('Introduction to Entrepreneurship'),findsOneWidget);
    expect(tester.takeException(),isNull);await capture(tester,key,'study-course');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Green Glass study pages show the source catalogues and confirm wallet actions', (tester) async {
    SharedPreferences.setMockInitialValues({Appearance.storageKey: jsonEncode({'featureIntroductions': false})});
    FlutterSecureStorage.setMockInitialValues({});
    tester.view.physicalSize=const Size(390,844);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final api = StudyReviewApi(services);
    final key = GlobalKey();
    Future<void> show(Widget page,String name,{bool dark = false}) async {
      await tester.pumpWidget(RepaintBoundary(key:key,child:MaterialApp(
        key:ValueKey(name),debugShowCheckedModeBanner:false,
        theme:buildGreenGlass(brightness:dark?Brightness.dark:Brightness.light),
        home:page,
      )));
      await tester.pumpAndSettle();
      expect(tester.takeException(),isNull);
      await capture(tester,key,name);
    }

    final preview=CompanionPreviewApi();
    await show(CommunityStatusViews(api:preview,accountId:'1',official:Future.value([])),'companion-status');
    expect(find.text('Study partner'),findsOneWidget);
    await show(DailyRevisionPlan(api:preview,onCourse:(_)async{}),'companion-revision');
    expect(find.text('GST111 · 4 due flashcards'),findsOneWidget);
    await show(StudentSearch(api:preview,scope:'guest',courses:const ['GST111','CIT101'],services:const [],posts:const [],
      onOpen:(_){},onPost:(_){},onMaterial:(_,__){},onSummary:(_){},onPaper:(_){},onSaved:(){},onStorage:(){},onCourse:(_){}),'companion-search');
    await show(StorageDataPage(api:preview,measure:()async=>[0,0]),'companion-storage');
    await show(const FocusTimer(minutes:15),'companion-focus');
    await show(NativeMockSetup(api:api,signedIn:true,onLogin:()async=>true),'inside-mock');
    await tester.tap(find.text('Choose a course'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('GST101'));
    await tester.pumpAndSettle();
    expect(find.text('GST101 · The Use of English'),findsOneWidget);

    await show(MaterialLibrary(api:api),'inside-materials');
    expect(find.byType(PdfFileBadge),findsNWidgets(3));
    await tester.tap(find.text('GST101'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(NativePdf),findsOneWidget);
    expect(tester.widget<NativePdf>(find.byType(NativePdf)).path,'/materials/17/pdf');

    await show(NativePastQuestions(api:api,course:'GST 101'),'inside-past-questions',dark:true);
    expect(find.text('GST101 · November practice'),findsOneWidget);

    await show(MaterialLibrary(api:api,summaries:true,userId:'12'),'inside-course-catalogue');
    await tester.tap(find.text('GST101'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open Smart Course Summary'));
    await tester.pumpAndSettle();
    expect(api.courseOpens,0);
    await tester.tap(find.text('Confirm and open'));
    await tester.pumpAndSettle();
    expect(api.courseOpens,1);
    expect(find.text('Introduction to English'),findsOneWidget);
    await capture(tester,key,'inside-course-summary');

    await show(ExamShop(api:api,signedIn:true,onSignIn:()async=>true,onWallet:(){}),'inside-exam-summary',dark:true);
    expect(find.byType(CheckboxListTile), findsOneWidget);
    await tester.tap(find.text('CIT411 Exam Summary'));
    await tester.pumpAndSettle();
    expect(find.text('Already purchased'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('GST101 Exam Summary'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Review 1 selected'));
    await tester.pumpAndSettle();
    expect(api.examPurchases,0);
    await tester.tap(find.text('Pay from wallet'));
    await tester.pumpAndSettle();
    expect(api.examPurchases,1);
    expect(find.text('GST101 Exam Summary'),findsOneWidget);

    await show(NuPage(title:'Tools',child:StudyToolsCatalogue(
      services:services.map((row)=>Map<String,dynamic>.from(row as Map)).toList(),
      pins:const {},onOpen:(_){},onPin:(_){},
    )),'inside-tools');
    await tester.enterText(find.byType(TextField),'past questions');
    await tester.pumpAndSettle();
    expect(find.text('Past Questions'),findsOneWidget);
    expect(find.text('Course Materials'),findsNothing);

    await show(const BrandedShareCard(
      title:'Today’s motivation',message:'Small steps taken daily move you further than you think.',author:'NOUN Update',
    ),'inside-quote');
    await tester.runAsync(() => precacheImage(const AssetImage('assets/images/noun_update_logo.png'),
      tester.element(find.byType(QuoteShareArtwork))));
    await tester.pumpAndSettle();
    await capture(tester,key,'inside-quote');
    await tester.pumpWidget(const SizedBox.shrink());
  });


}

Future<void> capture(WidgetTester tester,GlobalKey key,String name) async {
 await tester.runAsync(()async{
  final boundary=key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image=await boundary.toImage(pixelRatio:2);
  final bytes=await image.toByteData(format:ui.ImageByteFormat.png);
  Directory('screenshots').createSync(recursive:true);
  File('screenshots/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());image.dispose();
 });
}

