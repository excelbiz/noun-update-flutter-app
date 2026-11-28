import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noun_update_student_app/core/api_client.dart';
import 'package:noun_update_student_app/core/archive_catalogue.dart';

class ArchiveSession extends SessionStore {
  @override
  Future<String?> readAccessToken() async => 'this-account-token-must-not-leave-the-central-api';
}

void main() {
  const past = '''
<table><tbody>
<tr><td>1</td><td>GST101</td><td>e-Exam</td><td>2026_2</td><td>PDF</td><td><a data-download-link href="files/GST101%20Exam.pdf">Open</a></td></tr>
<tr><td>2</td><td>GST101</td><td>POP</td><td>2019</td><td>TXT</td><td><a data-download-link href="files/GST101_2019.txt">Open</a></td></tr>
<tr><td>3</td><td>Bad link</td><td>POP</td><td>2019</td><td>PDF</td><td><a data-download-link href="https://other.test/files/private.pdf">Open</a></td></tr>
<tr><td>4</td><td>Private link</td><td>POP</td><td>2019</td><td>PDF</td><td><a data-download-link href="/files/example%2Fsecret.pdf">Open</a></td></tr>
</tbody></table>''';
  const tma = '''
<table><tbody><tr><td>1</td><td>GST101 22_2</td>
<td><a href="#" onclick="downloadFile('GST101 22_2.txt')" class="download-link">Download</a></td></tr></tbody></table>''';

  test('public academic archives still work against the legacy host without account tokens', () async {
    final client = ApiClient(sessionStore: ArchiveSession(), client: MockClient((request) async {
      expect(request.headers['Authorization'], isNull);
      if (request.url.path == '/api/v1/index.php') {
        expect(request.method, 'GET');
        return http.Response('{"error":{"code":"LOGIN_REQUIRED","message":"Legacy route"}}', 401);
      }
      if (request.method == 'POST') {
        expect(request.bodyFields, {'input': 'GST101'});
        final html = request.url.path == '/past_question.php' ? past : tma;
        return http.Response(html, 200);
      }
      expect(request.method, 'GET');
      return http.Response(request.url.path.endsWith('.pdf') ? '%PDF-Archive' : 'Public archive test entry', 200);
    }));
    final pastDocs = await client.archiveSearch(ArchiveKind.past, 'GST101');
    expect(pastDocs.map((d) => d.format), ['pdf', 'txt']);
    expect(await client.getPdf(pastDocs.first.path), utf8.encode('%PDF-Archive'));
    final tmaDocs = await client.archiveSearch(ArchiveKind.tma, 'GST101');
    expect(tmaDocs.single.path, 'https://nounupdate.com/file-tma-archive/GST101%2022_2.txt');
    final text = await client.getArchiveDocument(tmaDocs.single);
    expect(decodeArchiveText(text, 'txt'), 'Public archive test entry');
    await expectLater(() => client.getPdf('https://nounupdate.com/file_storage/private.pdf'),
      throwsA(isA<ApiException>()));
  });

  test('native text previews render real archived formats without executing website content', () {
    Uint8List bytes(String value) => Uint8List.fromList(utf8.encode(value));
    final raw = decodeArchiveText(bytes('<p>What is a set?<script>ignore me</script></p><p>A collection.</p>'), 'htm');
    expect(raw, 'What is a set?\nA collection.');
    final xml = decodeArchiveText(bytes('''
<quiz><question><questiontext>&lt;b&gt;What is 1 + 1?&lt;/b&gt;</questiontext>
<answers><answer><answertext>2</answertext><fraction>1.000</fraction></answer></answers>
</question></quiz>'''), 'xml');
    expect(xml, '1. What is 1 + 1?\n• 2');
    final word = bytes('<w:document xmlns:w="urn:word"><w:body><w:p><w:r><w:t>Written paper</w:t></w:r></w:p></w:body></w:document>');
    final zip = Archive()..addFile(ArchiveFile('word/document.xml', word.length, word));
    expect(decodeArchiveText(Uint8List.fromList(ZipEncoder().encode(zip)), 'docx'), 'Written paper');
  });

  test('a private or unrelated link can never become a public archive document', () {
    const origin = 'https://nounupdate.com';
    for (final path in ['https://nounupdate.com/file_storage/item.pdf',
      'https://nounupdate.com/files/..%2Fitem.pdf',
      'https://nounupdate.com/files/valid.pdf?ticket=secret',
      'https://sample:noun@nounupdate.com/files/valid.pdf',
      'https://othersite.test/files/valid.pdf']) {
      expect(publicArchiveDocument(Uri.parse(path), origin), isNull, reason: path);
    }
  });
}
