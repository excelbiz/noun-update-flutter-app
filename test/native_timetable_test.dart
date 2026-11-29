import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:noun_update_student_app/core/api_client.dart';
import 'package:noun_update_student_app/core/app_theme.dart';
import 'package:noun_update_student_app/screens/native_timetable.dart';

class _TimetableApi extends ApiClient {
  _TimetableApi({this.mismatch=false,this.faculty,this.offline=false});
  final bool mismatch,offline;
  final String? faculty;

  @override
  Future<Map<String,dynamic>> getJson(String path) async {
    if(offline)throw const ApiException('Offline');
    expect(path,contains('/timetable?courses='));
    if(faculty!=null)expect(Uri.parse(path).queryParameters['faculty'],faculty);
    return {'data':{
      'current_period':'2026_2',
      if(faculty!=null)...{'faculty_id':'computing','exam_batch':'A','faculty_options':[{'id':'computing','label':'Faculty of Computing'}]},
      'source_period':mismatch?'2026_1':'2026_2',
      'period_mismatch':mismatch,
      'items':[
        {
          'course_code':'CIT411','course_title':'Internet Programming','day':'Day 2',
          'date':'2026-10-20','time':'9:00 am','exam_type':'POP','assessment_format':'pop','classification_status':'verified',
          'exam_datetime':'2026-10-20T09:00:00+01:00','is_past':false,
        },
        {
          'course_code':'GST302','course_title':'Business Creation and Growth','day':'Day 5',
          'date':'2026-10-23','time':'8:00 am','exam_type':'CBT','assessment_format':'e_exam','classification_status':'verified',
          'exam_datetime':'2026-10-23T08:00:00+01:00','is_past':false,
        },
      ],
      'missing_courses':['CIT999'],
      'next_exam':{
        'course_code':'CIT411','course_title':'Internet Programming','day':'Day 2',
        'date':'2026-10-20','time':'9:00 am','exam_type':'POP','assessment_format':'pop','classification_status':'verified',
        'exam_datetime':'2026-10-20T09:00:00+01:00','is_past':false,
      },
    }};
  }
}

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(()=>SharedPreferences.setMockInitialValues({}));
  test('timetable snapshot identifies the next general timetable entry',()async{
    final snapshot=await TimetableSnapshot.fetch(_TimetableApi(),['CIT411','GST302','CIT999']);
    expect(snapshot.currentPeriod,'2026_2');
    expect(snapshot.periodMismatch,isFalse);
    expect(snapshot.items,hasLength(2));
    expect(snapshot.missingCourses,['CIT999']);
    expect(snapshot.nextExam?.courseCode,'CIT411');
    expect(snapshot.nextExamSummary,'CIT411 · 2026-10-20 · 9:00 am · general timetable');
  });

  test('uses the server faculty and batch result rather than inferring one in Flutter',()async{
    final snapshot=await TimetableSnapshot.fetch(_TimetableApi(faculty:'Faculty of Computing'),
      ['CIT411'],faculty:'Faculty of Computing');
    expect(snapshot.facultyId,'computing');
    expect(snapshot.batch,'A');
    final restored=TimetableSnapshot.fromJson(snapshot.toJson());
    expect(restored.facultyId,snapshot.facultyId);
    expect(restored.batch,snapshot.batch);
    expect(restored.nextExam,isNull,reason:'Offline snapshots do not promise a next exam.');
  });

  testWidgets('native timetable renders matched exams and missing course warning',(tester)async{
    tester.view.physicalSize=const Size(390,844);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(theme:buildAppTheme(),home:NativeTimetable(
      api:_TimetableApi(),courses:const ['CIT411','GST302','CIT999'],onManageCourses:(){},
    )));
    await tester.pumpAndSettle();
    expect(find.text('2026_2 Exam Timetable'),findsOneWidget);
    expect(find.text('CIT411'),findsWidgets);
    expect(find.text('POP examination'),findsWidgets);
    await tester.scrollUntilVisible(find.text('GST302'),150,scrollable:find.byType(Scrollable).first);
    expect(find.text('E-Examination'),findsOneWidget);
    await tester.scrollUntilVisible(find.text('Courses not found'),300,scrollable:find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text('CIT999'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });

  testWidgets('native timetable warns when imported period is stale',(tester)async{
    tester.view.physicalSize=const Size(390,844);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(theme:buildAppTheme(),home:NativeTimetable(
      api:_TimetableApi(mismatch:true),courses:const ['CIT411'],onManageCourses:(){},
    )));
    await tester.pumpAndSettle();
    expect(find.textContaining('different academic period'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
  testWidgets('explicitly saved timetable reopens offline for the same student and course set',(tester)async{
    const courses=['CIT411','GST302','CIT999'];
    Widget app({required bool offline,required String scope})=>MaterialApp(theme:buildAppTheme(),home:NativeTimetable(
      key:ValueKey('$scope-$offline'),api:_TimetableApi(offline:offline),scope:scope,courses:courses,onManageCourses:(){},
    ));
    await tester.pumpWidget(app(offline:false,scope:'student-1'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Save timetable offline'),250,scrollable:find.byType(Scrollable).first);
    await tester.tap(find.text('Save timetable offline'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(app(offline:true,scope:'student-1'));
    await tester.pumpAndSettle();
    expect(find.text('Saved timetable · offline copy'),findsOneWidget);
    expect(find.text('Next timetable entry'),findsNothing);
    await tester.pumpWidget(app(offline:true,scope:'student-2'));
    await tester.pumpAndSettle();
    expect(find.text('Your timetable could not be loaded. Please retry.'),findsOneWidget);
  });

}

