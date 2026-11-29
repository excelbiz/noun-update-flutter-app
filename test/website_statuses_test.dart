import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noun_update_student_app/core/api_client.dart';
import 'package:noun_update_student_app/core/website_statuses.dart';
import 'package:noun_update_student_app/widgets/status_updates.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'statuses use the public website feed with no account headers',
    () async {
      final api = ApiClient(
        client: MockClient((request) async {
          expect(request.url.path, '/fetch_statuses.php');
          expect(request.headers['X-Requested-With'], 'XMLHttpRequest');
          expect(request.headers.containsKey('Authorization'), isFalse);
          return http.Response(
            jsonEncode({
              'statuses': [
                {'id': 3, 'file_path': 'welcome.mp4', 'caption': 'Welcome'},
                {
                  'id': 2,
                  'full_path': '//nounupdate.com/status_uploads/poster.webp',
                  'file_type': 'img',
                },
                {
                  'id': 1,
                  'file_type': 'text',
                  'caption': 'A short announcement',
                },
              ],
              'viewer_session_id': 'unused-by-mobile',
            }),
            200,
          );
        }),
      );

      final statuses = await api.getWebsiteStatuses();
      expect(statuses.map((status) => status.id), ['3', '2', '1']);
      expect(statuses.map((status) => status.kind), [
        StatusMedia.video,
        StatusMedia.image,
        StatusMedia.text,
      ]);
      expect(statuses.first.media?.path, '/status_uploads/welcome.mp4');
      expect(statuses.last.caption, 'A short announcement');
    },
  );

  test('a stale or unexpected URL cannot start a media load', () {
    final site = Uri.parse('https://nounupdate.com/fetch_statuses.php');
    final statuses = decodeWebsiteStatuses(
      jsonEncode([
        {'id': 1, 'src': '//example.test/a.mp4'},
        {'id': 2, 'src': 'javascript:example()'},
        {'id': 3, 'src': '/status_uploads/recording.mp3'},
        {'id': 3, 'src': '/status_uploads/recording.mp3'},
      ]),
      site,
    );
    expect(statuses.single.id, '3');
    expect(statuses.single.kind, StatusMedia.audio);
    expect(decodeWebsiteStatuses('{"statuses":[]}', site), isEmpty);
  });

  testWidgets(
    'text statuses advance only while playing and update viewed rings',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final feed = Future.value(const [
        WebsiteStatus(
          id: '1',
          kind: StatusMedia.text,
          title: 'NOUN Update',
          caption: 'Registration is open',
          postedAt: '',
        ),
        WebsiteStatus(
          id: '2',
          kind: StatusMedia.text,
          title: 'NOUN Update',
          caption: 'Check your study centre',
          postedAt: '',
        ),
      ]);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatusUpdates(feed: feed, refresh: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Registration is open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byTooltip('Pause status'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 10));
      expect(find.byType(StatusViewer), findsOneWidget);
      expect(find.text('1 / 2'), findsOneWidget);

      await tester.tap(find.byTooltip('Play status'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      expect(find.text('2 / 2'), findsOneWidget);
      await tester.tap(find.byTooltip('Previous status'));
      await tester.pump();
      expect(find.text('1 / 2'), findsOneWidget);
      await tester.tap(find.byTooltip('Close status'));
      await tester.pumpAndSettle();
      expect(find.byType(StatusViewer), findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getStringList('noun-status-viewed'),
        containsAll(['1|', '2|']),
      );
    },
  );
}
