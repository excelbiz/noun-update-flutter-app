import 'dart:async';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noun_update_student_app/core/api_client.dart';
import 'package:noun_update_student_app/core/green_glass.dart';
import 'package:noun_update_student_app/screens/native_mock.dart';

final answerReview = <String, dynamic>{
  'number': 12,
  'text':
      'Which of the following is a qualitative characteristic of financial information?',
  'status': 'correct',
  'answer': 'Relevance',
  'correct_answer': 'Relevance',
  'explanation': 'Relevance makes financial information useful for decisions.',
};
final attempt = <String, dynamic>{
  'id': 'preview',
  'course_code': 'CIT842',
  'mode': 'timed',
  'current': 11,
  'deadline': 3600,
  'server_now': 78,
  'answers': {'11': 'b'},
  'visited': [0, 1, 4, 7, 10, 11, 12, 13, 14],
  'questions': List.generate(
      70,
      (i) => {
            'type': 'mcq',
            'text': answerReview['text'],
            'options': [
              'Timeliness',
              'Relevance',
              'Historical cost',
              'Cash basis'
            ]
          }),
};
final mockResult = <String, dynamic>{
  'status': 'finished',
  'score': 59,
  'total': 70,
  'skipped': 0,
  'review': [answerReview]
};

class FixtureApi extends ApiClient {
  @override Future<String?> coachCacheScope({bool create=false})async=>null;
  bool disconnected=false;
  final List<(String, Map<String, dynamic>)> requests = [];
  Map<String, dynamic> start = {...attempt, 'status': 'active'};
  Map<String, dynamic>? active, resumed;
  bool activated = true;
  Completer<void>? pendingSave;
  @override
  Future<Map<String, dynamic>> getJson(String path) async {
    if (path == '/mock/active') return {'data': {'attempt': active}};
    if (path.startsWith('/mock/attempt/')) return {'data': resumed};
    return {
      'data': {
        'items': [
          {
            'id': 1,
            'code': 'CIT842',
            'title': 'Research Methods in IT',
            'units': 2,
            'available': activated,
            'access': activated ? 'activated' : 'activation_required',
          },
        ],
      },
    };
  }
  @override
  Future<Map<String, dynamic>> postJson(
    String path,
    Map<String, dynamic> body, {
    String? idempotencyKey,
  }) async {
    requests.add((path, body));
    if(disconnected)throw offlineApiError;
    if (path.endsWith('/start')) return {'data': start};
    final save = pendingSave;
    pendingSave = null;
    if (save != null) await save.future;
    return {
      'data': path.endsWith('finish') ? mockResult : {'status': 'active'},
    };
  }
}

Future<void> _capture(WidgetTester tester, GlobalKey key, String name) =>
    tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await Directory('screenshots').create(recursive: true);
        await File('screenshots/$name.png')
            .writeAsBytes(bytes!.buffer.asUint8List());
      } finally {
        image.dispose();
      }
    }).then((_) {});

void main() {
  testWidgets('an interrupted answer restores only in its session and clears on acknowledgement',(tester)async{
    FlutterSecureStorage.setMockInitialValues({});
    final api=FixtureApi()..disconnected=true;
    Future<void> open(String scope)async{
      await tester.pumpWidget(MaterialApp(theme:buildGreenGlass(),home:MockQuestions(api:api,attempt:attempt,draftScope:scope)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds:800));
      await tester.pumpAndSettle();
    }
    Future<void> close()async{
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
    await open('one');
    await tester.tap(find.text('A. Timeliness'));
    await tester.pump(const Duration(milliseconds:800));
    await tester.pumpAndSettle();
    expect(api.requests.single.$2['answer'],'a');
    await close();
    api.disconnected=false;
    await open('two');
    expect(api.requests.length,1);
    await close();
    await open('one');
    expect(api.requests.length,2);
    expect(api.requests.last.$2,{'index':11,'answer':'a'});
    await close();
    await open('one');
    expect(api.requests.length,2);
    await close();
  });
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final font = FontLoader('NUSans');
    for (final name in ['NUSans-Regular.ttf', 'NUSans-Bold.ttf']) {
      font.addFont(Future.value(
          ByteData.sublistView(File('assets/fonts/$name').readAsBytesSync())));
    }
    await font.load();
    final icons = File(
        '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    await (FontLoader('MaterialIcons')
          ..addFont(
              Future.value(ByteData.sublistView(icons.readAsBytesSync()))))
        .load();
  });
  for (final width in [320.0, 360.0, 375.0, 390.0, 412.0, 430.0]) {
    testWidgets('Mock screens fit $width in light and dark appearances',
        (tester) async {
      tester.view
        ..physicalSize = Size(width, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = FixtureApi();
      final key = GlobalKey();
      for (final dark in [false, true]) {
        final screens = <String, Widget>{
          'mock-setup': NativeMockSetup(
              api: api, signedIn: true, onLogin: () async => true),
          'mock-question': MockQuestions(api: api, attempt: attempt),
          'mock-navigator': const MockQuestionNavigator(
              count: 70,
              current: 11,
              visited: {0, 1, 4, 6, 8, 11, 12, 13},
              answered: {0, 1, 4}),
          'mock-result': MockResult(result: mockResult),
          'answer-review': MockReview(review: [answerReview]),
        };
        for (final entry in screens.entries) {
          await tester.pumpWidget(RepaintBoundary(
              key: key,
              child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: buildGreenGlass(
                      brightness: dark ? Brightness.dark : Brightness.light),
                  builder: (context, child) => MediaQuery(
                      data: MediaQuery.of(context).copyWith(
                          textScaler:
                              TextScaler.linear(width == 320 ? 1.35 : 1)),
                      child: child!),
                  home: entry.value)));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: entry.key);
          if (width == 390)
            await _capture(tester, key,
                'green-glass-${entry.key}-${dark ? 'dark' : 'light'}');
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        }
      }
    });
  }
  testWidgets('answers autosave and navigator opens the selected question', (
    tester,
  ) async {
    final api = FixtureApi();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildGreenGlass(),
        home: MockQuestions(api: api, attempt: attempt),
      ),
    );
    await tester.tap(find.text('A. Timeliness'));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    expect(api.requests.last.$2, {'index': 11, 'answer': 'a'});
    await tester.tap(find.byTooltip('Question Navigator'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('13'));
    await tester.pumpAndSettle();
    expect(api.requests.last.$2['next'], 12);
    expect(find.text('Question 13'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('Fill-in editing stays focused while a timed attempt saves', (
    tester,
  ) async {
    final api = FixtureApi();
    final pending = Completer<void>();
    api.pendingSave = pending;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildGreenGlass(),
        home: MockQuestions(
          api: api,
          attempt: {
            ...attempt,
            'current': 0,
            'answers': <String, String>{},
            'server_now': 1000,
            'deadline': 1065,
            'questions': [
              {'type': 'fill-in', 'text': 'Name the colour.'},
              (attempt['questions'] as List).first,
            ],
          },
        ),
      ),
    );
    expect(find.text('Time left 00:01:05'), findsOneWidget);
    final input = find.descendant(
      of: find.byType(TextField),
      matching: find.byType(EditableText),
    );
    await tester.enterText(input, 'Gr');
    await tester.pump(const Duration(milliseconds: 700));
    expect(api.requests.single.$2, {'index': 0, 'answer': 'Gr'});
    final editing = tester.widget<EditableText>(input);
    expect(editing.focusNode.hasFocus, isTrue);
    expect(editing.readOnly, isFalse);

    await tester.enterText(input, 'Green');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Time left 00:01:04'), findsOneWidget);
    expect(
      tester.widget<EditableText>(input).focusNode,
      same(editing.focusNode),
    );
    expect(editing.focusNode.hasFocus, isTrue);
    await tester.tap(find.text('Next'));
    await tester.pump();
    expect(api.requests, hasLength(1));
    pending.complete();
    await tester.pumpAndSettle();
    expect(api.requests.last.$2, {'index': 0, 'answer': 'Green', 'next': 1});
    expect(find.text('Question 2'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Resuming uses the latest server countdown and submits at zero', (
    tester,
  ) async {
    final api = FixtureApi();
    api.active = {...api.start, 'server_now': '1000', 'deadline': '1065'};
    api.resumed = {...api.active!, 'server_now': '1062'};
    await tester.pumpWidget(
      MaterialApp(
        theme: buildGreenGlass(),
        home: NativeMockSetup(
          api: api,
          signedIn: true,
          onLogin: () async => true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resume your mock exam'));
    await tester.pumpAndSettle();
    expect(find.text('Time left 00:00:03'), findsOneWidget);
    await tester.tap(find.byTooltip('Question Navigator'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(api.requests.single.$1, '/mock/attempt/preview/finish');
    expect(find.text('Mock Result'), findsOneWidget);
    expect(find.byType(MockQuestions), findsNothing);
  });

  testWidgets('Timed setup explains an unfinished practice attempt', (
    tester,
  ) async {
    final api = FixtureApi();
    api.start = {...api.start, 'mode': 'practice', 'deadline': null};
    await tester.pumpWidget(
      MaterialApp(
        theme: buildGreenGlass(),
        home: NativeMockSetup(
          api: api,
          signedIn: true,
          onLogin: () async => true,
          initialCourse: 'CIT842',
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Start Mock Exam'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Start Mock Exam'));
    await tester.pumpAndSettle();
    expect(api.requests.single.$2['mode'], 'timed');
    expect(find.byType(MockQuestions), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Resume your mock exam'),
      -100,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('CIT842 · Practice mode'), findsOneWidget);
  });

  testWidgets('Course access can be rechecked in the app after activation', (
    tester,
  ) async {
    final api = FixtureApi()..activated = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildGreenGlass(),
        home: NativeMockSetup(
          api: api,
          signedIn: true,
          onLogin: () async => true,
          initialCourse: 'CIT842',
        ),
      ),
    );
    await tester.pumpAndSettle();
    final list = find.byType(Scrollable).first;
    final check = find.text('Check access again');
    await tester.scrollUntilVisible(check, 100, scrollable: list);
    expect(api.requests, isEmpty);
    api.activated = true;
    await tester.tap(check);
    await tester.pumpAndSettle();
    expect(find.text('Start Mock Exam'), findsOneWidget);
    expect(find.text('Course access required'), findsNothing);
  });
}
