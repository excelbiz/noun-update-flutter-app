import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noun_update_student_app/core/api_client.dart';
import 'package:noun_update_student_app/core/protected_document.dart';
import 'package:noun_update_student_app/screens/protected_paper_reader.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ReaderApi extends ApiClient {
  final pages = <int>[];

  @override
  Future<Map<String, dynamic>> getJson(String path) async => switch (path) {
    '/app/bootstrap' => {'data': {'profile': {'id': 44}}},
    '/downloads/4/read' => {'data': {'pages': 3, 'revision': '0123456789abcdef'}},
    _ => throw StateError('Unexpected path $path'),
  };

  @override
  Future<ProtectedDocumentPage> getInteractiveProtectedPage(String readerPath, int page, String revision,
      {required bool lite}) async {
    pages.add(page);
    return ProtectedDocumentPage(base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4//8/AAX+Av4N70a4AAAAAElFTkSuQmCC'), const [], aspectRatio: 1);
  }
}

void main() {
  testWidgets('a protected reader keeps page bookmarks without Premium profile data', (tester) async {
    const channel = MethodChannel('nounupdate/protected_reader');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({'noun_central_access_token': 'test-session'});
    final api = _ReaderApi();
    Widget reader() => MaterialApp(home: ProtectedPaperReader.summary(api: api, path: '/downloads/4', title: 'Protected summary'));

    await tester.pumpWidget(reader());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Next page'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Page bookmark'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bookmark this page'));
    await tester.pumpAndSettle();
    expect(find.text('Bookmarked page 2.'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('nu-protected-position-v1.44./downloads/4.bookmark'), 2);
    await tester.tap(find.byTooltip('Previous page'));
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpWidget(reader());
    await tester.pumpAndSettle();
    expect(api.pages.last, 1);
    await tester.tap(find.byTooltip('Page bookmark'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Go to page 2'));
    await tester.pumpAndSettle();
    expect(api.pages.last, 2);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 200));
  });
}
