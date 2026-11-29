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
  final List<(String, Map<String, dynamic>)> requests = [];
  @override
  Future<Map<String, dynamic>> getJson(String path) async => {
        'data': {
          'items': [
            {
              'id': 1,
              'code': 'CIT842',
              'title': 'Research Methods in IT',
              'units': 2,
              'available': true
            }
          ],
        }
      };
  @override
  Future<Map<String, dynamic>> postJson(String path, Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    requests.add((path, body));
    return {
      'data': path.endsWith('finish') ? mockResult : {'status': 'active'}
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
  testWidgets('answers autosave and navigator opens the selected question',
      (tester) async {
    final api = FixtureApi();
    await tester.pumpWidget(MaterialApp(
        theme: buildGreenGlass(),
        home: MockQuestions(api: api, attempt: attempt)));
    await tester.tap(find.text('A. Timeliness'));
    await tester.pump(const Duration(milliseconds: 450));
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
}
