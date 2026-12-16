import 'dart:typed_data';
import 'dart:ui';

typedef DocumentLink = ({int page, Rect rect});
typedef DocumentSection = ({String title, int page, int level});
typedef DocumentMatch = ({int page, List<Rect> rects});

Rect? documentRect(Object? value) {
  if (value is! List || value.length != 4 || value.any((v) =>
      v is! num || !v.isFinite || v < 0 || v > 1)) return null;
  final coords = value.cast<num>().map((v) => v.toDouble()).toList();
  final rect = Rect.fromLTRB(coords[0], coords[1], coords[2], coords[3]);
  return rect.isEmpty ? null : rect;
}

class ProtectedDocumentPage {
  const ProtectedDocumentPage(this.image, this.links, {this.aspectRatio});
  final Uint8List image;
  final List<DocumentLink> links;
  final double? aspectRatio;

  static List<DocumentLink> parseLinks(Object? data, int pageLimit) {
    if (data is! List) return const [];
    return [
      for (final link in data.take(180).whereType<Map>())
        if (link['page'] case final int page when page >= 1 && page <= pageLimit)
          if (documentRect(link['rect']) case final Rect rect) (page: page, rect: rect),
    ];
  }
}

List<DocumentSection> documentSections(Object? data, int maxPages) {
  if (data is! List) return const [];
  return [
    for (final row in data.take(240).whereType<Map>())
      if (row['page'] case final int page when page >= 1 && page <= maxPages)
        if (row['title'] case final String title when title.trim().isNotEmpty)
          (title: title, page: page, level: row['level'] is int ? (row['level'] as int).clamp(1, 4).toInt() : 1),
  ];
}

class ProtectedSearchResults {
  ProtectedSearchResults(Map<String, dynamic> data, int maxPages)
    : matches = [
        if (data['matches'] case final List rows)
          for (final row in rows.take(30).whereType<Map>())
            if (row['page'] case final int page when page >= 1 && page <= maxPages)
              if (row['rects'] case final List positions)
                (page: page, rects: positions.take(32).map(documentRect).nonNulls.toList()),
      ],
      nextPage = switch (data['next_page']) {
        final int next when next >= 2 && next <= maxPages => next,
        _ => null,
      };

  final List<DocumentMatch> matches;
  final int? nextPage;
}
