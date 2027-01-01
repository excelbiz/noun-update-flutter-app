import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noun_update_student_app/core/api_client.dart';
import 'package:noun_update_student_app/screens/free_lecture_centre.dart';
import 'package:noun_update_student_app/screens/semester_learning.dart';

void main() {
  test('Semester price display uses only the server quote', () {
    expect(semesterPriceLabel(200000), '₦2,000');
    expect(semesterPriceLabel(700000), '₦7,000');
    expect(semesterPriceLabel('250000'), '₦2,500');
    expect(semesterPriceLabel(null), isNull);
    expect(semesterPriceLabel(-1), isNull);
  });
  testWidgets('Free lecture catalogue is course-filtered without sign-in or payment', (tester) async {
    Uri? requested;
    final client = MockClient((request) async {
      requested=request.url;
      expect(request.headers.containsKey('Authorization'), isFalse);
      return http.Response(jsonEncode({'data':{'items':[{
        'youtube_id':'AbcDEF12_-3','category':'coursevideo','course_code':'PHS401',
        'module_number':1,'unit_number':1,'title':'Health promotion lecture','caption':'',
      }],'has_more':false}}),200);
    });
    await tester.pumpWidget(MaterialApp(home:FreeLectureCentre(api:ApiClient(), initialCourse:'PHS401', client:client)));
    await tester.pumpAndSettle();
    expect(requested?.path,'/api/youtube-lectures.php');
    expect(requested?.queryParameters['course'],'PHS401');
    expect(find.text('Health promotion lecture'), findsOneWidget);
    expect(find.text('Free video lectures'), findsOneWidget);
    expect(find.textContaining('subscription required'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
