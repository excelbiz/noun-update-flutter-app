import 'package:shared_preferences/shared_preferences.dart';

/// Only a recently opened course and the last 30 days of reading activity.
class StudyActivity {
  const StudyActivity({this.course, this.days = const []});

  final String? course;
  final List<String> days;

  static String _courseKey(String scope) => 'nu-study-recent-$scope';
  static String _daysKey(String scope) => 'nu-study-days-$scope';

  static Future<StudyActivity> read(String scope) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return StudyActivity(
        course: prefs.getString(_courseKey(scope)),
        days: prefs.getStringList(_daysKey(scope)) ?? const [],
      );
    } catch (_) {
      return const StudyActivity();
    }
  }

  static DateTime _lagosDay(DateTime now) {
    final lagos = now.toUtc().add(const Duration(hours: 1));
    return DateTime.utc(lagos.year, lagos.month, lagos.day);
  }

  static String _key(DateTime day) => day.toIso8601String().substring(0, 10);

  int streak(DateTime now) {
    final seen = days.toSet();
    var day = _lagosDay(now);
    if (!seen.contains(_key(day))) day = day.subtract(const Duration(days: 1));
    var consecutive = 0;
    while (seen.contains(_key(day))) {
      consecutive++;
      day = day.subtract(const Duration(days: 1));
    }
    return consecutive;
  }

  static Future<void> opened(String scope, String course) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString(_courseKey(scope)) != course) {
        await prefs.setString(_courseKey(scope), course);
      }
    } catch (_) {
      // Local activity is optional for reading course material.
    }
  }

  static Future<void> completed(String scope, DateTime now) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final day = _lagosDay(now);
      final oldest = _key(day.subtract(const Duration(days: 29)));
      final days = (prefs.getStringList(_daysKey(scope)) ?? const [])
          .where((date) => date.compareTo(oldest) >= 0)
          .toSet();
      if (days.add(_key(day))) {
        await prefs.setStringList(_daysKey(scope), days.toList());
      }
    } catch (_) {
      // Completing a study unit does not depend on recording activity.
    }
  }

  static Future<void> clear(String scope) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_courseKey(scope));
      await prefs.remove(_daysKey(scope));
    } catch (_) {
      // Activity remains scoped to the account when storage is unavailable.
    }
  }
}
