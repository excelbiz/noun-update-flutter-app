import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noun_update_student_app/core/api_client.dart';
import 'package:noun_update_student_app/core/public_content_cache.dart';

void main() {
  test('Data Saver reuses downloaded news and cold offline launch reads its saved cache', () async {
    final dir = await Directory.systemTemp.createTemp('noun-app-cache-');
    addTearDown(() => dir.delete(recursive: true));
    var requests = 0;
    var off = false;
    final cache = PublicContentCache(directory: () async => dir);
    final httpClient = MockClient((_) async {
      requests++;
      if (off) throw const SocketException('diagnostic /home/website/file');
      return http.Response('{"data":{"items":[{"title":"Course announcement"}]}}', 200);
    });
    final online = ApiClient(client: httpClient, cache: cache, saveData: () => true, offline: () async => false);
    final latest = await online.getJson('/posts/news');
    expect(await online.getJson('/posts/news'), latest);
    expect(requests, 1);
    off = true;
    final offline = ApiClient(client: httpClient, cache: cache, offline: () async => true);
    expect(await offline.getJson('/posts/news'), latest);
    expect(requests, 1);
    await expectLater(offline.getJson('/posts/blog'), throwsA(isA<ApiException>().having((e) => e.code, 'offline', 'NETWORK_UNAVAILABLE')));
    expect(PublicContentCache.allows('/wallet'), isFalse);
    expect(PublicContentCache.allows('/study-hub/status'), isFalse);
    expect(PublicContentCache.allows('/downloads/1/read'), isFalse);
  });

  test('transport failures and server errors do not display URLs or storage paths', () async {
    final api = ApiClient(client: MockClient((_) async => throw http.ClientException('https://nounupdate.com/private/route')));
    await expectLater(api.getJson('/calendar'), throwsA(isA<ApiException>().having((e) => e.message, 'message', isNot(contains('https://')))));
    expect(studentMessage('SQLSTATE: Reading /home/nounuser/storage/file.php'), isNot(contains('/home/')));
    expect(studentMessage(const ApiException('Your wallet could not be checked.')), 'Your wallet could not be checked.');
  });
}
