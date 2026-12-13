import 'package:flutter_test/flutter_test.dart';
import 'package:noun_update_student_app/core/study_activity.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'reading activity uses Nigerian dates and stays within the account',
    () async {
      SharedPreferences.setMockInitialValues({});
      final beforeMidnight = DateTime.utc(2026, 12, 12, 22, 59);
      final afterMidnight = DateTime.utc(2026, 12, 12, 23, 1);
      await StudyActivity.opened('1', 'CHM301');
      await StudyActivity.completed('1', beforeMidnight);
      await StudyActivity.completed('1', afterMidnight);
      await StudyActivity.completed('1', afterMidnight);
      final activity = await StudyActivity.read('1');
      expect(activity.course, 'CHM301');
      expect(activity.streak(afterMidnight), 2);
      expect(activity.days, ['2026-12-12', '2026-12-13']);
      expect((await StudyActivity.read('2')).course, isNull);
      expect(activity.streak(DateTime.utc(2026, 12, 15, 8)), 0);
      await StudyActivity.clear('1');
      expect((await StudyActivity.read('1')).streak(afterMidnight), 0);
    },
  );
}
