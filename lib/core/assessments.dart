import 'api_client.dart';

final _exactCoursePattern = RegExp(
  r'^(?:[A-Z0-9]{1,10}-)*[A-Z]{2,8}[0-9]{3}[A-Z0-9]{0,5}(?:[-_][A-Z0-9]{1,10})*$',
);

String? exactCourseCode(Object? value) {
  if (value is! String || value.length > 80) return null;
  final code = value.trim().replaceAll(' ', '').toUpperCase();
  return code.length <= 32 && _exactCoursePattern.hasMatch(code) ? code : null;
}

String assessmentLabel(String format) => switch (format) {
  'e_exam' => 'E-Examination',
  'pop' => 'POP examination',
  'laboratory_practical' => 'Laboratory practical',
  'computer_practical' => 'Computer-based practical',
  'field_practical' => 'Field practical',
  'clinical_practical' => 'Clinical or professional practical',
  'teaching_practice' => 'Teaching practice',
  'siwes' => 'SIWES or industrial training',
  'project' => 'Research project',
  'presentation' => 'Seminar or presentation',
  'defence' => 'Oral examination or defence',
  'coursework' => 'Portfolio or coursework',
  'combined' => 'Combined assessment',
  'other' => 'Other assessment',
  _ => 'Format pending verification',
};

class AssessmentComponent {
  const AssessmentComponent({required this.format, required this.status});
  final String format, status;

  bool get offersPractice =>
      const {'verified', 'configured', 'fallback'}.contains(status) &&
      const {'e_exam', 'pop'}.contains(format);

  String get label =>
      status == 'conflict' ? 'Format under review' : assessmentLabel(format);

  String get statusLabel => switch (status) {
    'verified' => 'Verified',
    'configured' => 'Semester verification pending',
    'fallback' => 'Course-level default',
    'conflict' => 'Conflicting source rules',
    _ => 'Verification pending',
  };
}

class AssessmentSnapshot {
  const AssessmentSnapshot(this.courses);
  final Map<String, List<AssessmentComponent>> courses;

  List<AssessmentComponent> forCourse(String code) => courses[code] ?? const [];

  static Future<AssessmentSnapshot> fetch(
    ApiClient api,
    List<String> codes, {
    String? faculty,
    String? programme,
  }) async {
    if (codes.isEmpty) return const AssessmentSnapshot({});
    final query = Uri(
      queryParameters: {
        'courses': codes.join(','),
        if (faculty?.isNotEmpty == true) 'faculty': faculty,
        if (programme?.isNotEmpty == true) 'programme': programme,
      },
    ).query;
    final raw = (await api.getJson('/academic/assessments?$query'))['data'];
    if (raw is! Map || raw['revision'] is! int || raw['items'] is! List) {
      throw const ApiException('Assessment classifications could not load.');
    }
    final requested = codes.toSet();
    final results = <String, List<AssessmentComponent>>{};
    for (final item in (raw['items'] as List).whereType<Map>()) {
      final code = item['course_code'];
      if (code is! String || !requested.contains(code)) continue;
      final components = item['components'];
      if (components is! List) continue;
      results[code] = [
        for (final component in components.whereType<Map>())
          if (component['format'] is String && component['status'] is String)
            AssessmentComponent(
              format: component['format'] as String,
              status: component['status'] as String,
            ),
      ];
    }
    return AssessmentSnapshot(results);
  }
}
