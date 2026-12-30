import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noun_update_student_app/screens/community/room_rank_badge.dart';

void main(){
  testWidgets('Update Room shows distinct readable Arena rank stars and names',(tester) async {
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:Column(children:[
      RoomRankBadge(rank:{'stage':2,'name':'Novice','xp':250}),
      RoomRankBadge(rank:{'stage':8,'name':'Veteran','xp':8500}),
      RoomRankBadge(rank:{'stage':15,'name':'Hall of Fame','xp':80000}),
      RoomRankBadge(rank:null),
    ]))));
    expect(find.text('Novice · 2'),findsOneWidget);
    expect(find.text('Veteran · 8'),findsOneWidget);
    expect(find.text('Hall of Fame · 15'),findsOneWidget);
    final novice=tester.widget<Icon>(find.byIcon(Icons.star_outline_rounded));
    final veteran=tester.widget<Icon>(find.byIcon(Icons.stars_rounded));
    expect(novice.color,isNot(veteran.color));
    expect(find.byIcon(Icons.workspace_premium_rounded),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
