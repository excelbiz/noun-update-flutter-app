import 'mobile_content.dart';

enum NotificationPage {
  inbox,
  article,
  calendar,
  timetable,
  tmaArchive,
  studyHub,
  reminders,
}

class NotificationDestination {
  const NotificationDestination(this.page, {this.source, this.articleId});

  final NotificationPage page;
  final String? source;
  final int? articleId;

  static NotificationDestination? parse(
    Map<String, dynamic>? data, {
    String? title,
    String? body,
  }) {
    final target = data?['target'];
    if (isPasService(target) ||
        isPasService(data?['category']) ||
        isPasAnnouncement(title) ||
        isPasAnnouncement(body))
      return null;
    switch (target) {
      case 'article':
        final source = data?['source'];
        final rawId = data?['article_id'];
        final id = rawId is int
            ? rawId
            : rawId is String && RegExp(r'^[1-9][0-9]{0,9}$').hasMatch(rawId)
            ? int.tryParse(rawId)
            : null;
        if (source is String &&
            const {
              'news',
              'blog',
              'guides',
              'scholarships',
              'career',
              'announcements',
              'exams',
            }.contains(source) &&
            id != null &&
            id > 0 &&
            id <= 4294967295) {
          return NotificationDestination(
            NotificationPage.article,
            source: source,
            articleId: id,
          );
        }
      case 'calendar':
        return const NotificationDestination(NotificationPage.calendar);
      case 'timetable':
        return const NotificationDestination(NotificationPage.timetable);
      case 'tma_archive':
        return const NotificationDestination(NotificationPage.tmaArchive);
      case 'study_hub':
        return const NotificationDestination(NotificationPage.studyHub);
    }
    return const NotificationDestination(NotificationPage.inbox);
  }
}
