class AcademicPeriod {
  const AcademicPeriod({required this.year, required this.part});

  final int year;
  final int part;

  static AcademicPeriod? fromKey(Object? value) {
    if (value is! String || !RegExp(r'^20[0-9]{2}_[12]$').hasMatch(value)) return null;
    final parts = value.split('_');
    return AcademicPeriod(year: int.parse(parts[0]), part: int.parse(parts[1]));
  }

  factory AcademicPeriod.forDate(DateTime localDate) => AcademicPeriod(
        year: localDate.year,
        part: localDate.month <= 6 ? 1 : 2,
      );

  String get sessionKey => '${year}_$part';
  String get semesterLabel => part == 1 ? 'First Semester' : 'Second Semester';
  String get displayLabel => '$sessionKey · $semesterLabel';
}
