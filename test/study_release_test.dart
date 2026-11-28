import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noun_update_student_app/core/api_client.dart';
import 'package:noun_update_student_app/core/archive_catalogue.dart';
import 'package:noun_update_student_app/core/green_glass.dart';
import 'package:noun_update_student_app/screens/native_past_questions.dart';
import 'package:noun_update_student_app/screens/native_student_services.dart';
import 'package:noun_update_student_app/screens/native_tma_solver.dart';

class ReleaseApi extends ApiClient {
  final requests = <Map<String, dynamic>>[];

  @override
  Future<Map<String, dynamic>> getJson(String path) async {
    if (path == '/tma-solver/config') {
      return {
        'data': {'enabled': true, 'currency': 'NGN', 'amount_minor': 3700}
      };
    }
    throw const ApiException('Temporarily unavailable.', statusCode: 503);
  }

  @override
  Future<List<ArchiveDocument>> archiveSearch(
          ArchiveKind kind, String course) async =>
      [
        ArchiveDocument('$course 22_2',
            'https://nounupdate.com/file-tma-archive/GST101%2022_2.txt', 'txt')
      ];

  @override
  Future<Map<String, dynamic>> postJson(String path, Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    expect(path, '/tma-solver/answer');
    requests.add(body);
    return {
      'data': {
        'answer': {
          'answer_text': 'A past question helps you revise.',
          'answer_source': 'verified',
          'confidence_score': 91,
          'confidence_label': 'High',
          'material_page': 12,
          'material_line': 42
        },
        'already_paid': true,
        'charged_minor': 0,
        'currency': 'NGN',
      }
    };
  }
}

void main() {
  Widget app(Widget child) =>
      MaterialApp(theme: buildGreenGlass(), home: child);

  testWidgets(
      'a student can find archived TMAs and opens the native solve action',
      (tester) async {
    String? course;
    await tester.pumpWidget(app(NativePastQuestions(
      api: ReleaseApi(),
      kind: ArchiveKind.tma,
      onSolver: (code) => course = code,
    )));
    await tester.enterText(find.byType(TextField), 'gst 101');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('GST101 22_2'), findsOneWidget);
    await tester.tap(find.text('TMA Solver'));
    expect(course, 'GST101');
  });

  testWidgets(
      'TMA solver presents the server price and only submits after confirmation',
      (tester) async {
    final api = ReleaseApi();
    await tester.pumpWidget(app(NativeTmaSolver(
      api: api,
      signedIn: true,
      course: 'GST101',
      onSignIn: () async => true,
    )));
    await tester.pumpAndSettle();
    expect(find.text('₦37.00 per new successful answer'), findsOneWidget);
    final question = find.widgetWithText(TextFormField, 'Question');
    final choices = find.widgetWithText(TextFormField, 'Answer options');
    await tester.ensureVisible(question);
    await tester.enterText(question, 'How can these resources help students?');
    await tester.ensureVisible(choices);
    await tester.enterText(
        choices, 'A. Revise with past questions\nB. Change a result');
    final review = find.text('Review and check answer');
    await tester.ensureVisible(review);
    await tester.tap(review);
    await tester.pumpAndSettle();
    expect(api.requests, isEmpty);
    final assignment =
        find.widgetWithText(DropdownButtonFormField<String>, 'Assignment');
    await tester.ensureVisible(assignment);
    expect(find.text('Select TMA 1, 2 or 3.'), findsOneWidget);
    await tester.tap(assignment);
    await tester.pumpAndSettle();
    await tester.tap(find.text('TMA 2').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(review);
    await tester.tap(review);
    await tester.pumpAndSettle();
    expect(api.requests, isEmpty);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(api.requests, isEmpty);
    await tester.tap(review);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm · ₦37.00'));
    await tester.pumpAndSettle();
    expect(api.requests.single['expected_price_minor'], 3700);
    expect(api.requests.single['tma'], '2');
    expect(find.text('Previously purchased · No new charge'), findsOneWidget);
    expect(find.text('Estimated confidence 91% · High'), findsOneWidget);
    expect(find.text('Page 12 · Line 42'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'the full privacy policy still reads when the old website endpoint fails',
      (tester) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(app(NativeInformation(
          api: ReleaseApi(), id: 'privacy-policy', title: 'Privacy Policy')));
      await tester.pump();
      final hook = tester.element(find.byType(NativeInformation));
      await DefaultAssetBundle.of(hook)
          .loadString('assets/data/information.json');
    });
    await tester.pumpAndSettle();
    expect(find.text('Who is responsible'), findsOneWidget);
    final pageScroll = find
        .descendant(
            of: find.byType(ListView), matching: find.byType(Scrollable))
        .first;
    await tester.scrollUntilVisible(
        find.text('Your privacy choices and rights'), 200,
        scrollable: pageScroll);
    expect(find.text('Your privacy choices and rights'), findsOneWidget);
  });
}
