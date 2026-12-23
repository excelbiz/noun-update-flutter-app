import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noun_update_student_app/core/api_client.dart';
import 'package:noun_update_student_app/core/archive_catalogue.dart';
import 'package:noun_update_student_app/core/green_glass.dart';
import 'package:noun_update_student_app/screens/native_pop_practice.dart';
import 'package:noun_update_student_app/screens/study_connections.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _PopApi extends ApiClient {
  final paths = <String>[];
  @override
  Future<Map<String,dynamic>> getJson(String path) async {
    paths.add(path);
    const paper = {'id':'mth301-r1','course_code':'MTH301','title':'Methods of analysis',
      'difficulty':'moderate','level':300,'question_count':2};
    if (path == '/pop-practice/mth301-r1') return {'data':{...paper,'instructions':'Write clear steps in your notebook.',
      'questions':[
        {'prompt':'Explain how you would test whether a series converges.', 'marks':10,
          'model_answer':'Choose a convergence test and justify why it applies.'},
        {'prompt':'Explain the limits of your chosen test.', 'marks':5},
      ]}};
    return {'data': {'items': [paper]}};
  }
}

class _GradingApi extends ApiClient {
  _GradingApi(this.paper, {this.dropReply = false, this.saved = const []});
  final Map<String, dynamic> paper;
  final bool dropReply;
  final List<Map<String, dynamic>> saved;
  Map<String,dynamic>? preparation;
  Map<String,dynamic>? submission;
  int prepareCalls = 0;
  final recoveredKeys = <String>[];

  @override
  Future<Map<String,dynamic>> getJson(String path) async {
    final uri = Uri.parse(path);
    if (uri.path == '/pop-bank/generate') {
      expect(dropReply, isTrue);
      final query = uri.queryParameters;
      expect(query, {'course': preparation!['course_code'], 'difficulty': preparation!['difficulty'],
        'request_key': preparation!['request_key']});
      recoveredKeys.add(query['request_key']!);
      return {'data': paper};
    }
    return {'data': {'items': uri.path == '/pop-bank' ? saved : []}};
  }

  @override
  Future<Map<String,dynamic>> postJson(String path,Map<String,dynamic> body,{String? idempotencyKey})async{
    if (path=='/pop-bank/generate') {
      prepareCalls++;
      preparation=body;
      if (dropReply) throw const ApiException('Gateway timeout.', statusCode: 504);
      return {'data':paper};
    }
    expect(path,'/pop-bank/${paper['id']}/grade');
    submission=body;
    return {'data':{'score':66,'total_marks':70,'percentage':94,'history_saved':true,'questions':[
      for(final (index,score) in [25,14,14,13,0,0].indexed)
        {'score':score,'marks':index==0?25:15,'counted':index<4,'feedback':'Practise explaining the next step.'},
    ]}};
  }
}

class _EExamApi extends ApiClient {
  final requests = <String>[];

  @override
  Future<Map<String, dynamic>> getJson(String path) async {
    requests.add(path);
    return {'data': {'items': [], 'exam_mode': 'e_exam'}};
  }
}

class _StudyCheckApi extends ApiClient {
  final paths = <String>[];

  @override
  Future<bool> hasSession() async => true;

  @override
  Future<List<ArchiveDocument>> archiveSearch(ArchiveKind kind, String query) async => [];

  @override
  Future<Map<String, dynamic>> getJson(String path) async {
    paths.add(path);
    return {'data': path == '/pop-bank/status'
        ? {'question_bank': true, 'preparation_storage': true, 'grading_storage': true}
        : <String, dynamic>{'items': []}};
  }
}

Future<void> _capture(WidgetTester tester, GlobalKey boundary, String file) async {
  await tester.runAsync(() async {
    final layer = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await layer.toImage(pixelRatio: 2);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory('screenshots')..createSync(recursive: true);
    File('${dir.path}/green-glass-pop-$file.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    img.dispose();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final assets = {
      'NUSans': 'assets/fonts/NUSans-Regular.ttf',
      'MaterialIcons': '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    };
    for (final asset in assets.entries) {
      final font = File(asset.value);
      if (font.existsSync()) {
        await (FontLoader(asset.key)..addFont(Future.value(ByteData.sublistView(font.readAsBytesSync())))).load();
      }
    }
  });
  testWidgets('POP readiness uses a lightweight route', (tester) async {
    final api = _StudyCheckApi();
    await tester.pumpWidget(MaterialApp(home:StudyConnections(api:api)));
    await tester.pumpAndSettle();
    expect(api.paths.where((path) => path.startsWith('/pop-bank')), ['/pop-bank/status']);
  });
  testWidgets('POP practice loads the bank only after a course is chosen', (tester) async {
    final api = _PopApi();
    await tester.pumpWidget(MaterialApp(
      home:NativePopPractice(api:api,scope:'101',courses:const ['MTH301']),
    ));
    await tester.pumpAndSettle();
    expect(api.paths, isEmpty);
    await tester.tap(find.widgetWithText(ActionChip,'MTH301'));
    await tester.pumpAndSettle();
    expect(api.paths, ['/pop-bank?course=MTH301']);
  });
  testWidgets('a course classified as e-exam links to its mock instead of POP papers', (tester) async {
    final api = _EExamApi();
    String? mock;
    await tester.pumpWidget(MaterialApp(home: NativePopPractice(api: api, scope: '101',
      initialCourse: 'GST302', onMock: (code) => mock = code)));
    await tester.pumpAndSettle();
    expect(find.text('GST302 is an e-exam course'), findsOneWidget);
    expect(find.text('Generate new paper'), findsNothing);
    final button = find.text('Open Mock E-Exam');
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button.hitTestable());
    expect(mock, 'GST302');
    expect(api.requests, ['/pop-bank?course=GST302']);
  });
  testWidgets('POP recovers only the requested new paper after losing the generation response', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final api = _GradingApi({
      'id': 'fresh-mth301-moderate-0123456789abcdefabcd', 'course_code': 'MTH301', 'difficulty': 'moderate',
      'revision': '0123456789abcdefabcd', 'duration_minutes': 90,
      'questions': [for (var index = 0; index < 6; index++)
        {'prompt': 'Question ${index + 1}', 'model_answer': 'Model answer', 'marks': index == 0 ? 25 : 15}],
    }, dropReply: true, saved: const [
      {'id': 'cache-mth301-moderate', 'course_code': 'MTH301', 'difficulty': 'moderate', 'title': 'Earlier practice', 'question_count': 6},
    ]);
    await tester.pumpWidget(MaterialApp(home: NativePopPractice(api: api, scope: '101', initialCourse: 'MTH301')));
    await tester.pumpAndSettle();
    expect(api.prepareCalls, 0);
    final start = find.text('Generate new paper');
    await tester.ensureVisible(start);
    await tester.pumpAndSettle();
    await tester.tap(start.hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Start examination'), findsOneWidget);
    expect(api.prepareCalls, 1);
    expect(api.recoveredKeys, [api.preparation!['request_key']]);
  });
  for (final mode in [Brightness.light, Brightness.dark]) {
    testWidgets('POP written paper resumes, reviews and stays native in ${mode.name}', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(390,844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = _PopApi();
      final boundary = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(key:boundary, child:MaterialApp(
        theme:buildGreenGlass(brightness:mode), debugShowCheckedModeBanner:false,
        home:NativePopPractice(api:api,scope:'student-1',courses:const ['MTH301']),
      )));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ActionChip,'MTH301'));
      await tester.pumpAndSettle();
      expect(api.paths, contains('/pop-practice?course=MTH301'));
      await _capture(tester,boundary,'catalogue-${mode.name}');
      final row = find.text('MTH301 · Methods of analysis');
      await tester.ensureVisible(row);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.text('Choose a convergence test and justify why it applies.'), findsNothing);
      final attempted = find.text('I attempted this question');
      await tester.ensureVisible(attempted);
      await tester.tap(attempted);
      await tester.pumpAndSettle();
      expect(find.text('Question 1 / 2 · 1 attempted'),findsOneWidget);
      await _capture(tester,boundary,'paper-${mode.name}');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.text('Question 1 / 2 · 1 attempted'),findsOneWidget);
      final review = find.text('Review model answers');
      await tester.ensureVisible(review);
      await tester.tap(review);
      await tester.pumpAndSettle();
      expect(find.text('Choose a convergence test and justify why it applies.'), findsOneWidget);
      await _capture(tester,boundary,'review-${mode.name}');
      expect(tester.takeException(),isNull);
    });
  }
  testWidgets('POP typed submission uses the server result and shows the marks', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390,844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final boundary = GlobalKey();
    final paper = <String,dynamic>{
      'id':'fresh-mth301-hard-0123456789abcdefabcd','course_code':'MTH301','difficulty':'hard','revision':'0123456789abcdefabcd',
      'instructions':'Answer Question 1 and any other three questions.',
      'duration_minutes':90,'questions':[for(var i=0;i<6;i++)
        {'prompt':'Show the reasoning in question ${i+1}.','model_answer':'Model answer ${i+1}','marks':i==0?25:15}],
    };
    final api = _GradingApi(paper);
    await tester.pumpWidget(RepaintBoundary(key:boundary,child:MaterialApp(
      theme:buildGreenGlass(brightness:Brightness.light),debugShowCheckedModeBanner:false,
      home:NativePopPractice(api:api,scope:'101',initialCourse:'MTH301'),
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Any difficulty'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hard').hitTestable().last);
    await tester.pumpAndSettle();
    final practice=find.text('Generate new paper');
    await tester.ensureVisible(practice);
    await tester.tap(practice);
    await tester.pumpAndSettle();
    expect(api.preparation?['course_code'],'MTH301');
    expect(api.preparation?['difficulty'],'hard');
    expect(api.preparation?['request_key'],matches(r'^[a-f0-9]{32}$'));
    await tester.tap(find.text('Start examination'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField),'Written answer');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    final submit=find.text('Submit examination');
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(api.submission,isNull);
    final confirm=find.byKey(const Key('confirm-pop-submit'));
    expect(confirm,findsOneWidget);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(api.submission?['answers'],['Written answer','','','','','']);
    expect(find.text('Examination Submitted'),findsOneWidget);
    expect(find.text('94%'),findsOneWidget);
    expect(find.text('66 / 70 Marks'),findsOneWidget);
    await _capture(tester,boundary,'graded-result');
    expect(tester.takeException(),isNull);
  });

}
