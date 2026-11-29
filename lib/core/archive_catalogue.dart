import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:xml/xml.dart';

enum ArchiveKind {
  past('/past-questions', '/past_question.php', '/files/'),
  tma('/tma-archive', '/tma-archives.php', '/file-tma-archive/');

  const ArchiveKind(this.route, this.websiteSearch, this.fileDirectory);
  final String route, websiteSearch, fileDirectory;
}

const archiveFormats = {'pdf', 'txt', 'htm', 'html', 'xml', 'docx'};
final _name = RegExp(
    r"^[A-Za-z0-9][A-Za-z0-9 ._()&,+’'\-]{0,175}\.(pdf|txt|htm|html|xml|docx)$",
    caseSensitive: false);
final _course = RegExp(r'^[A-Z0-9-]{3,20}$');

String normalizeArchiveCode(String text) =>
    text.replaceAll(RegExp(r'\s+'), '').toUpperCase();

bool validArchiveCode(String text) => _course.hasMatch(text);

ArchiveKind? publicArchiveDocument(Uri uri, String origin) {
  if (uri.scheme != 'https' ||
      uri.origin != origin ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.pathSegments.length != 2 ||
      !_name.hasMatch(uri.pathSegments.last)) {
    return null;
  }
  return ArchiveKind.values
      .where((kind) => '/${uri.pathSegments.first}/' == kind.fileDirectory)
      .firstOrNull;
}

class ArchiveDocument {
  const ArchiveDocument(this.title, this.path, this.format,
      {this.details = ''});
  final String title, path, format, details;

  static ArchiveDocument? parse(
      Map<String, dynamic> row, ArchiveKind kind, String origin) {
    final title = row['title'], path = row['document_url'] ?? row['pdf_path'];
    if (title is! String || title.trim().isEmpty || path is! String)
      return null;
    final uri = Uri.tryParse(path);
    if (uri == null) return null;
    final legacyPdf = kind == ArchiveKind.past &&
        !uri.hasScheme &&
        !uri.hasAuthority &&
        uri.path == '/past-questions/pdf';
    if (!legacyPdf && publicArchiveDocument(uri, origin) != kind) return null;
    final format =
        legacyPdf ? 'pdf' : uri.pathSegments.last.split('.').last.toLowerCase();
    return ArchiveDocument(title, path, format,
        details: [row['exam'], row['period']]
            .whereType<String>()
            .where((value) => value.isNotEmpty && value != 'Not specified')
            .join('  ·  '));
  }
}

/// Adapts the two documented public search forms while older installs of
/// the PHP API are being upgraded. It reads titles and first-party document
/// locations only; links, scripts and page UI are never rendered.
List<ArchiveDocument> parseWebsiteArchive(
    String response, ArchiveKind kind, String origin) {
  final document = html.parse(response);
  final rows = document.querySelectorAll('tbody tr');
  if (rows.isEmpty &&
      !RegExp(r'no (results|records|resources|past)|not (available|found)|uploading soon',
              caseSensitive: false)
          .hasMatch(document.body?.text ?? '')) {
    throw const FormatException('Unrecognised archive results.');
  }

  final output = <String, ArchiveDocument>{};
  for (final row in rows.take(100)) {
    final cells = row.querySelectorAll('td');
    final archive = kind == ArchiveKind.tma;
    if (cells.length < (archive ? 3 : 6)) continue;
    final title = cells[1].text.trim();
    if (title.isEmpty) continue;
    final link = row
        .querySelector(archive ? 'a.download-link' : 'a[data-download-link]');
    if (link == null) continue;
    Uri? location = Uri.tryParse(link.attributes['href'] ?? '');
    if (archive && (location == null || location.path.isEmpty)) {
      final filename =
          RegExp(r'''^\s*downloadFile\(\s*(['"])([^'"]+)\1\s*\)\s*;?\s*$''')
              .firstMatch(link.attributes['onclick'] ?? '')
              ?.group(2);
      if (filename != null && _name.hasMatch(filename)) {
        location = Uri.parse(
            '$origin${kind.fileDirectory}${Uri.encodeComponent(filename)}');
      }
    } else if (location != null) {
      location = Uri.parse('$origin/').resolveUri(location);
    }
    if (location == null || publicArchiveDocument(location, origin) != kind)
      continue;
    final format = location.pathSegments.last.split('.').last.toLowerCase();
    final details = archive
        ? ''
        : [cells[2].text.trim(), cells[3].text.trim()]
            .where((v) => v.isNotEmpty && v != 'Not specified')
            .join('  ·  ');
    output[location.toString()] =
        ArchiveDocument(title, location.toString(), format, details: details);
  }
  return output.values.toList(growable: false);
}

String _cleanText(String text) => text
    .replaceAll('\r\n', '\n')
    .replaceAll('\r', '\n')
    .replaceAll(RegExp(r'\n[ \t]*\n(?:[ \t]*\n)+'), '\n\n')
    .trim();

String _plainMarkup(String value) {
  final fragment = html.parseFragment(value);
  for (final node
      in fragment.querySelectorAll('script,style,iframe,object,svg,link')) {
    node.remove();
  }
  for (final image in fragment.querySelectorAll('img')) {
    image.parentNode?.insertBefore(
        dom.Text(image.attributes['alt']?.trim().isNotEmpty == true
            ? ' ${image.attributes['alt']} '
            : ' [Image in original] '),
        image);
    image.remove();
  }
  for (final node in fragment.querySelectorAll('br,p,li,div,h1,h2,h3,tr')) {
    final parent = node.parentNode;
    if (parent != null) {
      final index = parent.nodes.indexOf(node);
      parent.insertBefore(dom.Text('\n'),
          index + 1 < parent.nodes.length ? parent.nodes[index + 1] : null);
    }
  }
  return _cleanText(fragment.text ?? '');
}

String decodeArchiveText(Uint8List bytes, String format) {
  if (format == 'docx') {
    final archive = ZipDecoder().decodeBytes(bytes, throwOnError: true);
    final document = archive.findFile('word/document.xml');
    if (document == null || document.size > 1500000) {
      throw const FormatException('Unsupported Word document.');
    }
    final xml = XmlDocument.parse(utf8.decode(document.content));
    return _cleanText(xml.descendantElements
        .where((node) => node.name.local == 'p')
        .map((node) => node.descendantElements
            .where((element) => element.name.local == 't')
            .map((element) => element.innerText)
            .join())
        .join('\n'));
  }

  // Older archives can contain Windows single-byte or UTF-16 files.
  String source;
  if (bytes.length >= 2 &&
      (bytes[0] == 0xff && bytes[1] == 0xfe ||
          bytes[0] == 0xfe && bytes[1] == 0xff)) {
    final littleEndian = bytes[0] == 0xff;
    source = String.fromCharCodes([
      for (var i = 2; i + 1 < bytes.length; i += 2)
        littleEndian
            ? bytes[i] + (bytes[i + 1] << 8)
            : (bytes[i] << 8) + bytes[i + 1],
    ]);
  } else {
    try {
      source = utf8.decode(bytes);
    } on FormatException {
      source = latin1.decode(bytes);
    }
  }
  if (format == 'htm' || format == 'html') return _plainMarkup(source);
  if (format == 'xml') {
    final xml = XmlDocument.parse(source);
    final questions = xml
        .findAllElements('question')
        .where((q) => q.getElement('questiontext') != null);
    if (questions.isNotEmpty) {
      return _cleanText([
        for (final (index, question) in questions.indexed)
          '${index + 1}. ${_plainMarkup(question.getElement('questiontext')!.innerText)}\n'
              '${question.findAllElements('answer').map((a) => _plainMarkup(a.getElement('answertext')?.innerText ?? a.getElement('text')?.innerText ?? '')).where((a) => a.isNotEmpty).map((a) => '• $a').join('\n')}',
      ].join('\n\n'));
    }
    return _cleanText(xml.rootElement.innerText);
  }
  return _cleanText(source);
}
