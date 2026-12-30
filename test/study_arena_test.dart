import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/material.dart';
import 'package:noun_update_student_app/core/api_client.dart';
import 'package:noun_update_student_app/core/app_config.dart';
import 'package:noun_update_student_app/screens/study_arena.dart';

class _ArenaApi extends ApiClient {
  final List<Map<String,dynamic>> requests=[];
  @override
  Future<Map<String,dynamic>> postJson(String path,Map<String,dynamic> body,{String? idempotencyKey}) async {
    requests.add({'path':path,...body});
    return {'data':{
      'account_id':'1','semester':'2027_1','course':body['course'],
      'players':[{'id':'2','alias':'Bola','rank':'Recruit','xp':0}],
      'leaderboard':[],'lifetime_xp':250,
      'rank':{'stage':2,'name':'Novice','threshold':250,'next':750},
      'levels':[[0,'Recruit'],[250,'Novice']],
      'reward_xp':0,'reserved_minor':0,'claims_open':false,'rewards_available':true,'claims':[],
    }};
  }
}

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Play blocks wallet reward claim route',(){
    expect(AppConfig.blocksExternalCheckout(Uri.parse('/arena/redeem')),isTrue);
  });
  testWidgets('Arena only offers registered courses; opt in before ping', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final api=_ArenaApi();
    await tester.pumpWidget(MaterialApp(home:StudyArenaPage(api:api,accountId:'1',semester:'2027_1',courses:const ['GST111','GST112'])));
    await tester.pumpAndSettle();
    expect(api.requests.single,containsPair('course','GST111'));
    expect(api.requests.single,containsPair('online',false));
    expect(find.text('Novice · Level 2/15'),findsOneWidget);
    expect(find.text('Bola'),findsOneWidget);
    final button=find.widgetWithText(FilledButton,'Ping');
    expect(tester.widget<FilledButton>(button).onPressed,isNull);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(api.requests.last,containsPair('online',true));
    expect(tester.widget<FilledButton>(button).onPressed,isNotNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
