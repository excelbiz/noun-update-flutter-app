import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noun_update_student_app/core/api_client.dart';
import 'package:noun_update_student_app/core/study_coach_store.dart';

class _Scope extends SessionStore {
  bool active = true;
  @override
  Future<String?> readAccessToken() async => active ? 'offline-study-fixture' : null;
  @override
  Future<String?> readCoachScope() async => active ? 'abcdef0123456789abcdef0123456789' : null;
  @override
  Future<void> clear() async { active = false; }
}

void main() {
  test('downloaded lessons and flashcard ratings survive offline, then sync once', () async {
    final folder = await Directory.systemTemp.createTemp('noun-offline-plan-');
    addTearDown(() => folder.delete(recursive: true));
    var offline = false;
    final requests = <Map<String, dynamic>>[];
    final cards = [{'id':5,'front':'Prompt','back':'Answer'},{'id':6,'front':'Prompt 2','back':'Answer 2'}];
    final api = ApiClient(offline: () async => offline, sessionStore: _Scope(),client: MockClient((request) async {
      requests.add(Map<String, dynamic>.from(jsonDecode(request.body) as Map));
      final data=request.url.queryParameters['mobile_action']=='flashcard-rate'
        ? {'session':{'id':3,'cards':cards,'current_position':1},'schedule':{'interval_days':3}}
        : {'completed':true,'points_awarded':15};
      return http.Response(jsonEncode({'data':data}),200,headers:{'content-type':'application/json'});
    }));
    final clock = DateTime.utc(2026,12,23,20);
    final store = StudyCoachStore(api,folder:()async=>folder,clock:()=>clock);
    await store.rememberHome({'active':true,'study_offline_seconds':3600});
    expect(await store.rememberPractice('sprint_7',{'id':7,'course':'GST111','title':'Main idea'}),isTrue);
    expect(await store.rememberPractice('cards_GST111_due',{'session':{'id':3,'cards':cards,'current_position':0}}),isTrue);
    offline = true;
    final reopened = StudyCoachStore(api,folder:()async=>folder,clock:()=>clock);
    expect((await reopened.offlineHome())?['offline_sprints'],isNotEmpty);
    const lesson = {'request_id':'aa000000000000000000000000000000'};
    const rating = {'request_id':'bb000000000000000000000000000000','session_id':3,'card_id':5,'rating':'good','response_ms':200};
    expect(await reopened.submitPractice('/study-hub/complete?module=7',lesson,'sprint_7'),{'pending':true});
    expect(await reopened.submitPractice('/study-hub/flashcard-rate',rating,'cards_GST111_due'),{'pending':true});
    expect((await reopened.offlinePractice('cards_GST111_due'))?['session']['current_position'],1);
    expect((await reopened.offlinePractice('sprint_7'))?['queued_answer'],lesson);
    for (var i = 100; i < 135; i++) {
      expect(await reopened.rememberPractice('sprint_$i', {'id': i}), isTrue);
    }
    expect((await reopened.offlinePractice('cards_GST111_due'))?['pending_reviews'],1);
    expect((await reopened.offlinePractice('sprint_7'))?['queued_answer'],lesson);
    expect(requests,isEmpty);
    offline=false;
    await reopened.sync();
    await reopened.sync();
    expect(requests,[lesson,rating]);
    expect((await reopened.offlinePractice('cards_GST111_due'))?['pending_reviews'],0);
    await api.clearSession();
    expect(await reopened.offlinePractice('cards_GST111_due'),isNull);
  });

  test('offline practice expires with the Study Hub lease', () async {
    final folder = await Directory.systemTemp.createTemp('noun-offline-expiry-');
    addTearDown(() => folder.delete(recursive: true));
    var now=DateTime.utc(2026,12,23,20);
    final api=ApiClient(sessionStore:_Scope(),offline:()async=>true);
    final store=StudyCoachStore(api,folder:()async=>folder,clock:()=>now);
    await store.rememberHome({'active':true,'study_offline_seconds':60});
    await store.rememberPractice('revision_plan',{'items':[]});
    expect(await store.offlinePractice('revision_plan'),isNotNull);
    now=now.add(const Duration(minutes:1));
    expect(await store.offlinePractice('revision_plan'),isNull);
  });
}
