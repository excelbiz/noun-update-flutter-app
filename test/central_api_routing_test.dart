import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noun_update_student_app/core/api_client.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Central identity routes cannot use legacy wallet or leak its token', () async {
    FlutterSecureStorage.setMockInitialValues({'noun_central_access_token':'central-token','noun_access_token':'legacy-token'});
    final requests=<http.Request>[];
    final api=ApiClient(client:MockClient((r) async {
      requests.add(r);
      return http.Response(jsonEncode({'data':{}}),200);
    }));
    await api.getJson('/app/bootstrap');
    await api.getJson('/workspace');
    await api.getJson('/saved-resources');
    await api.postJson('/wallet/fund',{'amount_kobo':10000},idempotencyKey:'example');
    await api.getJson('/study/CIT411/state');
    await api.getJson('/posts/news');
    expect(requests[0].url.path,'/api/central/index.php');
    expect(requests[0].url.queryParameters['route'],'/app/bootstrap');
    expect(requests[0].headers['Authorization'],'Bearer central-token');
    expect(requests[1].url.path,'/api/central/index.php');
    expect(requests[1].url.queryParameters['route'],'/workspace');
    expect(requests[1].headers['Authorization'],'Bearer central-token');
    expect(requests[2].url.path,'/api/central/index.php');
    expect(requests[2].url.queryParameters['route'],'/saved-resources');
    expect(requests[2].headers['Authorization'],'Bearer central-token');
    expect(requests[3].url.queryParameters['route'],'/wallet/fund');
    expect(requests[3].headers['Idempotency-Key'],'example');
    expect(requests[4].url.path,'/api/central/index.php');
    expect(requests[4].url.queryParameters['route'],'/study/CIT411/state');
    expect(requests[4].headers['Authorization'],'Bearer central-token');
    expect(requests[5].url.path,'/api/v1/posts/news');
    expect(requests[5].headers.containsKey('Authorization'),isFalse);
  });
  test('open catalogues do not get the bearer; paid summaries and PDFs use the central API', () async {
    FlutterSecureStorage.setMockInitialValues({'noun_central_access_token':'central-token'});
    final requests=<http.Request>[];
    final api=ApiClient(client:MockClient((r) async {
      requests.add(r);
      if(r.url.queryParameters['route']=='/downloads/4/pdf'){
        return http.Response('%PDF-1.4',200,headers:{'Content-Type':'application/pdf'});
      }
      return http.Response(jsonEncode({'data':{}}),200);
    }));
    await api.getJson('/exam-summaries?q=GST101&page=2');
    await api.getJson('/course-summaries/catalogue?q=GST101');
    await api.getJson('/past-questions?q=GST101');
    await api.getJson('/course-summary?action=check_access&course=GST101');
    await api.postJson('/exam-summaries/quote',{'file_ids':[10]});
    expect(await api.getPdf('/downloads/4/pdf'),utf8.encode('%PDF-1.4'));
    for(final r in requests.take(3)){
      expect(r.url.path,'/api/v1/index.php');
      expect(r.headers.containsKey('Authorization'),isFalse);
      expect(r.url.queryParameters['q'],'GST101');
    }
    for(final r in requests.skip(3)){
      expect(r.url.path,'/api/central/index.php');
      expect(r.headers['Authorization'],'Bearer central-token');
    }
    expect(requests[0].url.queryParameters['page'],'2');
    expect(requests[3].url.queryParameters['action'],'check_access');
  });
  test('paper search and protected pages stay on the authenticated router', () async {
    FlutterSecureStorage.setMockInitialValues({'noun_central_access_token':'central-token'});
    final requests=<http.Request>[];
    const page=[255,216,255,0,255,217];
    final api=ApiClient(client:MockClient((request) async {
      requests.add(request);
      if(request.url.queryParameters['route']?.endsWith('/page/1')==true){
        if(request.url.queryParameters['route']!.startsWith('/premium-papers/')){
          return http.Response.bytes(page,200,headers:{'Content-Type':'image/jpeg'});
        }
        return http.Response(jsonEncode({'data':{'jpeg':base64Encode(page)}}),200,
            headers:{'Content-Type':'application/json; charset=utf-8'});
      }
      return http.Response(jsonEncode({'data':{'enabled':true,'items':[]}}),200);
    }));
    final abort = Completer<void>();
    final response = await api.getSearchJson('/premium-papers/catalog?q=ACC311',abort.future);
    expect(response['data']['enabled'],isTrue);
    expect(requests.single.url.queryParameters['q'],'ACC311');
    await expectLater(api.getPdf('/premium-papers/11/pdf'),throwsA(isA<ApiException>()
        .having((error)=>error.code,'code','PAPER_READER_ONLY')));
    expect(requests,hasLength(1));
    const revision='0123456789abcdef';
    expect(await api.getProtectedPage('/premium-papers/11',1,revision),page);
    expect(await api.getProtectedPage('/downloads/4',1,revision),page);
    expect(await api.getProtectedPage('/exam-summaries/website/5/1',1,revision),page);
    for (final request in requests.skip(1)) {
      expect(request.url.queryParameters['revision'],revision);
      expect(request.url.queryParameters['format'],'json');
      expect(request.headers.entries.any((header) =>
          header.key.toLowerCase() == 'accept' && header.value == 'application/json, image/jpeg'), isTrue);
    }
    for (final request in requests) {
      expect(request.url.path,'/api/central/index.php');
      expect(request.method,'GET');
      expect(request.followRedirects,isFalse);
      expect(request.headers['Authorization'],'Bearer central-token');
    }
  });
  test('protected downloads accept the decoded PDF from a compressing proxy and reject incomplete files', () async {
    FlutterSecureStorage.setMockInitialValues({'noun_central_access_token':'central-token'});
    final folder = await Directory.systemTemp.createTemp('nu-protected-download-test-');
    addTearDown(() => folder.delete(recursive:true));
    final file = File('${folder.path}/protected.pdf');
    const complete = '%PDF-1.7\nProtected test PDF\n%%EOF\n';
    var truncate = false;
    final api = ApiClient(client: MockClient((request) async {
      expect(request.url.queryParameters['route'], '/premium-papers/11/export');
      expect(request.headers['Authorization'], 'Bearer central-token');
      expect(request.headers['Accept-Encoding'], 'identity');
      return http.Response(truncate ? '%PDF-1.7\n' : complete, 200, headers: {
        'content-type': 'application/pdf', 'content-encoding': 'gzip', 'content-length': '82',
      });
    }));
    await api.exportProtectedPdf('/premium-papers/11','NOU233316694',file);
    expect(await file.readAsString(), complete);
    truncate = true;
    await expectLater(api.exportProtectedPdf('/premium-papers/11','NOU233316694',file), throwsA(isA<ApiException>()));
  });

  test('the PDF checksum verifies protected summaries and past questions through a proxy', () async {
    FlutterSecureStorage.setMockInitialValues({'noun_central_access_token':'central-token'});
    final folder = await Directory.systemTemp.createTemp('nu-verified-pdf-test-');
    addTearDown(() => folder.delete(recursive: true));
    final file = File('${folder.path}/protected.pdf');
    const complete = '%PDF-1.7\nProtected test PDF\n%%EOF\n\x00';
    final digest = sha256.convert(utf8.encode(complete)).toString();
    var corrupt = false;
    final api = ApiClient(client: MockClient((request) async {
      expect(request.headers['Authorization'], 'Bearer central-token');
      return http.Response.bytes(utf8.encode(corrupt ? complete.replaceFirst('test', 'lost') : complete), 200, headers: {
        'content-type': 'application/pdf', 'content-length': '82', 'x-noun-pdf-sha256': digest,
      });
    }));
    for (final reader in ['/downloads/4', '/premium-papers/11']) {
      await api.exportProtectedPdf(reader, 'NOU233316694', file);
      expect(await file.readAsString(), complete);
    }
    corrupt = true;
    await expectLater(api.exportProtectedPdf('/downloads/4', 'NOU233316694', file),
      throwsA(isA<ApiException>().having((error) => error.code, 'code', 'READER_DOWNLOAD_INCOMPLETE')));
  });
}
