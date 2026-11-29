final _pasNotice = RegExp(r'\bPAS\b', caseSensitive: false);
final _pasService = RegExp(r'^pas(?:$|[-_])', caseSensitive: false);

bool isPasAnnouncement(Object? value) =>
    value is String && _pasNotice.hasMatch(value);
bool isPasService(Object? value) =>
    value is String && _pasService.hasMatch(value);
