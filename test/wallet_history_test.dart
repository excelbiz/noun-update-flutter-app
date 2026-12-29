import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noun_update_student_app/core/api_client.dart';
import 'package:noun_update_student_app/screens/wallet_history.dart';

class LedgerApi extends ApiClient {
  @override
  Future<Map<String,dynamic>> getJson(String path)async{
    if(path=='/wallet/history')return {'data':{'account_id':'12','items':[
      {'id':'2','reference':'TX2','type':'credit','title':'Website deposit','amount_kobo':50000},
    ],'next_cursor':'2'}};
    if(path=='/wallet/history?before=2')return {'data':{'account_id':'12','items':[
      {'id':'1','reference':'TX1','type':'debit','title':'Course purchase','amount_kobo':20000},
    ],'next_cursor':null}};
    throw const ApiException('Unexpected fixture request');
  }
}
void main(){
  testWidgets('Wallet history fetches independently, paginates and filters',(tester)async{
    await tester.pumpWidget(MaterialApp(home:WalletHistoryPage(api:LedgerApi(),accountId:'12')));
    await tester.pumpAndSettle();
    expect(find.text('Website deposit'),findsOneWidget);
    await tester.tap(find.text('Load older transactions'));
    await tester.pumpAndSettle();
    expect(find.text('Course purchase'),findsOneWidget);
    await tester.tap(find.text('Debits'));
    await tester.pumpAndSettle();
    expect(find.text('Website deposit'),findsNothing);
    expect(find.text('Course purchase'),findsOneWidget);
  });
}
