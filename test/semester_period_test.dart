import 'package:flutter_test/flutter_test.dart';
import 'package:noun_update_student_app/core/academic_period.dart';
import 'package:noun_update_student_app/core/app_config.dart';

void main() {
  test('server semester keys are validated without using the device date', () {
    expect(AcademicPeriod.fromKey('2027_2')?.sessionKey, '2027_2');
    expect(AcademicPeriod.fromKey('2027_2')?.semesterLabel, 'Second Semester');
    expect(AcademicPeriod.fromKey('2027_3'), isNull);
    expect(AcademicPeriod.fromKey(null), isNull);
  });
  test('Play edition blocks external semester checkout', () {
    expect(AppConfig.blocksExternalCheckout(Uri.parse('/semester-learning/activate')), isTrue);
  });
}
