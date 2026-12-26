import 'dart:convert';
import 'preview_fonts.dart';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noun_update_student_app/core/api_client.dart';
import 'package:noun_update_student_app/core/green_glass.dart';
import 'package:noun_update_student_app/screens/study_flashcards.dart';
import 'package:noun_update_student_app/screens/study_review.dart';

class _Session extends SessionStore {
  @override
  Future<String?> readCoachScope() async => null;
  @override
  Future<String?> readAccessToken() async => 'test-study-session';
}

const _first = {
  'id': 41, 'course_code': 'GST111', 'topic': 'Effective reading',
  'front': 'How do you find the main idea in a paragraph?',
  'back': 'Ask what the writer is trying to say about the topic. Then check which details support that point.',
  'hint': 'Start with what most sentences have in common.',
};
const _second = {
  'id': 42, 'course_code': 'GST112', 'topic': 'Key terms',
  'front': 'What does a community share?', 'back': 'Its members share relationships, practices or interests.',
};

Map<String, dynamic> _review({int index = 0, bool complete = false}) => {
  'session': {
    'id': 71, 'current_position': index, 'reviewed_count': index, 'cards': [_first, _second],
    'completed_at': complete ? '2026-12-23 18:00:00' : null,
    'again_count': 0, 'hard_count': 0, 'good_count': index > 0 ? 1 : 0,
    'easy_count': complete ? 1 : 0, 'xp_awarded': complete ? 7 : 0,
  },
  if (index > 0) 'schedule': {'interval_days': 3},
};

http.Response _json(Map<String, dynamic> body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

ApiClient _api(Future<http.Response> Function(http.Request) request) =>
    ApiClient(offline: () async => false, sessionStore: _Session(), client: MockClient(request));

Widget _app(Widget screen, {bool reduced = true, double textScale = 1, bool dark = false}) => MaterialApp(debugShowCheckedModeBanner: false,
  theme: dark ? ThemeData.dark(useMaterial3: true) : buildGreenGlass(),
  builder: (context, body) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: reduced, textScaler: TextScaler.linear(textScale)),
    child: body!,
  ),
  home: screen,
);

void _phone(WidgetTester tester, {double width = 390}) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 800);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _tap(WidgetTester tester, String label) async {
  final button = find.text(label);
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<void> _capture(WidgetTester tester, GlobalKey frame, String name) async {
  await tester.runAsync(() async {
    final boundary = frame.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1.5);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final screenshot = File('screenshots/study-flashcard-$name.png');
    await screenshot.parent.create(recursive: true);
    await screenshot.writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadPreviewFonts);
  testWidgets('a course pamphlet turns in both directions and reveals only the visible face', (tester) async {
    _phone(tester);
    final api = _api((request) async => _json(_review()));
    final frame = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(key: frame, child: _app(
      WebsiteFlashcards(api: api, course: 'GST111'), reduced: false,
    )));
    await _tap(tester, 'Start or resume review');
    expect(find.text('GST111'), findsOneWidget);
    expect(find.text(_first['front'] as String), findsOneWidget);
    expect(find.text(_first['back'] as String), findsNothing);
    expect(find.text('Good'), findsNothing);
    await _capture(tester, frame, 'question');
    await _tap(tester, 'Show hint');
    expect(find.text(_first['hint'] as String), findsOneWidget);

    await tester.tap(find.text(_first['front'] as String));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 70));
    expect(find.text(_first['back'] as String), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text(_first['front'] as String), findsNothing);
    expect(find.text(_first['back'] as String), findsOneWidget);
    expect(find.text('Good'), findsOneWidget);
    await _capture(tester, frame, 'answer');
    await _tap(tester, 'Show question');
    expect(find.text(_first['front'] as String), findsOneWidget);
    expect(find.text('Good'), findsNothing);
  });

  testWidgets('rating retry resends the same request and shows the website counts and XP', (tester) async {
    _phone(tester);
    final ratings = <Map<String, dynamic>>[];
    final api = _api((request) async {
      if (request.url.queryParameters['mobile_action'] == 'flashcard-start') return _json(_review());
      ratings.add(Map<String, dynamic>.from(jsonDecode(request.body) as Map));
      if (ratings.length == 1) return _json({'error': 'Connection interrupted.'}, 503);
      return _json(_review(index: ratings.length - 1, complete: ratings.length == 3));
    });
    await tester.pumpWidget(_app(WebsiteFlashcards(api: api)));
    await _tap(tester, 'Start or resume review');
    await _tap(tester, 'Reveal answer');
    await _tap(tester, 'Good');
    expect(find.text('Connection interrupted.'), findsOneWidget);
    expect(find.text(_first['back'] as String), findsOneWidget);
    await _tap(tester, 'Retry saving rating');
    expect(ratings[0], ratings[1]);
    expect(ratings[1]['rating'], 'good');
    expect(ratings[1]['card_id'], 41);
    expect(find.text('Previous card scheduled to come back in 3 days.'), findsOneWidget);
    expect(find.text('GST112'), findsOneWidget);
    expect(find.text(_second['back'] as String), findsNothing);
    await _tap(tester, 'Reveal answer');
    await _tap(tester, 'Easy');
    expect(ratings[2]['request_id'], isNot(ratings[1]['request_id']));
    expect(find.text('Review complete'), findsOneWidget);
    expect(find.text('+7 XP'), findsOneWidget);
    expect(find.text('Good 1'), findsOneWidget);
    expect(find.text('Easy 1'), findsOneWidget);
  });

  testWidgets('a five-card weak-topic review uses the selected course and resumes the server position', (tester) async {
    _phone(tester);
    final api = _api((request) async {
      expect(request.url.queryParameters['mobile_action'], 'flashcard-start');
      expect(jsonDecode(request.body), {'mode': 'weak', 'limit': 5, 'resume_existing': true, 'course_code': 'GST112'});
      return _json(_review(index: 1));
    });
    await tester.pumpWidget(_app(WebsiteFlashcards(api: api, courses: const {'GST112': 'Culture'})));
    await _tap(tester, 'All courses');
    final option = find.text('GST112 · Culture').last;
    await tester.tap(option);
    await tester.pumpAndSettle();
    await _tap(tester, 'Weak topics');
    await _tap(tester, '5 cards');
    await _tap(tester, 'Start or resume review');
    expect(find.text('Card 2 of 2'), findsOneWidget);
    expect(find.text('GST112'), findsOneWidget);
    expect(find.text(_second['front'] as String), findsOneWidget);
  });

  testWidgets('a personal card saves to the website deck and opens the new-card review option', (tester) async {
    _phone(tester);
    final api = _api((request) async {
      final body = jsonDecode(request.body);
      if (request.url.queryParameters['mobile_action'] == 'flashcard-save') {
        expect(body, {'course_code': 'GST111', 'front': 'What is a topic?', 'back': 'The subject of the passage.',
          'topic': 'Reading', 'hint': 'What is it about?'});
        return _json({'success': true, 'id': 119});
      }
      expect(request.url.queryParameters['mobile_action'], 'flashcard-start');
      expect(body, {'mode': 'new', 'limit': 12, 'resume_existing': true, 'course_code': 'GST111'});
      return _json(_review());
    });
    await tester.pumpWidget(_app(WebsiteFlashcards(api: api, course: 'GST111')));
    await _tap(tester, 'Create a flashcard');
    await _tap(tester, 'Save card');
    expect(find.text('Enter some text.'), findsNWidgets(2));
    for (final entry in {'Question': 'What is a topic?', 'Answer': 'The subject of the passage.',
      'Topic (optional)': 'Reading', 'Hint (optional)': 'What is it about?'}.entries) {
      final field = find.widgetWithText(TextFormField, entry.key);
      await tester.ensureVisible(field);
      await tester.enterText(field, entry.value);
    }
    await _tap(tester, 'Save card');
    expect(find.text('Card saved to your GST111 deck.'), findsOneWidget);
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'New cards')).selected, isTrue);
    await _tap(tester, 'Start or resume review');
    expect(find.text('Card 1 of 2'), findsOneWidget);
  });

  testWidgets('dark pamphlets support large text and reveal immediately when motion is reduced', (tester) async {
    _phone(tester, width: 320);
    final api = _api((request) async => _json(_review()));
    await tester.pumpWidget(_app(WebsiteFlashcards(api: api), textScale: 2, dark: true));
    await _tap(tester, 'Start or resume review');
    final flip = find.text('Reveal answer');
    await tester.ensureVisible(flip);
    await tester.pumpAndSettle();
    await tester.tap(flip);
    await tester.pump();
    expect(find.text(_first['back'] as String), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Mistake Notebook filters due questions on the website for the current course', (tester) async {
    _phone(tester);
    final queries = <Map<String, String>>[];
    final api = _api((request) async {
      final query = request.url.queryParameters;
      queries.add(query);
      return _json({'items': query['due'] == '1' ? [] : [
        {'id': 4, 'course_code': 'GST111', 'topic': 'Paragraph structure', 'due': false},
      ]});
    });
    await tester.pumpWidget(_app(WebsiteMistakeNotebook(api: api, course: 'GST111')));
    await tester.pumpAndSettle();
    expect(find.text('Paragraph structure'), findsOneWidget);
    await _tap(tester, 'Due now');
    expect(queries.map((query) => query['course_code']).toList(), ['GST111', 'GST111']);
    expect(queries.map((query) => query['due']).toList(), [null, '1']);
    expect(find.text('No missed questions are due for review right now.'), findsOneWidget);
    expect(find.text('Paragraph structure'), findsNothing);
  });
}
