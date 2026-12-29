import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noun_update_student_app/core/api_client.dart';
import 'package:noun_update_student_app/core/study_coach_store.dart';
import 'package:noun_update_student_app/screens/study_coach_lesson.dart';
import 'package:noun_update_student_app/screens/synced_study_hub.dart';

class _CoachSession extends SessionStore {
  String? token = 'fixture-token';
  String? scope;
  @override Future<String?> readAccessToken() async => token;
  @override Future<String?> readRefreshToken() async => null;
  @override Future<String?> readCoachScope() async => scope;
  @override Future<void> saveCoachScope(String scope) async { this.scope = scope; }
  @override Future<void> clearCoachScope() async { scope = null; }
  @override Future<void> clear() async { token = null; scope = null; }
  @override Future<void> saveTokens({required String accessToken,required String refreshToken}) async {
    token = accessToken;
  }
}

http.Response _json(Map<String, dynamic> value) => http.Response(jsonEncode({'data':value}),200,
  headers: {'content-type':'application/json'});

Map<String, dynamic> _lesson({Map<String, dynamic>? audio}) => {
  'module': 51, 'revision': 90, 'course':'GST111','title':'Fixture concept',
  'introduction':'A short fixture introduction.','explanation':'Use the main idea in a short paragraph.',
  'transcript':'This is the narration transcript.','source':'Synthetic test fixture only.',
  'question':'Which choice states one idea?','options':['One clear topic','Several unrelated topics'],
  'recap':'Apply one idea at a time.','offline_seconds':180, 'audio':audio,
};

void main() {
  testWidgets('signed-in Study Hub opens a linked membership without an email prompt', (tester) async {
    final api = ApiClient(offline: () async => false, sessionStore: _CoachSession(), client: MockClient((request) async {
      if (request.url.queryParameters['mobile_action'] == 'status') {
        return _json({'linked':true,'active':true,'email_verified':false,'expires_at':'2030-01-01','semester':'2027_1'});
      }
      return _json({'items':[{'course_code':'GST111','completed':1,'total':10},{'course_code':'PHS401','completed':1,'total':10}],
        'next':{'course':'GST111','title':'Fixture concept','module':51}});
    }));
    await tester.pumpWidget(MaterialApp(home: SyncedStudyHub(api:api,signedIn:true,courses:const ['GST111'],semester:'2027_1',
      onSignIn:() async=>true,onFreeTools:(){},onCourses:(){})));
    await tester.pumpAndSettle();
    expect(find.text('Continue studying'), findsOneWidget);
    expect(find.text('Study Hub membership active'), findsOneWidget);
    expect(find.text('Verify your email'), findsNothing);
    expect(find.text('Connect existing profile'), findsNothing);
    expect(find.textContaining('PHS401'),findsNothing);
  });

  testWidgets('a signed-in student can prove an existing profile without re-verifying email', (tester) async {
    var linked = false;
    final api = ApiClient(offline: () async => false, sessionStore: _CoachSession(), client: MockClient((request) async {
      final action = request.url.queryParameters['mobile_action'];
      if (action == 'connect') {
        expect(jsonDecode(request.body), {'password':'website-only-fixture'});
        linked = true;
      }
      if (action == 'courses') return _json({'items':[]});
      return _json({'linked':linked,'active':linked,'central_email_verified':false,'can_connect':true,
        if (linked) 'expires_at':'2030-01-01'});
    }));
    await tester.pumpWidget(MaterialApp(home: SyncedStudyHub(api:api,signedIn:true,courses:const [],
      onSignIn:() async=>true,onFreeTools:(){},onCourses:(){})));
    await tester.pumpAndSettle();
    expect(find.text('Verify your email'), findsNothing);
    await tester.tap(find.text('Connect existing profile'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'website-only-fixture');
    await tester.tap(find.widgetWithText(FilledButton,'Connect'));
    await tester.pumpAndSettle();
    expect(linked,true);
    expect(find.text('Study Hub membership active'),findsOneWidget);
  });

  test('private clip is only requested on play and replay reuses it', () async {
    final root = await Directory.systemTemp.createTemp('coach-audio-test');
    addTearDown(() => root.delete(recursive:true));
    final bytes = List<int>.generate(200,(i)=>i);
    final hash = sha256.convert(bytes).toString();
    var audioRequests = 0;
    var offline = false;
    var clock = DateTime.now();
    final api = ApiClient(offline: () async => false, sessionStore: _CoachSession(), client: MockClient((request) async {
      expect(request.headers['Authorization'], 'Bearer fixture-token');
      if (offline) throw http.ClientException('fixture offline');
      if (request.url.queryParameters['mobile_action'] == 'coach-audio') {
        audioRequests++;
        return http.Response.bytes(bytes,200,headers:{'content-type':'audio/mpeg'});
      }
      return _json(_lesson(audio:{'bytes':bytes.length,'sha256':hash}));
    }));
    final store = StudyCoachStore(api, folder: () async => root, clock: () => clock);
    const target = CoachTarget(51);
    final online = await store.lesson(target);
    expect(audioRequests,0);
    final first = await store.audio(target,online);
    expect(await first.readAsBytes(),bytes);
    expect(audioRequests,1);
    offline = true;
    final cached = await store.lesson(target);
    expect(cached.cached,true);
    expect((await store.audio(target,cached)).path,first.path);
    expect(audioRequests,1);
    clock = clock.add(const Duration(seconds:181));
    await expectLater(store.lesson(target),throwsA(isA<ApiException>()));
    await expectLater(store.audio(target,cached),throwsA(isA<ApiException>()));
    await store.clearAudio();
    expect(await first.exists(),false);
  });

  test('a dropped response is retried once with the same saved answer key', () async {
    final root = await Directory.systemTemp.createTemp('coach-answer-test');
    addTearDown(() => root.delete(recursive:true));
    final session = _CoachSession();
    var interrupted = true;
    final received = <Map<String, dynamic>>[];
    final api = ApiClient(offline: () async => false, sessionStore:session,client:MockClient((request) async {
      if (request.method=='POST') {
        received.add(Map<String,dynamic>.from(jsonDecode(request.body) as Map));
        if (interrupted) throw http.ClientException('response was dropped');
        return _json({'correct':false,'explanation':'Check the topic first.','points_awarded':0});
      }
      return _json(_lesson());
    }));
    final store = StudyCoachStore(api,folder:() async=>root);
    const target=CoachTarget(51);
    final lesson=await store.lesson(target);
    const request='aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    expect((await store.answer(target,lesson,1,request))?['pending'],true);
    expect(received.length,1);
    interrupted=false;
    // Reopening the app reuses the same secure session folder and durable queue.
    final reopened=StudyCoachStore(api,folder:() async=>root);
    await Future.wait([reopened.sync(),reopened.sync()]);
    expect(received.length,2);
    expect(received[0],received[1]);
    expect((await reopened.answerState(target,90))?['explanation'],'Check the topic first.');
    await reopened.sync();
    expect(received.length,2);
    await api.saveSession(accessToken:'other-account',refreshToken:'other-refresh');
    expect(await reopened.answerState(target,90),isNull);
  });

  testWidgets('coach displays the transcript, reviewed feedback and optional recap', (tester) async {
    tester.view.physicalSize=const Size(420,880);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final root = Directory.systemTemp.createTempSync('coach-widget-test');
    addTearDown(() => root.delete(recursive:true));
    final api=ApiClient(offline: () async => false, sessionStore:_CoachSession(),client:MockClient((request) async {
      if (request.url.queryParameters['mobile_action']=='coach-answer') {
        final right=(jsonDecode(request.body) as Map)['answer_index']==0;
        return _json({
          'correct':right, 'completed':right, 'points_awarded':right?15:0,
          'explanation':right?'A focused paragraph develops one idea.':'Start with one subject before listing details.',
        });
      }
      return _json(_lesson());
    }));
    // Use synchronous fixture storage I/O for the widget's fake-async frame loop.
    final store=_WidgetCoachStore(api,root);
    await tester.pumpWidget(MaterialApp(builder:(context,child)=>MediaQuery(
      data:MediaQuery.of(context).copyWith(disableAnimations:true),child:child!,
    ),home:StudyCoachLessonScreen(store:store,target:const CoachTarget(51))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start lesson'));
    await tester.pumpAndSettle();
    expect(find.text('This is the narration transcript.'),findsOneWidget);
    expect(find.text('Play coach'),findsNothing);
    await tester.ensureVisible(find.text('Try the practice question'));
    await tester.tap(find.text('Try the practice question'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Several unrelated topics'));
    await tester.pump();
    await tester.ensureVisible(find.text('Check answer'));
    await tester.tap(find.text('Check answer'));
    await tester.pumpAndSettle();
    expect(find.text('Start with one subject before listing details.'),findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('One clear topic'));
    await tester.pump();
    await tester.ensureVisible(find.text('Check answer'));
    await tester.tap(find.text('Check answer'));
    await tester.pumpAndSettle();
    expect(find.text('+15 XP'),findsOneWidget);
    expect(find.text('Skip recap'),findsOneWidget);
    await tester.tap(find.text('See recap'));
    await tester.pumpAndSettle();
    expect(find.text('Apply one idea at a time.'),findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

class _WidgetCoachStore extends StudyCoachStore {
  _WidgetCoachStore(ApiClient api,Directory root):super(api,folder:() async=>root);
  @override Future<CoachSnapshot> lesson(CoachTarget target) async =>
    CoachSnapshot(_lesson(),DateTime.now().add(const Duration(minutes:3)));
  @override Future<Map<String, dynamic>?> answerState(CoachTarget target, int revision) async => null;
  @override Future<void> recordVisit(CoachTarget target,CoachSnapshot lesson) async {}
  @override Future<Map<String,dynamic>?> answer(CoachTarget target,CoachSnapshot lesson,int index,String requestId) async =>
    coachPayload(await api.postJson('/study-hub/coach-answer?${target.query}&revision=${lesson.revision}',
      {'answer_index':index,'request_id':requestId}));
}
