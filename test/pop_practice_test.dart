import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noun_update_student_app/core/api_client.dart';
import 'package:noun_update_student_app/core/green_glass.dart';
import 'package:noun_update_student_app/screens/native_pop_practice.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _PopApi extends ApiClient {
  final paths = <String>[];
  @override
  Future<Map<String,dynamic>> getJson(String path) async {
    paths.add(path);
    const paper = {'id':'mth301-r1','course_code':'MTH301','title':'Methods of analysis',
      'difficulty':'moderate','level':300,'question_count':2};
    if (path == '/pop-practice/mth301-r1') return {'data':{...paper,'instructions':'Write clear steps in your notebook.',
      'questions':[
        {'prompt':'Explain how you would test whether a series converges.', 'marks':10,
          'model_answer':'Choose a convergence test and justify why it applies.'},
        {'prompt':'Explain the limits of your chosen test.', 'marks':5},
      ]}};
    return {'data': {'items': [paper]}};
  }
}

Future<void> _capture(WidgetTester tester, GlobalKey boundary, String file) async {
  await tester.runAsync(() async {
    final layer = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await layer.toImage(pixelRatio: 2);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory('screenshots')..createSync(recursive: true);
    File('${dir.path}/green-glass-pop-$file.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    img.dispose();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final assets = {
      'NUSans': 'assets/fonts/NUSans-Regular.ttf',
      'MaterialIcons': '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    };
    for (final asset in assets.entries) {
      final font = File(asset.value);
      if (font.existsSync()) {
        await (FontLoader(asset.key)..addFont(Future.value(ByteData.sublistView(font.readAsBytesSync())))).load();
      }
    }
  });
  for (final mode in [Brightness.light, Brightness.dark]) {
    testWidgets('POP written paper resumes, reviews and stays native in ${mode.name}', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(390,844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = _PopApi();
      final boundary = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(key:boundary, child:MaterialApp(
        theme:buildGreenGlass(brightness:mode), debugShowCheckedModeBanner:false,
        home:NativePopPractice(api:api,scope:'student-1',courses:const ['MTH301']),
      )));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ActionChip,'MTH301'));
      await tester.pumpAndSettle();
      expect(api.paths, contains('/pop-practice?course=MTH301'));
      await _capture(tester,boundary,'catalogue-${mode.name}');
      final row = find.text('MTH301 · Methods of analysis');
      await tester.ensureVisible(row);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.text('Choose a convergence test and justify why it applies.'), findsNothing);
      final attempted = find.text('I attempted this question');
      await tester.ensureVisible(attempted);
      await tester.tap(attempted);
      await tester.pumpAndSettle();
      expect(find.text('Question 1 / 2 · 1 attempted'),findsOneWidget);
      await _capture(tester,boundary,'paper-${mode.name}');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.text('Question 1 / 2 · 1 attempted'),findsOneWidget);
      final review = find.text('Review model answers');
      await tester.ensureVisible(review);
      await tester.tap(review);
      await tester.pumpAndSettle();
      expect(find.text('Choose a convergence test and justify why it applies.'), findsOneWidget);
      await _capture(tester,boundary,'review-${mode.name}');
      expect(tester.takeException(),isNull);
    });
  }
}
