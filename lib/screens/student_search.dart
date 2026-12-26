import 'dart:async';
import '../core/saved_resource_store.dart';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api_client.dart';
import '../core/feature_help.dart';
import '../core/native_routes.dart';
import '../core/published_updates.dart';
import '../widgets/glass_components.dart';
import '../widgets/native_ui.dart';
import '../widgets/study_ui.dart';

class StudentSearch extends StatefulWidget {
  const StudentSearch({super.key,required this.api,required this.scope,required this.courses,
    required this.services,required this.posts,required this.onOpen,required this.onPost,
    this.onCourse,this.onBookmark,this.onSaved,this.onCourses,this.onStorage,required this.onMaterial,required this.onSummary,required this.onPaper});
  final ApiClient api;
  final ValueChanged<String>? onCourse;
  final ValueChanged<Map<String,dynamic>>? onBookmark;
  final VoidCallback? onSaved,onCourses,onStorage;
  final String scope;
  final List<String> courses;
  final List<Map<String,dynamic>> services;
  final List<PublishedPost> posts;
  final ValueChanged<Map<String,dynamic>> onOpen;
  final ValueChanged<PublishedPost> onPost;
  final void Function(int id,String title) onMaterial;
  final ValueChanged<String> onSummary,onPaper;

  @override
  State<StudentSearch> createState()=>_StudentSearchState();
}

class _StudentSearchState extends State<StudentSearch> {
  final _input=TextEditingController();
  late final _prefs=SharedPreferences.getInstance();
  Timer? _delay;
  Completer<void>? _request;
  int _revision=0;
  String _query='',_group='All';
  List<String> _recent=[];
  List<Map<String,dynamic>> _saved=[];
  List<Map<String,dynamic>> _materials=[],_summaries=[],_papers=[];
  bool _loading=false,_limited=false;
  String get _history=>'nu-global-search-v1.${widget.scope}';
  bool get _account=>widget.scope!='guest';
  static const _groups=['All','Tools','Materials','Summaries','Past questions','Updates'];

  @override
  void initState(){
    super.initState();
    unawaited(_loadHistory());
    if(widget.onBookmark!=null)unawaited(_loadSaved());
  }

  Future<void> _loadSaved()async{
    final generation=widget.api.sessionGeneration;
    final bookmarks=SavedResourceStore(api:widget.api,userId:_account?widget.scope:null);
    await bookmarks.loadDeviceBookmarks();
    if(mounted&&generation==widget.api.sessionGeneration)setState(()=>_saved=bookmarks.items.values.where((row)=>
      const {'course_hub','course_material','course_summary'}.contains(row['resource_type'])&&
      RegExp(r'^[A-Z]{2,5}[0-9]{3}$').hasMatch('${row['course_code']}')).toList());
  }
  Future<void> _loadHistory()async{
    try{final values=(await _prefs).getStringList(_history)??[];
      if(mounted)setState(()=>_recent=values);}
    catch(_){}
  }

  void _cancel(){
    _delay?.cancel();
    final request=_request;
    if(request!=null&&!request.isCompleted)request.complete();
    _request=null;
  }

  void _changed(String raw,{bool immediately=false}){
    _cancel();
    final revision=++_revision;
    final text=raw.trim();
    setState((){
      _query=text;_materials=[];_summaries=[];_papers=[];
      _limited=false;_loading=text.length>=2;
    });
    if(text.length<2)return;
    if(immediately){unawaited(_load(text,revision));}
    else{_delay=Timer(const Duration(milliseconds:320),()=>unawaited(_load(text,revision)));}
  }

  Future<void> _load(String text,int revision)async{
    final request=Completer<void>();
    _request=request;
    final generation=widget.api.sessionGeneration;
    final query=Uri.encodeQueryComponent(text);
    Future<List<Map<String,dynamic>>?> catalogue(String path)async{
      try{return records(unpack(await widget.api.getSearchJson('$path?q=$query',request.future))['items']).take(8).toList();}
      catch(_){return null;}
    }
    final results=await Future.wait([
      catalogue('/materials'),catalogue('/course-summaries/catalogue'),
      if(_account)catalogue('/premium-papers/catalog') else Future.value(<Map<String,dynamic>>[]),
    ]);
    if(!mounted||_revision!=revision||generation!=widget.api.sessionGeneration)return;
    setState((){
      _materials=results[0]??[];_summaries=results[1]??[];_papers=results[2]??[];
      _limited=results.any((result)=>result==null);_loading=false;
    });
  }

  Future<void> _remember(String text)async{
    if(text.trim().length<2)return;
    final values=[text,..._recent.where((row)=>row.toLowerCase()!=text.toLowerCase())].take(8).toList();
    if(mounted)setState(()=>_recent=values);
    try{await (await _prefs).setStringList(_history,values);}catch(_){}
  }

  void _use(String value){
    _input.text=value;
    _changed(value,immediately:true);
    unawaited(_remember(value));
  }

  @override
  void dispose(){
    _cancel();
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context){
    final lower=_query.toLowerCase();
    bool match(String text)=>text.toLowerCase().contains(lower);
    bool show(String group)=>_group=='All'||group==_group;
    final tools=show('Tools')?widget.services.where((row){
      final id='${row['id']}';
      return studentRoute(id)!=null&&match('${serviceLabel(id,'${row['label']}')} ${guideForService(id)?.purpose??''}');
    }).take(10).toList():<Map<String,dynamic>>[];
    final posts=show('Updates')?widget.posts.where((post)=>match('${post.title} ${post.excerpt}')).take(10).toList():<PublishedPost>[];
    final compact=lower.replaceAll(RegExp(r'[^a-z0-9]'),'');
    final rows=<Widget>[
      if(show('Tools')&&compact.isNotEmpty&&widget.onCourse!=null)
        for(final code in widget.courses.where((c)=>c.toLowerCase().replaceAll(' ','').contains(compact)).take(6))
          GlassRow(icon:Icons.school_outlined,title:'$code · Course hub',subtitle:'Read, revise and practise',
            onTap:(){unawaited(_remember(_query));widget.onCourse!(code);}),
      if(show('Tools')&&widget.onSaved!=null&&match('saved resources bookmarks downloads'))
        GlassRow(icon:Icons.bookmark_outline,title:'Saved resources',onTap:widget.onSaved),
      if(show('Tools')&&widget.onStorage!=null&&match('storage & data offline downloads cache'))
        GlassRow(icon:Icons.storage_rounded,title:'Storage & Data',onTap:widget.onStorage),
      if(show('Tools')&&widget.onBookmark!=null)
        for(final row in _saved.where((r)=>match("${r['course_code']} ${r['title']}")).take(6))
          GlassRow(icon:Icons.bookmark_rounded,title:"${row['title']??row['course_code']}",subtitle:'Saved on this device',
            onTap:(){unawaited(_remember(_query));widget.onBookmark!(row);}),
      if(tools.isNotEmpty)const NuTitle('Tools and help'),
      for(final tool in tools)GlassRow(icon:serviceIcon('${tool['id']}'),title:serviceLabel('${tool['id']}','${tool['label']}'),
        onTap:(){unawaited(_remember(_query));widget.onOpen(tool);}),
      if(show('Materials')&&_materials.isNotEmpty)const NuTitle('Course materials'),
      if(show('Materials'))
        for(final row in _materials)
          if(row['id'] is int)GlassRow(icon:Icons.menu_book_outlined,title:'${row['title']??row['course_title']??row['course_code']??'Course material'}',
            subtitle:row['course_code']?.toString(),onTap:(){
              unawaited(_remember(_query));
              widget.onMaterial(row['id'] as int,'${row['course_code']??row['title']??'Course material'}');
            }),
      if(show('Summaries')&&_summaries.isNotEmpty)const NuTitle('Smart Course Summaries'),
      if(show('Summaries'))
        for(final row in _summaries)
          if(RegExp(r'^[A-Z]{2,5}[0-9]{3}$').hasMatch('${row['course_code']??''}'))
            GlassRow(icon:Icons.description_outlined,title:'${row['course_code']} · ${row['title']??'Smart Course Summary'}',
              onTap:(){unawaited(_remember(_query));widget.onSummary('${row['course_code']}');}),
      if(show('Past questions')&&_papers.isNotEmpty)const NuTitle('Premium Past Questions'),
      if(show('Past questions'))
        for(final row in _papers)
          if(RegExp(r'^[A-Z]{2,5}[0-9]{3}$').hasMatch('${row['course_code']??''}'))
            GlassRow(icon:Icons.library_books_outlined,title:'${row['course_code']} · ${row['course_title']??'Premium Past Question'}',
              subtitle:row['semester']?.toString(),onTap:(){unawaited(_remember(_query));widget.onPaper('${row['course_code']}');}),
      if(posts.isNotEmpty)const NuTitle('Recent news, announcements and scholarships'),
      for(final post in posts)GlassRow(icon:Icons.newspaper_outlined,title:post.title,subtitle:post.source.storyLabel,
        onTap:(){unawaited(_remember(_query));widget.onPost(post);}),
    ];
    return NuPage(title:'Search NOUN Update',child:ListView(
      padding:const EdgeInsets.fromLTRB(15,12,15,26),children:[
        StudySearch(hint:'Search for a course, resource or update',controller:_input,onChanged:_changed,onSubmit:_use),
        const SizedBox(height:8),
        if(_query.length<2)...[
          Wrap(spacing:8,children:[
            if(widget.onSaved!=null)ActionChip(label:const Text('Saved resources'),onPressed:widget.onSaved),
            if(widget.onStorage!=null)ActionChip(label:const Text('Storage & Data'),onPressed:widget.onStorage),
          ]),
          if(widget.courses.isNotEmpty)...[
            const NuTitle('Your courses'),
            Wrap(spacing:7,children:[for(final code in widget.courses.take(12))ActionChip(label:Text(code),onPressed:()=>_use(code))]),
          ],
          if(_recent.isNotEmpty)...[
            const NuTitle('Recent searches'),
            Wrap(spacing:7,children:[for(final text in _recent)ActionChip(label:Text(text),onPressed:()=>_use(text))]),
            TextButton(onPressed:()async{
              try{await (await _prefs).remove(_history);if(mounted)setState(()=>_recent=[]);}catch(_){}
            },child:const Text('Clear search history')),
          ],
        ] else ...[
          Wrap(spacing:7,children:[for(final group in _groups)ChoiceChip(label:Text(group),
            selected:_group==group,onSelected:(_)=>setState(()=>_group=group))]),
          const SizedBox(height:8),
          if(_loading)const LinearProgressIndicator(minHeight:2),
          if(_limited)TextButton.icon(onPressed:()=>_changed(_query,immediately:true),icon:const Icon(Icons.refresh),
            label:const Text('Retry unavailable catalogues')),
          if(!_loading&&rows.isEmpty&&widget.onCourses!=null)
            OutlinedButton(onPressed:widget.onCourses,child:const Text('Browse My Courses')),
          if(!_loading&&rows.isEmpty)const StudyNotice(title:'No matches here',message:'Try a course code, a shorter title, or another filter.'),
          for(final row in rows)Padding(padding:const EdgeInsets.only(bottom:5),child:row),
        ],
      ],
    ));
  }
}
