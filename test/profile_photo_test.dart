import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noun_update_student_app/core/api_client.dart';
import 'package:noun_update_student_app/core/profile_photo.dart';
import 'package:noun_update_student_app/screens/profile_photo.dart';

class MemorySession extends SessionStore {
  String? access = List.filled(64, 'a').join();
  @override
  Future<String?> readAccessToken() async => access;
  @override
  Future<String?> readRefreshToken() async => null;
  @override
  Future<void> clear() async => access = null;
  @override
  Future<void> saveTokens(
          {required String accessToken, required String refreshToken}) async =>
      access = accessToken;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final jpeg = Uint8List.fromList([255, 216, 255, 217]);
  const revision = '4b5b62abfd3f0cade48e20820423ceb7';
  test('the client rejects exactly 150 KB without sending a request', () async {
    var requests = 0;
    final api = ApiClient(
        sessionStore: MemorySession(),
        client: MockClient((r) async {
          requests++;
          expect(r.url.queryParameters, {'route': '/profile/photo'});
          expect(r.headers['authorization'], closeToBearer);
          expect(r.headers['content-type'], 'image/jpeg');
          expect(r.bodyBytes.length, 149999);
          expect(r.followRedirects, isFalse);
          return http.Response(
              jsonEncode({
                'data': {'revision': revision}
              }),
              200);
        }));
    for (final n in [0, 150000, 150001]) {
      await expectLater(
          api.uploadProfilePhoto(Uint8List(n)), throwsA(isA<ApiException>()));
    }
    expect(requests, 0);
    expect(await api.uploadProfilePhoto(Uint8List(149999)), revision);
    expect(requests, 1);
  });
  test(
      'account-scoped photo cache reloads on a fresh page and never crosses sign-out',
      () async {
    final wait = Completer<http.Response>();
    final api = ApiClient(
        sessionStore: MemorySession(), client: MockClient((r) => wait.future));
    final photos = ProfilePhoto(api);
    final pending = photos.sync('1', revision);
    await Future<void>.delayed(Duration.zero);
    await api.clearSession();
    await photos.sync(null, null);
    wait.complete(http.Response.bytes(jpeg, 200,
        headers: {'content-type': 'image/jpeg'}));
    await pending;
    expect(photos.bytes, isNull);
    photos.dispose();
  });
  test('a new device fetches the revision and removal updates all listeners',
      () async {
    var downloaded = 0, deleted = 0;
    final api = ApiClient(
        sessionStore: MemorySession(),
        client: MockClient((r) async {
          if (r.method == 'GET') {
            downloaded++;
            return http.Response.bytes(jpeg, 200,
                headers: {'content-type': 'image/jpeg'});
          }
          expect(r.method, 'DELETE');
          deleted++;
          return http.Response('{"data":{"revision":null}}', 200);
        }));
    final model = ProfilePhoto(api);
    addTearDown(model.dispose);
    await model.sync('1', revision);
    expect(model.bytes, jpeg);
    await model.sync('1', revision);
    expect(downloaded, 1);
    await model.remove();
    expect(model.bytes, isNull);
    expect(deleted, 1);
  });
  test('pan and zoom clamps the square to the image used by the preview', () {
    expect(squarePhotoCrop(1200, 600, 1, const Offset(0, 0)),
        const Rect.fromLTWH(0, 0, 600, 600));
    expect(squarePhotoCrop(510, 1020, 2, const Offset(900, 990)),
        const Rect.fromLTWH(255, 765, 255, 255));
  });
}

final closeToBearer = matches(r'^Bearer a{64}$');
