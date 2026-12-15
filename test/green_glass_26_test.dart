import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noun_update_student_app/core/app_support.dart';
import 'package:noun_update_student_app/core/appearance.dart';
import 'package:noun_update_student_app/core/green_glass.dart';
import 'package:noun_update_student_app/core/personal_style.dart';
import 'package:noun_update_student_app/widgets/scholar_card.dart';
import 'package:noun_update_student_app/widgets/study_path.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('each palette changes accents and banners while preserving error colours', () {
    for (final brightness in Brightness.values) {
      final themes = GlassStyle.values.map((style) =>
          buildGreenGlass(style:style,brightness:brightness)).toList();
      expect(themes.map((theme)=>theme.colorScheme.primary).toSet(), hasLength(9));
      expect(themes.map((theme)=>theme.extension<GreenGlass>()!.bannerStart).toSet(), hasLength(9));
      expect(themes.map((theme)=>theme.colorScheme.error).toSet(), hasLength(1));
      expect(themes.every((theme)=>theme.brightness==brightness),isTrue);
    }
  });

  testWidgets('every profile style changes its cover', (tester) async {
    final colors = <Color>{};
    for (final profile in ScholarStyle.values) {
      await tester.pumpWidget(MaterialApp(home:Scaffold(body:ScholarCard(name:'NOUN Student',style:profile))));
      await tester.pumpAndSettle();
      final card=tester.widget<AnimatedContainer>(
        find.descendant(of:find.byType(ScholarCard),matching:find.byType(AnimatedContainer)).first,
      );
      final gradient=(card.decoration as BoxDecoration).gradient as LinearGradient;
      colors.add(gradient.colors.first);
    }
    expect(colors,hasLength(6));
  });

  test('style, schedule and reduced motion survive a settings reload', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final appearance = Appearance.instance;
    await appearance.load();
    await appearance.change(style:GlassStyle.gold,profileStyle:ScholarStyle.midnight,
      display:DisplayPreference.scheduled,startMinute:21*60,endMinute:6*60);
    await appearance.setDeviceEffects(reduced:true,haptics:false);
    await appearance.load();
    expect(appearance.glassStyle,GlassStyle.gold);
    expect(appearance.scholarStyle,ScholarStyle.midnight);
    expect(appearance.effectiveMode(DateTime(2026,12,15,20)),ThemeMode.light);
    expect(appearance.effectiveMode(DateTime(2026,12,15,22)),ThemeMode.dark);
    expect(appearance.reducedMotion,isTrue);
    expect(appearance.hapticFeedback,isFalse);
    await appearance.change(display:DisplayPreference.automatic);
    expect(appearance.effectiveMode(DateTime(2026,12,15,19)),ThemeMode.dark);
    expect(appearance.effectiveMode(DateTime(2026,12,16,7)),ThemeMode.light);
  });

  test('WhatsApp draft contains only approved context and preserves its source', () {
    final draft=SupportDraft(
      context:const SupportContext(category:SupportCategory.papers,course:'CIT301',diagnostic:'READER_TIMEOUT'),
      name:'Ada',programme:'Computer Science',level:'undefined',version:'0.10.26',platform:'Android',
      reference:'NU-APP-AABBCCDDEEFF1234',
    );
    final text = draft.compose('Page 4 failed.\nPassword: test-secret\nOTP: 871233',includeDiagnostics:true);
    expect(text,contains('Course: CIT301'));
    expect(text,contains('Diagnostic Reference: READER_TIMEOUT'));
    expect(text,contains('App Version: 0.10.26'));
    expect(text,isNot(contains('undefined')));
    expect(text,isNot(contains('test-secret')));
    expect(text,isNot(contains('871233')));
    final reviewed=draft.reviewed('Page four is blank & I need help.');
    expect(reviewed,contains('NOUN UPDATE APP SUPPORT'));
    expect(reviewed,contains('Support Reference: NU-APP-AABBCCDDEEFF1234'));
    final link=const SupportConfiguration().urlFor(reviewed);
    expect(link.host,'wa.me');
    expect(link.path,'/2349166272869');
    expect(link.queryParameters['text'],reviewed);
    final wallet=SupportDraft(context:const SupportContext(category:SupportCategory.wallet,transaction:'TX-7262'),
      name:'student@example.com',version:'0.10.26',platform:'Android');
    expect(wallet.compose('Pending'),contains('Transaction Reference: TX-7262'));
    expect(wallet.compose('Pending'),isNot(contains('student@example.com')));
  });

  testWidgets('study paths use the selected course and save a completed activity', (tester) async {
    SharedPreferences.setMockInitialValues({'nu-study-path-v1.41.sounds':false});
    var opened='';
    Widget hub()=>MaterialApp(home:Scaffold(body:ListView(children:[
      StudyPath(scope:'41',courses:const ['CIT301','GST101'],onCourses:(){},
        openCourse:(course) async {opened=course;}),
    ])));
    await tester.pumpWidget(hub());
    await tester.pumpAndSettle();
    expect(find.text('Study sounds off'),findsOneWidget);
    await tester.ensureVisible(find.text('Read one concept'));
    await tester.tap(find.text('Read one concept'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open course materials'));
    expect(opened,'CIT301');
    await tester.tap(find.text('I finished this activity'));
    await tester.pumpAndSettle();
    expect(find.text('1 of 3 activities complete'),findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(hub());
    await tester.pumpAndSettle();
    expect(find.text('1 of 3 activities complete'),findsOneWidget);
  });
}
