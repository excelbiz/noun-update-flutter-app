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

  test(
    'status duration follows content and expired updates stay out of the feed',
    () {
      final statuses = decodeWebsiteStatuses(
        jsonEncode([
          {
            'id': 1,
            'caption': 'A short text post',
            'created_at': '2026-12-12 13:00:00',
          },
          {
            'id': 2,
            'file_type': 'poster',
            'src': 'poster.png',
            'created_at': '2026-12-13 11:00:00',
          },
          {
            'id': 3,
            'caption': List.filled(72, 'word').join(' '),
            'link_url': '/news/',
          },
          {'id': 4, 'file_type': 'image', 'src': 'photo.jpg'},
        ]),
        Uri.parse('https://nounupdate.com/fetch_statuses.php'),
        now: DateTime.utc(2026, 12, 13, 12),
      );
      expect(statuses.map((status) => status.id), ['2', '3', '4']);
      expect(statuses.map((status) => status.readingTime.inSeconds), [
        20,
        30,
        10,
      ]);
      expect(statuses[1].link.toString(), 'https://nounupdate.com/news/');
    },
  );

  testWidgets(
    'text statuses advance only while playing and update viewed rings',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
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
      expect(find.text('1 / 2'), findsOneWidget);
      await tester.pump(const Duration(seconds: 7));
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

  testWidgets('holding an update pauses the timer and swiping down closes it', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              child: const Text('View status'),
              onPressed: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => StatusViewer(
                    items: const [
                      WebsiteStatus(
                        id: '1',
                        title: 'NOUN Update',
                        caption: 'Revision starts here',
                        postedAt: '',
                        kind: StatusMedia.text,
                      ),
                    ],
                    start: 0,
                    onView: (_) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('View status'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final content = find.text('Revision starts here');
    final touch = await tester.startGesture(tester.getCenter(content));
    await tester.pump(const Duration(seconds: 19));
    expect(content, findsOneWidget);
    await touch.cancel();
    await tester.drag(content, const Offset(0, 180));
    await tester.pumpAndSettle();
    expect(find.byType(StatusViewer), findsNothing);
  });
}
