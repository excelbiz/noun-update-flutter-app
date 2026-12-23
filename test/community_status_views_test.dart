import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noun_update_student_app/core/api_client.dart';
import 'package:noun_update_student_app/screens/community/community_statuses.dart';
import 'package:noun_update_student_app/screens/community/community_updates.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SignedIn extends SessionStore {
  @override
  Future<String?> readAccessToken() async => 'test-status-session';
}

http.Response _json(Map<String, dynamic> value, [int code=200]) =>
    http.Response(jsonEncode(value),code,headers:{'content-type':'application/json'});

void main() {
  testWidgets('the private viewer checks fresh access before showing a status', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final now=DateTime.now().millisecondsSinceEpoch~/1000;
    final item={'id':'b'*32,'room':'course-gst111','sender_id':'2','sender':'Group member','text':'Private revision reminder',
      'time':now,'expires_at':now+86400,'kind':'text','audience':'GST111','mine':false};
    var opened=0;
    final api=ApiClient(offline:()async=>false,sessionStore:_SignedIn(),client:MockClient((request)async {
      final route=request.url.queryParameters['route'];
      if (route=='/community/statuses') return _json({'data':{'items':[item], 'audiences':[
        {'id':'course-gst111','kind':'course','title':'GST111'},
      ]}});
      if (route=='/community/rooms/course-gst111/status/${item['id']}') {
        opened++;
        return _json({'error':{'message':'This status is no longer available.'}},404);
      }
      return _json({'statuses':[]});
    }));
    await tester.pumpWidget(MaterialApp(home:CommunityStatusViews(api:api,accountId:'1',official:Future.value([]))));
    await tester.pumpAndSettle();
    expect(find.text('New statuses'),findsOneWidget);
    await tester.tap(find.text('Group member'));
    await tester.pumpAndSettle();
    expect(opened,1);
    expect(find.text('Private revision reminder'),findsNothing);
    expect(find.text('This status couldn’t load.'),findsOneWidget);
  });

  testWidgets('posting a status requires an explicit course audience', (tester) async {
    final posts=<Map>[];
    final api=ApiClient(offline:()async=>false,sessionStore:_SignedIn(),client:MockClient((request)async {
      expect(request.url.queryParameters['route'],'/community/rooms/course-gst111/messages');
      posts.add(jsonDecode(request.body) as Map);
      return _json({'data':{'id':'1'}});
    }));
    await tester.pumpWidget(MaterialApp(home: CommunityUpdateComposer(api:api,status:true,rooms:const [
      {'id':'general','kind':'general','title':'NOUN General'},
      {'id':'course-gst111','kind':'course','title':'GST111'},
    ])));
    await tester.enterText(find.byType(TextField),'Read Unit 2 together');
    await tester.ensureVisible(find.text('Share status'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share status'));
    await tester.pumpAndSettle();
    expect(posts,isEmpty);
    expect(find.text('Choose the group that can see your status.'),findsOneWidget);
    final audience=find.byType(DropdownButtonFormField<String>);
    await tester.ensureVisible(audience);
    await tester.pumpAndSettle();
    await tester.tap(audience);
    await tester.pumpAndSettle();
    expect(find.text('NOUN General'),findsNothing);
    await tester.tap(find.text('GST111').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Share status'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share status'));
    await tester.pumpAndSettle();
    expect(posts.single['category'],'status');
  });
}
