import 'dart:convert';
import 'preview_fonts.dart';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noun_update_student_app/core/api_client.dart';
import 'package:noun_update_student_app/core/green_glass.dart';
import 'package:noun_update_student_app/screens/study_progress.dart';
import 'package:noun_update_student_app/screens/study_review.dart';
import 'package:noun_update_student_app/screens/study_sprint.dart';
import 'package:noun_update_student_app/screens/synced_study_hub.dart';
import 'package:noun_update_student_app/widgets/study_answer_feedback.dart';
import 'package:noun_update_student_app/widgets/study_coach_avatar.dart';
import 'package:noun_update_student_app/widgets/study_review_turtle.dart';
import 'package:noun_update_student_app/widgets/study_sprint_reader.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response _json(Map<String,dynamic> payload)=>http.Response(jsonEncode(payload),200,
  headers:{'content-type':'application/json'});
http.Response _success(Map<String,dynamic> payload)=>_json({'data':payload});

class _Session extends SessionStore {
  @override Future<String?> readAccessToken()async=>'fixture-session';
  @override Future<String?> readCoachScope()async=>null;
}

const _courses=[
  {'course_code':'GST111','title':'Communication in English','total':12,'completed':5},
  {'course_code':'GST112','title':'Nigerian Peoples and Culture','total':18,'completed':3},
];

Widget _app(Widget child,{bool reduceMotion=true})=> MaterialApp(debugShowCheckedModeBanner: false, theme:buildGreenGlass(),builder:(context,home)=>MediaQuery(
  data:MediaQuery.of(context).copyWith(disableAnimations:reduceMotion),child:home!,
),home:child);

Future<void> _tap(WidgetTester tester,String text)async{
  final finder=find.text(text);
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void _phone(WidgetTester tester){
  tester.view.physicalSize=const Size(420,880);
  tester.view.devicePixelRatio=1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadPreviewFonts);
  test('read-aloud preserves passage text and bounds each device request',(){
    final long='GST111 gives this example. ${List.filled(100,'A short idea.').join(' ')}';
    final passages=studyPassages(long);
    expect(passages.length,greaterThan(1));
    expect(passages.every((piece)=>piece.length<=425),true);
    expect(passages.join(' '),long);
  });

  testWidgets('an existing course works as a native sprint without a published coach revision',(tester)async{
    _phone(tester);
    final answers=<Map<String,dynamic>>[];
    final api=ApiClient(offline: () async => false, sessionStore:_Session(),client:MockClient((request)async{
      switch(request.url.queryParameters['mobile_action']){
        case 'status':return _success({'linked':true,'active':true,'expires_at':'2030-01-01','semester':'2027_1'});
        case 'courses':return _success({
          'items':_courses,'next':{'module':21,'course':'GST111','title':'Find the main idea','type':'quiz'},
        });
        case 'module':return _success({'id':21,'title':'Find the main idea','type':'quiz','completed':false,
          'question':'Which choice states one idea?', 'options':['A clear main point','Several unrelated points']});
        case 'complete':
          final sent=Map<String,dynamic>.from(jsonDecode(request.body) as Map);
          answers.add(sent);
          final right=sent['answer']=='A clear main point';
          return _success({'correct':right,'completed':right,'points_awarded':right?15:0,
            'correct_answer':'A clear main point',
            'explanation':right?'One main idea gives the paragraph focus.':'The unrelated points make the topic unclear.'});
      }
      return http.Response('{}',404);
    }));
    final capture=GlobalKey();
    await tester.pumpWidget(RepaintBoundary(key:capture,child:_app(SyncedStudyHub(api:api,signedIn:true,
      courses:const ['GST111'],semester:'2027_1',onSignIn:()async=>true,onFreeTools:(){},onCourses:(){}))));
    await tester.pumpAndSettle();
    expect(find.text('Study with Timi'),findsOneWidget);
    expect(find.text('Continue studying'),findsOneWidget);
    await tester.runAsync(()async{
      final boundary=capture.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image=await boundary.toImage(pixelRatio:1.5);
      final png=await image.toByteData(format:ui.ImageByteFormat.png);
      final file=File('screenshots/study-sprints-home.png');
      await file.parent.create(recursive:true);
      await file.writeAsBytes(png!.buffer.asUint8List());
      image.dispose();
    });
    await _tap(tester,'Continue studying');
    expect(find.text('Which choice states one idea?'),findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('talk-to-timi')));
    await tester.pumpAndSettle();
    await _tap(tester,'How should I approach this question?');
    expect(find.textContaining('Read the question once'),findsOneWidget);
    await _tap(tester,'Back to studying');
    await _tap(tester,'Several unrelated points');
    await _tap(tester,'Check answer');
    expect(find.text('The unrelated points make the topic unclear.'),findsOneWidget);
    expect(tester.widget<StudyCoachAvatar>(find.byType(StudyCoachAvatar)).mood, CoachMood.disappointed);
    expect(tester.widget<StudyReviewTurtle>(find.byType(StudyReviewTurtle)).disappointed, isTrue);
    await _tap(tester,'Try again');
    await _tap(tester,'A clear main point');
    await _tap(tester,'Check answer');
    expect(find.text('Knowledge check complete'),findsOneWidget);
    expect(find.text('+15 XP'),findsOneWidget);
    expect(tester.widget<StudyCoachAvatar>(find.byType(StudyCoachAvatar)).mood, CoachMood.celebrating);
    expect(find.byType(StudyReviewTurtle), findsNothing);
    expect(answers.length,2);
    expect(answers.first['request_id'],isNot(answers.last['request_id']));
  });

  testWidgets('the offline warm-up provides a complete free practice round with no XP claim',(tester)async{
    _phone(tester);
    await tester.pumpWidget(_app(const StudySprintScreen.warmUp()));
    await tester.pumpAndSettle();
    await _tap(tester,'Read a short section, close it, then explain one idea.');
    await _tap(tester,'Check answer');
    expect(find.text('You started. That counts.'),findsOneWidget);
    expect(find.textContaining('XP'),findsNothing);
  });

  testWidgets('study sounds can be muted across practice and notebook review', (tester) async {
    _phone(tester);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    SharedPreferences.setMockInitialValues({});
    final api = ApiClient(offline: () async => false, sessionStore: _Session(), client: MockClient((_) async => _json({'items': [
      {'id': 22, 'due': true, 'question': 'A practice question', 'options': ['One idea', 'Several ideas'], 'has_options': true},
    ]})));
    await tester.pumpWidget(_app(const StudySprintScreen.warmUp()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Mute study sounds'));
    await tester.pumpAndSettle();
    expect((await SharedPreferences.getInstance()).getBool('nu-learning-sounds'), false);
    await tester.pumpWidget(_app(WebsiteMistakeNotebook(api: api)));
    await tester.pumpAndSettle();
    await _tap(tester, 'Try one with Dara');
    expect(find.byTooltip('Turn on study sounds'), findsOneWidget);
    await tester.tap(find.byTooltip('Turn on study sounds'));
    await tester.pumpAndSettle();
    expect((await SharedPreferences.getInstance()).getBool('nu-learning-sounds'), true);
  });

  testWidgets('both characters move for each answer and settle after the reaction', (tester) async {
    _phone(tester);
    for (final correct in [true, false]) {
      await tester.pumpWidget(_app(Scaffold(body: StudyAnswerFeedback(key: ValueKey(correct), correct: correct,
        title: 'Practice feedback', message: 'Try another question.', muted: true)), reduceMotion: false));
      final timi = find.descendant(of: find.byType(StudyCoachAvatar), matching: find.byType(CustomPaint));
      final dara = find.descendant(of: find.byType(StudyReviewTurtle), matching: find.byType(CustomPaint));
      final timiPainter = tester.widget<CustomPaint>(timi).painter!;
      final daraPainter = tester.widget<CustomPaint>(dara).painter!;
      var timiFrames = 0;
      var daraFrames = 0;
      void tickTimi() { timiFrames++; }
      void tickDara() { daraFrames++; }
      timiPainter.addListener(tickTimi);
      daraPainter.addListener(tickDara);
      await tester.pump(const Duration(milliseconds: 180));
      expect(timiFrames, greaterThan(0));
      expect(daraFrames, greaterThan(0));
      await tester.pumpAndSettle();
      final settled = (timiFrames, daraFrames);
      await tester.pump(const Duration(milliseconds: 200));
      expect((timiFrames, daraFrames), settled);
      timiPainter.removeListener(tickTimi);
      daraPainter.removeListener(tickDara);
    }
  });

  testWidgets('Dara waves and takes the student to the next due notebook question',(tester)async{
    _phone(tester);
    final attempts=<Map<String,dynamic>>[];
    final api=ApiClient(offline: () async => false, sessionStore:_Session(),client:MockClient((request)async{
      switch(request.url.queryParameters['mobile_action']){
        case 'mistakes':return _json({'items':[
          {'id':11,'topic':'A later review','course_code':'GST111','due':false},
          {'id':22,'topic':'Main ideas','course_code':'GST111','due':true,'question':'What makes a paragraph focused?',
            'options':['One main idea','Several unrelated topics'],'has_options':true},
        ]});
        case 'mistake-retry':
          final answer = Map<String,dynamic>.from(jsonDecode(request.body) as Map);
          attempts.add(answer);
          return _json({'correct':answer['selected_index']==0,'mastery_pct':60,
            'explanation':'One main idea gives the paragraph focus.'});
      }
      return http.Response('{}',404);
    }));
    await tester.pumpWidget(_app(WebsiteMistakeNotebook(api:api),reduceMotion:false));
    await tester.pump();
    final turtle=find.byType(StudyReviewTurtle);
    expect(turtle,findsOneWidget);
    final art=find.descendant(of:turtle,matching:find.byType(CustomPaint));
    final painter=tester.widget<CustomPaint>(art).painter!;
    var frames=0;
    void verifyMotion()=>frames++;
    painter.addListener(verifyMotion);
    await tester.pump(const Duration(milliseconds:180));
    expect(frames,greaterThan(0));
    painter.removeListener(verifyMotion);
    await tester.pumpAndSettle();
    await _tap(tester,'Try one with Dara');
    expect(find.text('What makes a paragraph focused?'),findsOneWidget);
    await _tap(tester,'Several unrelated topics');
    expect(find.text('Keep practising'),findsOneWidget);
    expect(tester.widget<StudyReviewTurtle>(turtle).disappointed,isTrue);
    expect(tester.widget<StudyCoachAvatar>(find.byType(StudyCoachAvatar)).mood,CoachMood.disappointed);
    expect(find.text('One main idea gives the paragraph focus.'),findsOneWidget);
    await _tap(tester,'Back to notebook');
    await _tap(tester,'Try one with Dara');
    await _tap(tester,'One main idea');
    expect(attempts,[{'id':22,'selected_index':1},{'id':22,'selected_index':0}]);
    expect(find.text('Well remembered'),findsOneWidget);
    expect(tester.widget<StudyReviewTurtle>(turtle).celebrating,isTrue);
    expect(find.textContaining('XP'),findsNothing);
  });

  testWidgets('Study progress combines real data and opens named course journeys',(tester)async{
    _phone(tester);
    String? opened;
    final api=ApiClient(offline: () async => false, sessionStore:_Session(),client:MockClient((request)async{
      expect(request.url.queryParameters['mobile_action'],'progress-report');
      return _success({'courses':[{..._courses.first,'quizzes_completed':2,'answered':4,'correct':3}],
        'today':'2026-12-17','weekly_activity':{'2026-12-17':2},'recent':[],
        'total_xp':75,'streak':2});
    }));
    await tester.pumpWidget(_app(StudyProgressScreen(api:api,courses:_courses,onCourse:(code)=>opened=code,onReview:(){})));
    await tester.pumpAndSettle();
    expect(find.text('75%'),findsOneWidget);
    expect(find.text('2 knowledge checks passed'),findsNothing);
    await _tap(tester,'Communication in English');
    expect(find.text('2 knowledge checks passed'),findsOneWidget);
    final path=find.widgetWithText(OutlinedButton,'Open learning path');
    if(path.hitTestable().evaluate().isEmpty){
      await tester.drag(find.byType(ListView).first,const Offset(0,-145));
      await tester.pumpAndSettle();
    }
    await tester.tap(path.hitTestable());
    await tester.pumpAndSettle();
    expect(opened,'GST111');
  });

  testWidgets('course progress remains readable on a server with an older router',(tester)async{
    _phone(tester);
    final api=ApiClient(offline: () async => false, sessionStore:_Session(),client:MockClient((_)async=>http.Response('{}',405)));
    await tester.pumpWidget(_app(StudyProgressScreen(api:api,courses:_courses,onCourse:(_){},onReview:(){})));
    await tester.pumpAndSettle();
    expect(find.text('Showing your course progress'),findsOneWidget);
    expect(find.text('Communication in English'),findsOneWidget);
    expect(find.text('GST111 · 5 of 12 activities completed'),findsOneWidget);
    expect(find.text('Recorded quiz accuracy'),findsNothing);
  });
}
