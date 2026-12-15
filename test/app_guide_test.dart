import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:noun_update_student_app/core/appearance.dart';
import 'package:noun_update_student_app/core/feature_help.dart';
import 'package:noun_update_student_app/screens/app_guide.dart';
import 'package:noun_update_student_app/widgets/native_ui.dart';

void main() {
  testWidgets(
    'a first-time reader can search, step through help and open a tool',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await Appearance.instance.load();
      String? opened;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: FilledButton(
                onPressed: () =>
                    pushNu(context, AppGuide(onOpen: (id) => opened = id)),
                child: const Text('Open guide'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open guide'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'CGPA');
      await tester.pumpAndSettle();
      await tester.tap(find.text('CGPA Calculator'));
      await tester.pumpAndSettle();
      expect(find.text('Step 1 of 3'), findsOneWidget);
      await tester.tap(find.text('Next step'));
      await tester.pumpAndSettle();
      expect(find.text('Step 2 of 3'), findsOneWidget);
      await tester.tap(find.text('Open this tool'));
      await tester.pumpAndSettle();
      expect(opened, 'cgpa-calculator');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'first-use help opens once, fits large text and stays available on demand',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await Appearance.instance.load();
      tester.view.physicalSize = const Size(320, 710);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.65),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: Builder(builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => pushNu(
                context,
                const NuPage(title: 'Course Materials', child: Center(child: Text('Course search'))),
                introduction: guideForService('courses'),
              ),
              child: const Text('Launch tool'),
            ),
          )),
        ),
      );
      final purpose = find.text(guideForService('courses')!.purpose);
      await tester.tap(find.text('Launch tool'));
      await tester.pumpAndSettle();
      expect(purpose, findsOneWidget);
      expect(find.text('Course search'), findsNothing);
      final skip = find.text('Skip introduction');
      await tester.ensureVisible(skip);
      await tester.tap(skip);
      await tester.pumpAndSettle();
      expect(find.text('Course search'), findsOneWidget);
      expect(purpose, findsNothing);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Launch tool'));
      await tester.pumpAndSettle();
      expect(find.text('Course search'), findsOneWidget);
      expect(purpose, findsNothing);
      await tester.tap(find.byTooltip('How to use this page'));
      await tester.pumpAndSettle();
      expect(purpose, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
