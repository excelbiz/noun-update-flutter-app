import 'dart:io';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:noun_update_student_app/core/native_routes.dart';
import 'package:noun_update_student_app/screens/study_sprint.dart';
import 'package:noun_update_student_app/screens/storage_data.dart';

void main(){
  test('bundled and remote catalogues expose only unique native destinations',(){
    final raw=(jsonDecode(File('assets/data/services.json').readAsStringSync()) as List).cast<Map<String,dynamic>>();
    for(final play in [true,false]){
      final rows=studentDirectory([...raw,...raw,{'id':'fees','enabled':false},{'id':'unknown','label':'x'}],play:play);
      final ids=rows.map((e)=>e['id'] as String).toList();
      expect(ids.toSet().length,ids.length);
      expect(ids,containsAll(['mock','study-hub','pop-practice','community']));
      expect(ids, isNot(contains('fees')));
      for(final key in ids){expect(studentRoute(key),isNotNull);}
      if(play){expect(ids,isNot(contains('wallet')));expect(ids,isNot(contains('project-seminar')));}
    }
  });
  test('coach returns only matching lesson passages',(){
    expect(lessonMatches('One idea. Two key terms.','Explain key terms'),['Two key terms.']);
    expect(lessonMatches('One idea.','Unknown'),isEmpty);
  });
  test('folder sizes exclude links and include nested files',()async{
    final root=await Directory.systemTemp.createTemp('nu-size-');
    addTearDown(()=>root.delete(recursive:true));
    final nested=await Directory('${root.path}/nested').create();
    await File('${nested.path}/a').writeAsBytes([1,2,3]);
    await Link('${root.path}/loop').create(root.path);
    expect(await folderBytes(root),3);
  });
}
