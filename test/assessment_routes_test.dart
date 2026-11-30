import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noun_update_student_app/core/api_client.dart';
import 'package:noun_update_student_app/core/assessments.dart';
import 'package:noun_update_student_app/core/notification_destination.dart';
import 'package:noun_update_student_app/core/website_statuses.dart';

void main() {
  test(
    'registered variant identity is preserved across the assessment API',
    () async {
      final client = ApiClient(
        client: MockClient((request) async {
          expect(request.url.queryParameters['route'], '/academic/assessments');
          expect(request.url.queryParameters['courses'], 'NOUN-CIT104-V2');
          expect(request.url.queryParameters['programme'], 'B.Sc. Computing');
          return http.Response(
            jsonEncode({
              'data': {
                'revision': 3,
                'items': [
                  {
                    'course_code': 'CIT104',
                    'components': [
                      {'format': 'pop', 'status': 'verified'},
                    ],
                  },
                  {
                    'course_code': 'NOUN-CIT104-V2',
                    'components': [
                      {'format': 'e_exam', 'status': 'verified'},
                      {'format': 'laboratory_practical', 'status': 'verified'},
                    ],
                  },
                ],
              },
            }),
            200,
          );
        }),
      );
      final code = exactCourseCode(' noun-cit104-v2 ')!;
      final result = await AssessmentSnapshot.fetch(client, [
        code,
      ], programme: 'B.Sc. Computing');
      expect(result.forCourse('CIT104'), isEmpty);
      expect(result.forCourse(code).map((c) => c.label), [
        'E-Examination',
        'Laboratory practical',
      ]);
      expect(result.forCourse(code).where((c) => c.offersPractice).length, 1);
      expect(
        const AssessmentComponent(
          format: 'pending',
          status: 'conflict',
        ).offersPractice,
        isFalse,
      );
    },
  );

  test(
    'push taps accept allowlisted pages and a published article identifier',
    () {
      final article = NotificationDestination.parse({
        'target': 'article',
        'source': 'news',
        'article_id': '27',
      });
      expect(article?.page, NotificationPage.article);
      expect(article?.articleId, 27);
      expect(
        NotificationDestination.parse({
          'target': 'article',
          'source': '../workspace',
          'article_id': '27',
        })?.page,
        NotificationPage.inbox,
      );
      expect(
        NotificationDestination.parse({'target': 'https://example.test'})?.page,
        NotificationPage.inbox,
      );
      expect(
        NotificationDestination.parse({'target': 'timetable'})?.page,
        NotificationPage.timetable,
      );
      expect(NotificationDestination.parse({'target': 'pas-status'}), isNull);
      expect(
        NotificationDestination.parse(null, title: 'PAS is now open'),
        isNull,
      );
    },
  );

  test('calendar category and title suppress PAS events', () async {
    final client = ApiClient(client: MockClient((request) async {
      return http.Response(
        jsonEncode({
          'data': {
            'revision': 7,
            'events': [
              {'id': 1, 'title': 'PAS deadline'},
              {'id': 2, 'title': 'Submissions open', 'category': 'PAS'},
              {'id': 3, 'title': 'TMA deadline'},
            ],
          },
        }),
        200,
      );
    }));
    final data = (await client.getJson('/calendar'))['data'] as Map;
    expect(data['revision'], 7);
    expect((data['events'] as List).map((item) => (item as Map)['id']), [3]);
  });

  test('older website feeds cannot surface PAS announcements', () async {
    final client = ApiClient(
      client: MockClient((request) async {
        final article = request.url.path.endsWith('/1');
        return http.Response(
          jsonEncode({
            'data': article
                ? {'id': 1, 'title': 'PAS is open'}
                : {
                    'items': [
                      {'id': 1, 'title': 'PAS is open'},
                      {
                        'id': 2,
                        'title': 'Pass your course with steady practice',
                      },
                    ],
                  },
          }),
          200,
        );
      }),
    );
    final data = (await client.getJson('/posts/news'))['data'] as Map;
    expect((data['items'] as List).map((item) => (item as Map)['id']), [2]);
    await expectLater(
      client.getJson('/posts/news/1'),
      throwsA(
        isA<ApiException>().having((e) => e.statusCode, 'status code', 404),
      ),
    );
    final statuses = decodeWebsiteStatuses(
      jsonEncode([
        {'id': 1, 'title': 'PAS notice', 'text': 'See your dashboard'},
        {'id': 2, 'title': 'TMA deadline', 'text': 'Check the calendar'},
      ]),
      Uri.parse('https://nounupdate.com/fetch_statuses.php'),
    );
    expect(statuses.map((item) => item.id), ['2']);
  });
}
