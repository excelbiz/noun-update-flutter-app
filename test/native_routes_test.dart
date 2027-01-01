import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:noun_update_student_app/core/native_routes.dart';
import 'package:noun_update_student_app/core/offline_materials.dart';
import 'package:noun_update_student_app/core/project_contact.dart';

void main() {
  test('unknown, website and remote redirect IDs are not executable routes', () {
    for (final id in ['https://nounupdate.com/mock','/mock','//nounupdate.com',
      'https://example.test','javascript:alert(1)','quizly','pas-status','new-remote-tool']) {
      expect(serviceIdFromInternalAction(id),isNull,reason:id);
    }
    expect(studentRoute('mock'),StudentRoute.mock);
    expect(studentRoute('past-questions'),StudentRoute.pastQuestions);
    expect(studentRoute('tma-archive'),StudentRoute.tmaArchive);
    expect(studentRoute('course-summary'),StudentRoute.courseSummary);
    expect(studentRoute('exam-summary'),StudentRoute.examSummary);
    expect(studentRoute('personalised-timetable'),StudentRoute.timetable);
    expect(studentRoute('exam-practice.html'),StudentRoute.popPractice);
    expect(serviceIdFromInternalAction('pop-practice'),'pop-practice');
  });

  test('production student screens cannot launch fallback web pages', () {
    final files = Directory('lib').listSync(recursive:true).whereType<File>();
    for (final file in files.where((f)=>f.path.endsWith('.dart'))) {
      final source=file.readAsStringSync();
      expect(source, isNot(contains('NativeSiteService')), reason:file.path);
      if(!file.path.endsWith('/core/project_contact.dart') &&
          !file.path.endsWith('/core/content_links.dart')) {
        expect(source, isNot(contains('launchUrl(')), reason:file.path);
      }
      // Provider authorization and the dedicated official YouTube player are
      // the only WebViews. The latter cannot load arbitrary student service URLs.
      if(file.path.endsWith('/free_lecture_centre.dart')) {
        expect(source,contains("Uri.https('www.youtube.com', '/embed/"));
        expect(source,contains('loadRequest(widget.lecture.embed'));
        expect('loadRequest('.allMatches(source).length,1);
        expect(source,isNot(contains('loadHtmlString(')));
        expect(source,isNot(contains('Authorization')));
        expect(source,contains("setMediaPlaybackRequiresUserGesture(true)"));
        expect(source,contains("'autoplay': '0'"));
        expect(source,contains('if (!playerHost)'));
        expect(source,contains('openContentLink(widget.lecture.watch'));
      } else if(!file.path.endsWith('/native_tools.dart')) {
        expect(source, isNot(contains('WebViewWidget(')), reason:file.path);
      }
    }
    final portal=File('lib/screens/live_portal.dart').readAsStringSync();
    expect(portal,isNot(contains("s['url']")));
    expect(portal,isNot(contains("s['path']")));
  });

  test('project briefs can open only the website office WhatsApp contact', () {
    expect(projectContactUri('https://nounupdate.com', 'hello'), isNull);
    expect(projectContactUri('2349166272869?redirect=external', 'hello'), isNull);
    final contact=projectContactUri('2349166272869','Topic & details')!;
    expect(contact.origin,'https://wa.me');
    expect(contact.path,'/2349166272869');
    expect(contact.queryParameters['text'],'Topic & details');
  });

  test('only canonical public course PDFs may be saved offline', () {
    expect(OfflineMaterials.idFor('/materials/38/pdf'),'38');
    for(final path in ['/download?ticket=abc','/materials/../pdf','/materials/12/pdf?token=abc',
      'https://nounupdate.com/api/v1/materials/12/pdf','/materials/0001/pdf']){
      expect(OfflineMaterials.idFor(path),isNull,reason:path);
    }
  });
}
