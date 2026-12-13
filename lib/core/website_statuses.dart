import 'dart:convert';

import 'content_links.dart';
import 'mobile_content.dart';

enum StatusMedia { text, image, video, audio }

class WebsiteStatus {
  const WebsiteStatus({
    required this.id,
    required this.title,
    required this.caption,
    required this.postedAt,
    required this.kind,
    this.media,
    this.isPoster = false,
    this.link,
    this.expiresAt,
  });

  final String id;
  final String title;
  final String caption;
  final String postedAt;
  final StatusMedia kind;
  final Uri? media;
  final bool isPoster;
  final Uri? link;
  final DateTime? expiresAt;

  String get seenKey => '$id|$postedAt';

  bool activeAt(DateTime now) {
    final posted = _statusDate(postedAt);
    return (expiresAt == null || now.isBefore(expiresAt!)) &&
        (posted == null || now.isBefore(posted.add(const Duration(hours: 24))));
  }

  Duration get readingTime {
    final words = caption.trim().split(RegExp(r'\s+')).length;
    final seconds = switch (kind) {
      StatusMedia.image when isPoster => (20 + words ~/ 3).clamp(20, 30),
      StatusMedia.image => (10 + words ~/ 3).clamp(10, 15),
      _ => (15 + words ~/ 3).clamp(15, 30),
    };
    return Duration(seconds: seconds);
  }
}

DateTime? _statusDate(String text) {
  final value = DateTime.tryParse(text);
  if (value == null || value.isUtc) return value;
  // Website timestamps without an offset use Nigerian local time.
  return DateTime.utc(
    value.year,
    value.month,
    value.day,
    value.hour,
    value.minute,
    value.second,
  ).subtract(const Duration(hours: 1));
}

List<WebsiteStatus> decodeWebsiteStatuses(
  String body,
  Uri source, {
  DateTime? now,
}) {
  final decoded = jsonDecode(body);
  final items = decoded is Map ? decoded['statuses'] : decoded;
  if (items is! List) throw const FormatException('Invalid status feed.');
  final statuses = <String, WebsiteStatus>{};
  for (final row in items.whereType<Map>()) {
    final item = _status(row, source);
    if (item != null && (now == null || item.activeAt(now))) {
      statuses.putIfAbsent(item.seenKey, () => item);
    }
    if (statuses.length >= 60) break;
  }
  return statuses.values.toList(growable: false);
}

WebsiteStatus? _status(Map row, Uri source) {
  final text = _value([
    row['caption'],
    row['description'],
    row['desc'],
    row['text'],
  ]);
  final title = _value([row['title'], row['author']]);
  if (isPasAnnouncement(title) || isPasAnnouncement(text)) return null;
  final postedAt = _value([row['created_at'], row['created'], row['time']]);
  final path = _value([row['file_path'], row['path'], row['src']]);
  final media =
      _media(_value([row['full_path']]), source) ?? _media(path, source);
  final type = _value([row['file_type'], row['type']]).toLowerCase();
  final poster =
      row['is_poster'] == true || type == 'poster' || type == 'flyer';
  final kind = _mediaKind(poster ? 'image' : type, media);
  if (kind == StatusMedia.text && text.isEmpty && title.isEmpty) return null;
  final id = _value([row['id']]);
  final base = source.resolve('/');
  final link =
      contentLink(_value([row['link_url'], row['link']]), relativeTo: base) ??
      articleRuns({
        'text': text,
      }, base).map((run) => run.url).nonNulls.firstOrNull;
  return WebsiteStatus(
    id: id.isNotEmpty ? id : media?.toString() ?? '$title|$text',
    title: title.isNotEmpty ? title : 'NOUN Update',
    caption: text,
    postedAt: postedAt,
    kind: kind,
    media: kind == StatusMedia.text ? null : media,
    isPoster: poster,
    link: link,
    expiresAt: _statusDate(_value([row['expires_at'], row['expires']])),
  );
}

String _value(List<Object?> values) {
  for (final value in values) {
    if (value is! String && value is! num) continue;
    final text = value.toString().trim();
    if (text.isNotEmpty) return text;
  }
  return '';
}

Uri? _media(String path, Uri source) {
  if (path.isEmpty) return null;
  final root = source.resolve('/');
  final relative = Uri.tryParse(path);
  if (relative == null) return null;
  final base =
      relative.hasAuthority ||
          relative.hasScheme ||
          path.startsWith('/') ||
          path.startsWith('status_uploads/')
      ? root
      : root.resolve('status_uploads/');
  final url = contentLink(path, relativeTo: base);
  final host = root.host.replaceFirst(RegExp(r'^www\.'), '');
  if (url == null || (url.host != host && url.host != 'www.$host')) return null;
  if (url.scheme == 'http' && url.port == 80) {
    return url.replace(scheme: 'https', port: 443);
  }
  return url.scheme == 'https' && url.port == 443 ? url : null;
}

StatusMedia _mediaKind(String value, Uri? url) {
  if (value == 'text' || value.startsWith('text/')) return StatusMedia.text;
  if (url == null) return StatusMedia.text;
  if (value == 'img' || value == 'image' || value.startsWith('image/')) {
    return StatusMedia.image;
  }
  if (value == 'video' || value.startsWith('video/')) return StatusMedia.video;
  if (value == 'audio' || value.startsWith('audio/')) return StatusMedia.audio;
  final extension = url.path.toLowerCase().split('.').last;
  return switch (extension) {
    'jpg' || 'jpeg' || 'png' || 'gif' || 'webp' || 'avif' => StatusMedia.image,
    'mp4' || 'webm' || 'ogg' || 'mov' || 'm4v' => StatusMedia.video,
    'mp3' || 'wav' || 'm4a' || 'aac' => StatusMedia.audio,
    _ => StatusMedia.text,
  };
}
