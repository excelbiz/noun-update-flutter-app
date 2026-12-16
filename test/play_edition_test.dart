import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noun_update_student_app/core/api_client.dart';
import 'package:noun_update_student_app/core/app_config.dart';
import 'package:noun_update_student_app/core/content_links.dart';

class _Session extends SessionStore {
  @override
  Future<String?> readAccessToken() async => 'fixture-token';
}

void main() {
  test('Play keeps existing study access and prevents wallet checkout', () async {
    final requests = <http.Request>[];
    final api = ApiClient(sessionStore: _Session(), client: MockClient((request) async {
      requests.add(request);
      return http.Response('{"data":{}}', 200);
    }));
    if (!AppConfig.playStoreEdition) {
      await api.postJson('/wallet/fund', {'amount_kobo': 120000});
      expect(requests.single.url.queryParameters['route'], '/wallet/fund');
      return;
    }

    for (final route in [
      '/wallet/fund', '/premium/purchase', '/premium-papers/1/buy',
      '/mock/activate', '/study-hub/subscribe', '/exam-summaries/quote', '/exam-summaries/purchase', '/tma-solver/answer',
    ]) {
      await expectLater(api.postJson(route, {}), throwsA(isA<ApiException>()));
    }
    expect(requests, isEmpty);
    await api.postJson('/course-summary?action=summarize_init', {
      'course_code': 'GST101', 'expected_price': 1000,
    });
    expect(requests.single.body, '{"course_code":"GST101"}');
    expect(requests.single.headers['x-noun-distribution'], 'play');
    expect(contentLink('https://nounupdate.com/wallet.php'), isNull);
    expect(contentLink('https://nounupdate.com/news'), isNotNull);
  });
}
