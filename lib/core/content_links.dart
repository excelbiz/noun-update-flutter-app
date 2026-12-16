import 'package:url_launcher/url_launcher.dart';

import 'app_config.dart';
import 'mobile_content.dart';

/// Article anchors can be relative to their original web page.
Uri? contentLink(Object? value, {Uri? relativeTo}) {
  if (value is! String) return null;
  final text = value.trim();
  if (text.isEmpty ||
      text.length > 4096 ||
      RegExp(r'[\x00-\x1f\x7f\\]').hasMatch(text)) {
    return null;
  }

  final parsed = Uri.tryParse(
    text.toLowerCase().startsWith('www.') ? 'https://$text' : text,
  );
  if (parsed == null) return null;
  final url = relativeTo?.resolveUri(parsed) ?? parsed;
  if ((url.scheme != 'https' && url.scheme != 'http') ||
      !url.hasAuthority ||
      url.host.isEmpty ||
      url.authority.contains('@') ||
      RegExp(r'[\s/%]').hasMatch(url.host)) {
    return null;
  }
  final siteHost = Uri.parse(AppConfig.apiBaseUrl).host.replaceFirst('www.', '');
  if ((url.host == siteHost || url.host == 'www.$siteHost') &&
      url.pathSegments.any((segment) => isPasService(segment.split('.').first))) {
    return null;
  }
  if (AppConfig.playStoreEdition) {
    final canonicalHost = url.host.replaceFirst(RegExp(r'^www\.'), '');
    final path = url.path.toLowerCase();
    final paymentHost = const ['paystack.com','flutterwave.com','monnify.com','squadco.com','checkout.squadco.com']
        .any((host) => canonicalHost == host || canonicalHost.endsWith('.$host'));
    final storePath = RegExp(r'(?:^|/)(?:wallet|cart|checkout|premium-past-question|premium-tma-portal|summary-library|summary-order|payment|paystack)(?:[./_-]|$)')
        .hasMatch(path);
    if (paymentHost || (canonicalHost == siteHost && storePath)) return null;
  }
  return url;
}

Uri articleBase(Object? value) {
  final site = Uri.parse(AppConfig.apiBaseUrl).resolve('/');
  final article = contentLink(value, relativeTo: site);
  if (article == null) return site;
  final host = site.host.replaceFirst(RegExp(r'^www\.'), '');
  return article.host == host || article.host == 'www.$host' ? article : site;
}

Future<bool> openContentLink(Uri url, {bool allowBrowserFallback = false}) async {
  final target = contentLink(url.toString());
  if (target == null) return false;
  try {
    if (await launchUrl(target, mode: LaunchMode.externalApplication)) return true;
  } catch (_) {}
  if (!allowBrowserFallback) return false;
  try {
    return await launchUrl(target, mode: LaunchMode.platformDefault);
  } catch (_) {
    return false;
  }
}

class ArticleRun {
  const ArticleRun(
    this.text, {
    this.url,
    this.bold = false,
    this.italic = false,
  });

  final String text;
  final Uri? url;
  final bool bold;
  final bool italic;
}

final _visibleAddress = RegExp(
  r'''(?:https?://|www\.)[^\s<>"']+''',
  caseSensitive: false,
);

/// Keep editor-supplied destinations even when a label looks like another URL.
List<ArticleRun> articleRuns(Map<String, dynamic> block, Uri base) {
  final runs = block['runs'];
  final rows = runs is List && runs.isNotEmpty
      ? runs.whereType<Map>()
      : <Map>[
          {'text': block['text']},
        ];
  return [
    for (final row in rows)
      if (row['text'] case final String text when text.isNotEmpty)
        ..._linkText(
          text,
          contentLink(row['href'], relativeTo: base),
          row['bold'] == true,
          row['italic'] == true,
        ),
  ];
}

Iterable<ArticleRun> _linkText(
  String text,
  Uri? href,
  bool bold,
  bool italic,
) sync* {
  ArticleRun run(String value, [Uri? url]) =>
      ArticleRun(value, url: url, bold: bold, italic: italic);

  if (href != null) {
    yield run(text, href);
    return;
  }
  var offset = 0;
  for (final match in _visibleAddress.allMatches(text)) {
    final label = match.group(0)!;
    final trimmed = _trimAddress(label);
    final url = contentLink(trimmed);
    if (url == null) continue;
    if (match.start > offset) yield run(text.substring(offset, match.start));
    yield run(trimmed, url);
    offset = match.start + trimmed.length;
  }
  if (offset < text.length) yield run(text.substring(offset));
}

String _trimAddress(String value) {
  var address = value.replaceFirst(RegExp(r'[.,!?:;]+$'), '');
  for (final (opening, closing) in [('(', ')'), ('[', ']')]) {
    final openCount = opening.allMatches(address).length;
    var extra = closing.allMatches(address).length - openCount;
    while (extra > 0 && address.endsWith(closing)) {
      address = address.substring(0, address.length - 1);
      extra--;
    }
  }
  return address;
}
