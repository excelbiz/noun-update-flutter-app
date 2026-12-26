import 'dart:async';
import 'dart:typed_data';
import 'package:printing/printing.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pdfrx/pdfrx.dart';
import '../core/api_client.dart';
import '../core/app_config.dart';
import '../core/app_support.dart';
import '../widgets/whatsapp_support.dart';
import '../core/content_links.dart';
import '../core/offline_materials.dart';
import '../core/pdf_download.dart';
import '../core/study_state_store.dart';
import '../core/study_activity.dart';
import '../widgets/resource_bookmark.dart';
import '../widgets/native_ui.dart';
import '../widgets/glass_components.dart';
import '../widgets/study_ui.dart';
import '../core/green_glass.dart';

class NativePdf extends StatefulWidget {
 const NativePdf({super.key,required this.api,required this.path,required this.title});
 final ApiClient api;
 final String path,title;
 @override State<NativePdf> createState()=>_NativePdfState();
}
class _NativePdfState extends State<NativePdf>{
 final controller=PdfViewerController();
 Uint8List? _documentBytes;
 String? _documentPath;
 int _documentLoad=0;
 int _initialPage=1;
 bool get _loaded=>_documentPath!=null||_documentBytes!=null;
 Uint8List? purchasedBytes;
 int? pdfSession;
 bool exporting=false;
 bool get purchased=>ApiClient.isPrivatePdfPath(widget.path);
 Object? error;
 bool saved=false,saving=false,fullScreen=false;
 int? bookmark;
 Timer? _positionTimer;
 SharedPreferences? _preferences;
 String get _readerKey=>'nu-pdf-v1-${OfflineMaterials.idFor(widget.path)}';
 double? scrubPage;
 int page=0,count=0;
 bool get canDownload=>OfflineMaterials.idFor(widget.path)!=null;
 @override void initState(){super.initState();load();}
 Future<void> load()async{
  try{
   final cached=canDownload?await OfflineMaterials.find(widget.path).catchError((Object _)=>null):null;
   if(canDownload){
    try{_preferences=await SharedPreferences.getInstance();}catch(_){/* Online reading still works. */}
   }
   final session=widget.api.sessionGeneration;
   final bytes=cached==null?await widget.api.getPdf(widget.path):null;
   if(!mounted)return;
   if(purchased&&session!=widget.api.sessionGeneration){
    throw const ApiException('Your session changed. Reopen this document.');
   }
   setState((){
    saved=cached!=null;
    _documentPath=cached?.path;
    _documentBytes=bytes;
    _initialPage=_preferences?.getInt('$_readerKey-position')??1;
    if(purchased){purchasedBytes=bytes;pdfSession=session;}
   });
  }catch(e){if(mounted)setState(()=>error=e);}
 }
 void _retry(){
  setState((){
   error=null;
   _documentBytes=null;
   _documentPath=null;
   purchasedBytes=null;
   count=0;
   page=0;
   _documentLoad++;
  });
  unawaited(load());
 }
 void _viewerReady(PdfDocument document,PdfViewerController viewer){
  if(!mounted)return;
  final total=document.pages.length;
  final storedMark=_preferences?.getInt('$_readerKey-bookmark');
  setState((){
   count=total;
   page=viewer.pageNumber??_initialPage.clamp(1,total);
   bookmark=storedMark!=null&&storedMark>0&&storedMark<=total?storedMark:null;
  });
 }
 Future<void> _openPdfLink(PdfLink link)async{
  final destination=link.dest;
  if(destination!=null&&controller.isReady){
   await controller.goToDest(destination);
   return;
  }
  final url=contentLink(link.url?.toString());
  if(url!=null&&!await openContentLink(url)&&mounted){
   nuMessage(context,'This PDF link could not be opened.');
  }
 }
 Future<String?> _summaryPassword() async {
  if(!mounted||pdfSession!=widget.api.sessionGeneration)return null;
  var matric='';
  return showDialog<String>(context:context,builder:(dialog)=>AlertDialog(
    title:const Text('Open protected Exam Summary'),
    content:TextField(autofocus:true,obscureText:true,autocorrect:false,enableSuggestions:false,
      decoration:const InputDecoration(labelText:'Matriculation number used at checkout'),
      onChanged:(value)=>matric=value.trim().toLowerCase(),
      onSubmitted:(_){if(matric.isNotEmpty)Navigator.pop(dialog,matric);}),
    actions:[TextButton(onPressed:()=>Navigator.pop(dialog),child:const Text('Cancel')),
      FilledButton(onPressed:(){if(matric.isNotEmpty)Navigator.pop(dialog,matric);},child:const Text('Open PDF'))],
  ));
 }
 Widget _pdfViewer(BuildContext context){
  final scheme=Theme.of(context).colorScheme;
  final params=PdfViewerParams(
   backgroundColor:scheme.surfaceContainer,
   onViewerReady:_viewerReady,
   onPageChanged:_pageChanged,
   errorBannerBuilder:(_,_,_,_)=>Center(child:AsyncError('This PDF could not be read.',_retry)),
   linkHandlerParams:PdfLinkHandlerParams(
    onLinkTap:(link)=>unawaited(_openPdfLink(link)),
    linkColor:scheme.primary.withValues(alpha:.19),
   ),
  );
  final path=_documentPath;
  final examSummary=widget.path.startsWith('/downloads/')||widget.path.startsWith('/exam-summaries/website/');
  return path!=null
   ?PdfViewer.file(path,key:ValueKey(_documentLoad),controller:controller,params:params,initialPageNumber:_initialPage)
   :PdfViewer.data(_documentBytes!,sourceName:widget.path,key:ValueKey(_documentLoad),controller:controller,params:params,
      passwordProvider:examSummary?_summaryPassword:null,initialPageNumber:_initialPage);
 }
 Future<void> save()async{
  if(saving||saved||!canDownload)return;
  setState(()=>saving=true);
  try{
   await OfflineMaterials.save(widget.path,widget.title,await widget.api.getPdf(widget.path));
   if(mounted){setState(()=>saved=true);nuMessage(context,'Saved to Downloads on this device.');}
  }catch(e){if(mounted)nuMessage(context,e is ApiException?e.message:'Could not save this PDF. Check your connection and available storage.');}
  finally{if(mounted)setState(()=>saving=false);}
 }
 Future<void> exportPdf({required bool print})async{
  final bytes=purchasedBytes;
  if(exporting||bytes==null||pdfSession!=widget.api.sessionGeneration)return;
  setState(()=>exporting=true);
  final cleaned=widget.title.replaceAll(RegExp(r'[^A-Za-z0-9 _.-]'),'').trim();
  final name=cleaned.isEmpty?'Exam Summary':cleaned;
  try{
   if(print){
    await Printing.layoutPdf(name:'$name.pdf',onLayout:(_)async=>bytes);
   }else{
    final destination=await saveStudentPdf(name,bytes:bytes);
    if(mounted&&destination!=null)nuMessage(context,'PDF saved to $destination.');
   }
  }catch(_){if(mounted)nuMessage(context,print?'Printing could not start.':'The PDF could not be saved.');}
  finally{if(mounted)setState(()=>exporting=false);}
 }
 void _persistPosition(){
  final prefs=_preferences;
  if(prefs!=null&&page>0)unawaited(prefs.setInt('$_readerKey-position',page).then<void>((_){}).catchError((Object _){}));
 }
 void _pageChanged(int? value){
  if(!mounted||value==null||value<1||value==page)return;
  setState(()=>page=value);
  _positionTimer?.cancel();
  _positionTimer=Timer(const Duration(milliseconds:450),_persistPosition);
 }
 Future<void> _setBookmark()async{
  final same=bookmark==page;
  try{
   final prefs=_preferences;
   if(prefs!=null){
    final ok=same?await prefs.remove('$_readerKey-bookmark'):await prefs.setInt('$_readerKey-bookmark',page);
    if(!ok)throw StateError('Unable to save bookmark');
   }
   if(mounted){
    setState(()=>bookmark=same?null:page);
    nuMessage(context,same?'Page bookmark removed.':prefs==null?'Page marked for this reading session.':'Bookmarked page $page.');
   }
  }catch(_){if(mounted)nuMessage(context,'Could not save this page bookmark.');}
 }
 Future<void> _jump()async{
  String input='';
  final chosen=await showDialog<int>(context:context,builder:(context)=>AlertDialog(
   title:const Text('Find a page'),content:TextField(autofocus:true,keyboardType:TextInputType.number,
     decoration:InputDecoration(labelText:'Page number (1–$count)'),onChanged:(value)=>input=value,
     onSubmitted:(value)=>Navigator.pop(context,int.tryParse(value))),
   actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),
     FilledButton(onPressed:()=>Navigator.pop(context,int.tryParse(input)),child:const Text('Go to page'))]));
  if(chosen!=null&&mounted){
   if(chosen<1||chosen>count){nuMessage(context,'Choose a page from 1 to $count.');return;}
   turn(chosen);
  }
 }
 @override void dispose(){_positionTimer?.cancel();_persistPosition();super.dispose();}
 @override Widget build(BuildContext context){
  final body=_loaded?Column(children:[
  if(saving)const LinearProgressIndicator(),
  Expanded(child:Padding(padding:EdgeInsets.all(GreenGlass.of(context)==null?0:7),
   child:ClipRRect(borderRadius:BorderRadius.circular(9),child:ColoredBox(color:Theme.of(context).colorScheme.surfaceContainer,
    child:_pdfViewer(context))))),

  if(!fullScreen&&count>0)Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:DecoratedBox(
   decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainer,
    borderRadius:BorderRadius.circular(24),border:Border.all(color:Theme.of(context).colorScheme.outlineVariant)),
   child:Row(mainAxisSize:MainAxisSize.min,mainAxisAlignment:MainAxisAlignment.center,children:[
    IconButton(tooltip:'Previous page',onPressed:page>1?()=>turn(page-1):null,icon:const Icon(Icons.chevron_left)),
    Text('${scrubPage?.round()??(page==0?1:page)} / $count',
      semanticsLabel:'Page ${scrubPage?.round()??(page==0?1:page)} of $count',style:const TextStyle(fontWeight:FontWeight.w700)),
    IconButton(tooltip:'Next page',onPressed:page<count?()=>turn(page+1):null,icon:const Icon(Icons.chevron_right)),
   ]))),
  if(!fullScreen&&GreenGlass.of(context)!=null&&count>1)Slider(
    value:(scrubPage??page.toDouble()).clamp(1,count).toDouble(),min:1,max:count.toDouble(),
    semanticFormatterCallback:(value)=>'Page ${value.round()}',
    onChanged:(value)=>setState(()=>scrubPage=value),
    onChangeEnd:(value){setState(()=>scrubPage=null);turn(value.round());}),
  if(fullScreen)Align(alignment:Alignment.centerRight,child:IconButton(tooltip:'Exit full-screen reading',
    onPressed:()=>setState(()=>fullScreen=false),icon:const Icon(Icons.fullscreen_exit))),
 ]):error!=null?Center(child:AsyncError(error!,_retry)):const Center(child:CircularProgressIndicator());
  // Retain the same viewer element and position when showing/hiding the toolbar.
  return Scaffold(appBar:fullScreen?null:AppBar(title:Text(widget.title,maxLines:2,overflow:TextOverflow.ellipsis),
   actions:[
    if(error!=null) WhatsAppSupport(iconOnly:true,details:SupportContext(
      category:purchased?SupportCategory.summaries:SupportCategory.materials,
      origin:purchased?'summary_reader':'material_reader',
      course:RegExp(r'\b[A-Z]{2,5}[0-9]{3}\b').firstMatch(widget.title.toUpperCase())?.group(0),
      diagnostic:error is ApiException?(error as ApiException).code:null,
    )),
    if(count>0) IconButton(tooltip:'Find a page',onPressed:_jump,icon:const Icon(Icons.search,size:20)),
    if(count>0) PopupMenuButton<String>(onSelected:(value){
     switch(value){
      case 'bookmark':unawaited(_setBookmark());
      case 'goto':if(bookmark!=null)turn(bookmark!);
      case 'full':setState(()=>fullScreen=true);
      case 'offline':unawaited(save());
      case 'download':unawaited(exportPdf(print:false));
      case 'print':unawaited(exportPdf(print:true));
     }
    },itemBuilder:(_)=>[
     PopupMenuItem(value:'bookmark',child:Text(bookmark==page?'Remove page bookmark':'Bookmark this page')),
     if(bookmark!=null)PopupMenuItem(value:'goto',child:Text('Go to bookmarked page ($bookmark)')),
     const PopupMenuItem(value:'full',child:Text('Full-screen reading')),
     if(purchased&&purchasedBytes!=null) ...[
       PopupMenuItem(value:'download',enabled:!exporting,child:const Text('Download PDF')),
       PopupMenuItem(value:'print',enabled:!exporting,child:const Text('Print PDF')),
     ],
     if(canDownload)PopupMenuItem(value:'offline',enabled:!saving&&!saved,
       child:Text(saved?'Available offline':'Save for offline reading')),
    ]),
   ]),body:SafeArea(top:fullScreen,child:body));
 }
 void turn(int target){
  if(controller.isReady)unawaited(controller.goToPage(pageNumber:target));
 }
}

class NativeDownloads extends StatefulWidget {
 const NativeDownloads({super.key,required this.api});
 final ApiClient api;
 @override State<NativeDownloads> createState()=>_NativeDownloadsState();
}
class _NativeDownloadsState extends State<NativeDownloads> {
 late Future<List<OfflineMaterial>> items=OfflineMaterials.list();
 void reload()=>setState(()=>items=OfflineMaterials.list());
 @override Widget build(BuildContext context)=>NuPage(title:'Downloads',child:FutureBuilder(
  future:items,builder:(context,snapshot){
   if(snapshot.hasError)return Center(child:AsyncError('Downloads could not be opened.',reload));
   if(!snapshot.hasData)return const Center(child:CircularProgressIndicator());
   final rows=snapshot.data!;
   if(rows.isEmpty)return const Center(child:Padding(padding:EdgeInsets.all(20),child:Text('Open a public course material in the reader and use Save for offline reading.')));
   return ListView.builder(padding:const EdgeInsets.all(18),itemCount:rows.length,itemBuilder:(context,i){
    final item=rows[i];
    return NuPanel(padding:0,child:ListTile(leading:const Icon(Icons.picture_as_pdf_outlined),
     title:Text(item.title),subtitle:Text('${(item.size/1000000).toStringAsFixed(1)} MB · available offline'),
     onTap:()=>pushNu(context,NativePdf(api:widget.api,path:item.path,title:item.title)),
     trailing:IconButton(tooltip:'Remove offline copy',icon:const Icon(Icons.delete_outline),onPressed:()async{
      final remove=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
       title:const Text('Remove offline copy?'),content:Text(item.title),
       actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Remove'))]));
      if(remove!=true||!mounted)return;
      try{await OfflineMaterials.remove(item);if(mounted)reload();}
      catch(_){if(mounted)nuMessage(this.context,'Unable to remove this file.');}
     })));
   });
  }));
}

class MaterialLibrary extends StatefulWidget {
  const MaterialLibrary({
    super.key, required this.api, this.userId, this.summaries = false, this.onSignIn,
  });
  final ApiClient api;
  final String? userId;
  final bool summaries;
  final Future<bool> Function()? onSignIn;
  @override
  State<MaterialLibrary> createState() => _MaterialLibraryState();
}

class _MaterialLibraryState extends State<MaterialLibrary> {
  final search = TextEditingController();
  List<Map<String, dynamic>> rows = [];
  String query = '';
  Object? error;
  bool busy = false, more = false;
  int page = 1, revision = 0;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> load({bool next = false, String? term}) async {
    if (next && busy) return;
    final token = ++revision;
    final target = (term ?? query).trim();
    final requested = next ? page + 1 : 1;
    setState(() {
      busy = true;
      error = null;
      if (target != query) {
        rows = [];
        more = false;
      }
      query = target;
    });
    try {
      final route = widget.summaries ? '/course-summaries/catalogue' : '/materials';
      final data = unpack(await widget.api.getJson(
        '$route?q=${Uri.encodeQueryComponent(target)}&page=$requested',
      ));
      if (!mounted || token != revision) return;
      setState(() {
        rows = next ? [...rows, ...records(data['items'])] : records(data['items']);
        page = requested;
        more = data['has_more'] == true;
      });
    } catch (e) {
      if (mounted && token == revision) setState(() => error = e);
    } finally {
      if (mounted && token == revision) setState(() => busy = false);
    }
  }

  void open(Map<String, dynamic> row) {
    final code = '${row['course_code']}';
    if (widget.summaries) {
      pushNu(context, NativeSummary(api: widget.api, code: code, signedIn: widget.userId != null,
        userId: widget.userId, onSignIn: widget.onSignIn));
      return;
    }
    if (GreenGlass.of(context) == null) {
      pushNu(context, NativeStudy(api: widget.api, row: row, userId: widget.userId));
      return;
    }
    pushNu(context, NativePdf(api: widget.api, path: '/materials/${row['id']}/pdf',
      title: '$code · Course Material'));
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.summaries ? 'Smart Course Summary' : 'Course Materials';
    return NuPage(title: label, child: RefreshIndicator(
      onRefresh: load,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(padding: const EdgeInsets.fromLTRB(13, 12, 13, 8),
            sliver: SliverList.list(children: [
              GlassHero(
                title: widget.summaries ? 'Revise by unit' : 'The PDF library',
                subtitle: widget.summaries
                  ? 'Shorter reads built from complete course materials.'
                  : 'Find a course, open its PDF, and keep studying on the go.',
                icon: widget.summaries ? Icons.auto_stories_rounded : Icons.picture_as_pdf_rounded,
              ),
              const SizedBox(height: 12),
              StudySearch(controller: search,
                hint: widget.summaries ? 'Search course code' : 'Search course code or title',
                onSubmit: (value) => load(term: value)),
              const SizedBox(height: 4),
              NuTitle(query.isEmpty ? 'Browse courses' : 'Results for $query',
                subtitle: widget.summaries ? 'Choose a course to see its summary.' : 'Tap a course to open its PDF.'),
              if (busy) const LinearProgressIndicator(minHeight: 2),
              if (error != null) StudyError(feature: label, error: error!, retry: load),
              if (!busy && error == null && rows.isEmpty)
                const StudyNotice(title: 'No courses found',
                  message: 'Try a course code such as GST101, or clear your search.', icon: Icons.search_off_rounded),
            ])),
          SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 13), sliver: SliverList.builder(
            itemCount: rows.length,
            itemBuilder: (context, index) {
              final row = rows[index], code = '${rows[index]['course_code']}';
              final title = '${row['title'] ?? ''}'.trim();
              final note = title.isEmpty || title == code ? (widget.summaries ? 'Unit-by-unit revision' : 'Course material') : title;
              return Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: StudyFileRow(
                  title: code,
                  subtitle: widget.summaries ? note : 'PDF  ·  $note',
                  icon: widget.summaries ? const GlassLineIcon(Icons.auto_stories_rounded) : const PdfFileBadge(),
                  onTap: () => open(row),
                  trailing: ResourceBookmarkButton(key: ValueKey('bookmark-$code-${widget.summaries}'),
                    api: widget.api, userId: widget.userId, resource: courseBookmark(code, summary: widget.summaries)),
                ),
              );
            },
          )),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(13, 6, 13, 22),
            child: more ? GlassAction(label: 'Load more courses', onPressed: busy ? null : () => load(next: true)) : null,
          )),
        ],
      ),
    ));
  }
}

class NativeStudy extends StatefulWidget {const NativeStudy({super.key,required this.api,required this.row,this.userId});final ApiClient api;final Map<String,dynamic> row;final String? userId;@override State<NativeStudy> createState()=>_NativeStudyState();}
class _NativeStudyState extends State<NativeStudy>{
 List<Map<String,dynamic>> sections=[];Set<int> done={};Object? error;bool loading=true,stateReady=false,saving=false;String tab='Overview';final notes=TextEditingController();late final StudyStateStore state;
 String get code=>'${widget.row['course_code']}'.replaceAll(' ','').toUpperCase();
 @override void initState(){super.initState();state=StudyStateStore(api:widget.api,courseCode:code,userId:widget.userId);load();}
 @override void dispose(){notes.dispose();super.dispose();}
 Future<void> _draftWrites=Future.value();
 void draftNote(String value){
   _draftWrites=_draftWrites.then((_)async{
     final storage=await SharedPreferences.getInstance();
     if(value==state.notes){await storage.remove('${state.slot}-draft');}
     else if(!await storage.setString('${state.slot}-draft',value)){throw StateError('Draft unavailable');}
   }).catchError((Object e){if(mounted)nuMessage(context,'Could not store this draft. Save your notes before leaving.');});
 }
 void syncFromState(){done=Set<int>.from(state.done);if(notes.text!=state.notes)notes.text=state.notes;}
 Future<void> load()async{
  if(mounted)setState(()=>loading=true);Object? materialError;
  try{
    final data=unpack(await widget.api.getJson('/study/$code'));
    sections=records(data['sections']);
    if(mounted&&sections.isNotEmpty)await StudyActivity.opened(widget.userId??'guest',code);
    try{await state.rememberUnitCount(sections.length);}catch(_){/* Cache metadata is optional. */}
  }catch(e){materialError=e;}
  await state.load();
  String? draft;
  try{draft=(await SharedPreferences.getInstance()).getString('${state.slot}-draft');}catch(_){}
  if(mounted)setState((){syncFromState();if(draft!=null){notes.text=draft;tab='Notes';}stateReady=true;error=materialError;loading=false;});
 }
 Future<void> save()async{
  if(!stateReady||saving)return;setState(()=>saving=true);
  try{await _draftWrites;await state.save(done,notes.text);if(!state.hasConflict)draftNote(state.notes);if(!mounted)return;setState(syncFromState);if(state.hasConflict){nuMessage(context,'Your notes changed on another device. Review both versions below.');}else if(state.syncPending){nuMessage(context,'Saved on this device. It will sync when your connection returns.');}else{nuMessage(context,widget.userId==null?'Study progress saved on this device.':'Study progress synced to your account.');}}
  catch(e){if(mounted)nuMessage(context,e);}finally{if(mounted)setState(()=>saving=false);}
 }
 Future<void> resolveConflict(bool keepLocal)async{
  if(saving)return;setState(()=>saving=true);
  try{if(keepLocal){await state.keepLocalNotes();}else{await state.useRemoteNotes();}if(!mounted)return;setState(syncFromState);nuMessage(context,state.hasConflict?'The notes changed again. Review the latest versions.':state.syncPending?'Your choice is saved on this device and will sync when online.':'Study notes synced.');}
  catch(e){if(mounted)nuMessage(context,e);}finally{if(mounted)setState(()=>saving=false);}
 }
 Widget conflictPanel(){final remote=state.conflictNotes;if(remote==null)return const SizedBox.shrink();return NuPanel(color:const Color(0xfffff3cd),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Row(children:[Icon(Icons.sync_problem_rounded),SizedBox(width:8),Expanded(child:Text('Your notes changed on another device',style:TextStyle(fontWeight:FontWeight.w800)))]),const SizedBox(height:8),const Text('Completed units have been merged safely. Choose which note text should be kept on your account.'),const SizedBox(height:12),const Text('OTHER DEVICE NOTES',style:TextStyle(fontSize:10,fontWeight:FontWeight.w800)),const SizedBox(height:5),SelectableText(remote,maxLines:8),const SizedBox(height:12),Wrap(spacing:8,runSpacing:8,children:[FilledButton(onPressed:saving?null:()=>resolveConflict(true),child:const Text('Keep my notes')),OutlinedButton(onPressed:saving?null:()=>resolveConflict(false),child:const Text('Use other device notes'))]) ]));}
 @override Widget build(BuildContext context){final percent=sections.isEmpty?0.0:done.where((i)=>i<sections.length).length/sections.length;return NuPage(title:'Study',actions:[ResourceBookmarkButton(api:widget.api,userId:widget.userId,resource:courseBookmark(code))],child:ListView(padding:EdgeInsets.all(16),children:[NuPanel(child:Row(children:[GlossIcon(Icons.work_rounded),SizedBox(width:14),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('YOUR COURSE',style:TextStyle(fontSize:10,color:Theme.of(context).colorScheme.primary)),Text('$code · ${widget.row['title']??''}',style:TextStyle(fontSize:18,fontWeight:FontWeight.w800)),if(state.syncPending)Padding(padding:EdgeInsets.only(top:5),child:Text(state.hasConflict?'Sync needs your choice':'Saved locally · sync pending',style:TextStyle(fontSize:10,fontWeight:FontWeight.w700,color:Theme.of(context).colorScheme.primary)))])),SizedBox(width:54,height:54,child:Stack(alignment:Alignment.center,children:[CircularProgressIndicator(value:percent,backgroundColor:nuMint,strokeWidth:6),Text('${(percent*100).round()}%',style:TextStyle(fontWeight:FontWeight.w800))]))])),
 SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[for(final t in ['Overview','Modules','Reader','Quiz','Notes'])Padding(padding:EdgeInsets.only(right:6),child:ChoiceChip(label:Text(t),selected:tab==t,onSelected:(_)=>setState(()=>tab=t)))])),SizedBox(height:14),
 if(tab=='Notes')... [NuTitle('My notes & review',subtitle:'Keep your own explanations, highlights and revision questions.'),if(state.hasConflict)conflictPanel(),TextField(controller:notes,onChanged:draftNote,maxLines:14,enabled:stateReady&&!saving,decoration:InputDecoration(hintText:'What did you learn today?')),FilledButton(onPressed:stateReady&&!saving?save:null,child:Text(saving?'Saving…':'Save notes'))]
 else if(tab=='Quiz')...[NuTitle('Active recall'),Text('Practise recalling a course unit, then reveal the material to check your understanding.'),FilledButton(onPressed:sections.isEmpty?null:()=>pushNu(context,StudyRecall(sections)),child:Text('Start recall practice'))]
 else if(tab=='Reader')... [NuTitle('Course material'),FilledButton.icon(onPressed:()=>pushNu(context,NativePdf(api:widget.api,path:'/materials/${widget.row['id']}/pdf',title:code)),icon:Icon(Icons.menu_book),label:Text('Open PDF reader'))]
 else ...[NuPanel(color:nuMint,child:Row(children:[Expanded(child:Text('Build your knowledge, one unit at a time.',style:TextStyle(fontWeight:FontWeight.w700,color:nuInk(context)))),ToolArtwork(icon:Icons.menu_book_rounded)])),NuTitle('Course modules'),if(loading)LinearProgressIndicator(),if(error!=null)AsyncError(error!,load),for(var i=0;i<sections.length;i++)NuPanel(padding:4,child:ListTile(leading:GlossIcon(Icons.menu_book_rounded,label:'${i+1}',size:40,color:i%3==1?nuGold:i%3==2?nuRed:nuGreen),title:Text('${sections[i]['unit_title']}',style:TextStyle(fontSize:14,fontWeight:FontWeight.w700)),subtitle:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('${sections[i]['module_title']}',style:TextStyle(fontSize:11)),SizedBox(height:6),LinearProgressIndicator(value:done.contains(i)?1:0,backgroundColor:nuMint)]),trailing:Icon(done.contains(i)?Icons.check_circle:Icons.chevron_right,color:nuGreen),onTap:()async{final complete=await pushNu<bool>(context,NuPage(title:'${sections[i]['unit_title']}',child:ListView(padding:EdgeInsets.all(22),children:[SelectableText('${sections[i]['source_text']}',style:TextStyle(fontSize:16,height:1.7)),SizedBox(height:24),FilledButton(onPressed:()=>Navigator.pop(context,true),child:Text('Mark as read'))])));if(complete==true&&mounted&&stateReady&&!saving&&!done.contains(i)){setState(()=>done.add(i));await StudyActivity.completed(widget.userId??'guest',DateTime.now());if(mounted)await save();}}))],
 NuTitle('Study tools'),Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
 for(final t in [('Summarize',Icons.summarize_rounded,nuGreen),('Explain',Icons.chat_bubble_rounded,nuRed),('Active Recall',Icons.psychology_rounded,nuGold),('Pomodoro',Icons.timer_rounded,nuGreen),('Voice Reader',Icons.volume_up_rounded,nuRed)])Expanded(child:InkWell(onTap:()=>pushNu(context,switch(t.$1){'Summarize'=>NativeSummary(api:widget.api,code:code,signedIn:widget.userId!=null,userId:widget.userId),'Pomodoro'=>FocusTimer(),'Active Recall'=>StudyRecall(sections),_=>NativeUnavailable(t.$1)}),child:Column(children:[GlossIcon(t.$2,color:t.$3,size:40),SizedBox(height:7),Text(t.$1,textAlign:TextAlign.center,style:TextStyle(fontSize:9,fontWeight:FontWeight.w700))])))]),
 SizedBox(height:18),Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Expanded(child:NuPanel(color:Color(0xfffff0b7),padding:12,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('Smart Course Summary',style:TextStyle(fontSize:12,fontWeight:FontWeight.w800)),SizedBox(height:6),Text('A focused summary for your revision.',style:TextStyle(fontSize:10)),TextButton(onPressed:()=>pushNu(context,NativeSummary(api:widget.api,code:code,signedIn:widget.userId!=null,userId:widget.userId)),child:Text('Open summary',style:TextStyle(fontSize:10)))]))),SizedBox(width:10),Expanded(child:NuPanel(color:nuMint,padding:12,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('My Notes & Review',style:TextStyle(fontSize:12,fontWeight:FontWeight.w800)),SizedBox(height:6),Text('Keep your notes and revision questions.',style:TextStyle(fontSize:10)),TextButton(onPressed:()=>setState(()=>tab='Notes'),child:Text('Open notebook',style:TextStyle(fontSize:10)))])))]),SizedBox(height:20)]));}}

class NativeSummary extends StatefulWidget {
  const NativeSummary({
    super.key, required this.api, required this.code, required this.signedIn,
    this.userId, this.onSignIn,
  });
  final ApiClient api;
  final String code;
  final bool signedIn;
  final String? userId;
  final Future<bool> Function()? onSignIn;

  @override
  State<NativeSummary> createState() => _NativeSummaryState();
}

class _NativeSummaryState extends State<NativeSummary> {
  Map<String, dynamic>? outline;
  Object? error;
  bool busy = false, confirming = false;
  int revealed = -1;
  int? failedSection;
  late bool signedIn = widget.signedIn;
  String get code => widget.code.replaceAll(' ', '').toUpperCase();

  Future<bool> signIn() async {
    if (widget.onSignIn == null) {
      nuMessage(context, 'Sign in from My Account to open your summaries.');
      return false;
    }
    final ok = await widget.onSignIn!();
    if (ok && mounted) setState(() {signedIn = true; error = null;});
    return ok && mounted;
  }

  Future<void> start() async {
    if (busy) return;
    setState(() {busy = true; error = null; failedSection = null;});
    try {
      if (!signedIn && !await signIn()) return;
      if (!mounted) return;
      final session = widget.api.sessionGeneration;
      final access = unpack(await widget.api.getJson('/course-summary?action=check_access&course=$code'));
      if (!mounted) return;
      final owned = access['has_access'] == true;
      final price = int.tryParse('${access['price']}');
      if (price == null || price < 0) throw const ApiException('The summary price could not be confirmed.');
      if (!owned && AppConfig.playStoreEdition) {
        throw const ApiException('This summary is not available on this account.');
      }
      if (!owned) {
        setState(() => confirming = true);
        final confirmed = await showModalBottomSheet<bool>(
          context: context, useSafeArea: true, isScrollControlled: true,
          showDragHandle: true,
          builder: (context) => Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.paddingOf(context).bottom),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              GlassHero(title: 'Unlock $code', subtitle: 'One purchase opens the complete Smart Course Summary.',
                icon: Icons.lock_open_rounded, compact: true),
              NuTitle(naira(price * 100), subtitle: 'Paid from your central wallet once the first unit is ready.'),
              GlassAction(label: 'Confirm and open', onPressed: () => Navigator.pop(context, true)),
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            ]),
          ),
        );
        if (mounted) setState(() => confirming = false);
        if (confirmed != true || !mounted || session != widget.api.sessionGeneration) return;
      }
      if (session != widget.api.sessionGeneration) return;
      final opened = unpack(await widget.api.postJson('/course-summary?action=summarize_init',
        {'course_code': code, if (!AppConfig.playStoreEdition) 'expected_price': price}));
      if (mounted && session == widget.api.sessionGeneration) setState(() {
        outline = opened;
        revealed = int.tryParse('${opened['last_revealed_section']}') ?? -1;
      });
    } catch (e) {
      if (mounted) setState(() => error = e);
    } finally {
      if (mounted) setState(() {busy = false; confirming = false;});
    }
  }

  Future<void> section(int index, String title) async {
    if (busy || index > revealed + 1) return;
    setState(() {busy = true; error = null; failedSection = null;});
    try {
      final result = unpack(await widget.api.postJson('/course-summary?action=summarize_section',
        {'course_code':code,'section_index':index}));
      if (!mounted) return;
      setState(() {
        final last = int.tryParse('${result['last_revealed_section']}') ?? index;
        if (last > revealed) revealed = last;
      });
      await pushNu(context, NuPage(title: '$code Summary', child: ListView(
        padding: const EdgeInsets.fromLTRB(13, 12, 13, 22), children: [
          GlassHero(title: title, subtitle: 'Smart Course Summary  ·  $code', icon: Icons.auto_stories_rounded),
          ...structured(result['section']),
        ],
      )));
    } catch (e) {
      if (mounted) setState(() {error = e; failedSection = index;});
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String _summaryText(Object? value) {
    if (value is List) {
      return value.map(_summaryText).where((text) => text.isNotEmpty).toSet().join('\n\n');
    }
    if (value is Map) {
      final lead = (value['term'] ?? value['title'] ?? value['question'])?.toString().trim();
      final text = value.entries.where((entry) => !['term','title','question'].contains(entry.key))
        .map((entry) => _summaryText(entry.value)).where((item) => item.isNotEmpty).toSet().toList();
      if (text.length > 1) {
        final first = text.first.toLowerCase().replaceFirst(RegExp(r'[.!?]$'), '');
        if (text.skip(1).any((next) => next.toLowerCase().startsWith('$first.')
          || next.toLowerCase().startsWith('$first '))) text.removeAt(0);
      }
      if (lead == null || lead.isEmpty) return text.join(' ');
      return text.isEmpty ? lead : '$lead — ${text.join(' ')}';
    }
    return value?.toString().trim() ?? '';
  }

  List<Widget> structured(dynamic value) {
    const headings = {'overview':'Unit overview','key_terms':'Key terms','key_points':'Key points',
      'revision_questions':'Quick review','worked_examples':'Worked examples','exam_tips':'Exam tips'};
    final sections = value is Map && !value.containsKey('term') ? value : {'Study notes':value};
    return [
      for (final section in sections.entries)
        if (_summaryText(section.value) case final String text when text.isNotEmpty) ...[
          NuTitle(headings[section.key] ?? '${section.key}'.replaceAll('_',' ')),
          Padding(padding:const EdgeInsets.only(bottom:9),child:GlassSurface(
            radius:16,padding:const EdgeInsets.all(13),
            child:SelectableText(text,style:const TextStyle(fontSize:15,height:1.6)),
          )),
        ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final sections = records(outline?['sections']);
    return NuPage(title: 'Smart Course Summary · $code',
      actions: [ResourceBookmarkButton(api: widget.api, userId: widget.userId,
        resource: courseBookmark(code, summary: true))],
      child: ListView(padding: const EdgeInsets.fromLTRB(13, 12, 13, 22), children: [
        GlassHero(title: 'Make each unit count', subtitle: '$code  ·  A focused study guide',
          icon: Icons.summarize_rounded),
        const SizedBox(height: 11),
        if (busy && !confirming) const LinearProgressIndicator(minHeight: 2),
        if (error != null) ...[
          StudyError(feature: 'Smart Course Summary', error: error!,
            retry: () {
              final index = failedSection;
              if (index == null) {start();return;}
              final item = sections.where((r) => r['index'] == index).firstOrNull;
              section(index, '${item?['unit_title'] ?? 'Unit ${index + 1}'}');
            },
            signIn: widget.onSignIn == null ? null : () async {
              if (await signIn() && outline == null) await start();
            }),
          const SizedBox(height: 8),
        ],
        if (outline == null) ...[
          const StudyNotice(title: 'One course, one unlock',
            message: 'Review the price first. Open units in order and return to the same summary whenever you need it.',
            icon: Icons.menu_book_outlined),
          const SizedBox(height: 10),
          GlassAction(label: busy ? 'Preparing your summary…' : 'Open Smart Course Summary',
            icon: Icons.arrow_forward_rounded, onPressed: busy ? null : start),
        ] else ...[
          NuTitle('Your summary units', subtitle: '${(revealed + 1).clamp(0, sections.length)} of ${sections.length} opened'),
          for (final item in sections)
            if (item['index'] is int)
              GlassRow(
                icon: (item['index'] as int) <= revealed ? Icons.check_circle_outline_rounded
                  : (item['index'] as int) > revealed + 1 ? Icons.lock_outline_rounded : Icons.auto_stories_rounded,
                title: '${item['unit_title']}',
                subtitle: '${item['module_title']}',
                onTap: busy || (item['index'] as int) > revealed + 1 ? null
                  : () => section(item['index'] as int, '${item['unit_title']}'),
              ),
        ],
      ]),
    );
  }
}

class NativeFees extends StatefulWidget{const NativeFees(this.api,{super.key});final ApiClient api;@override State<NativeFees> createState()=>_NativeFeesState();}
class _NativeFeesState extends State<NativeFees>{List<Map<String,dynamic>> options=[];String? program,level,semester;Map<String,dynamic>? result;Object? error;bool busy=false;@override void initState(){super.initState();load();}Future<void> load()async{try{final d=unpack(await widget.api.getJson('/fees/options'));if(mounted)setState(()=>options=records(d['items']));}catch(e){if(mounted)setState(()=>error=e);}}
 Future<void> calculate()async{if(program==null||level==null||semester==null)return;setState(()=>busy=true);try{final r=unpack(await widget.api.postJson('/fees/calculate',{'program':program,'level':level,'semester':semester}));if(mounted)setState((){result=r;error=null;});}catch(e){if(mounted)setState(()=>error=e);}finally{if(mounted)setState(()=>busy=false);}}
 Widget select(String name,String? value,List<String> values,void Function(String?) changed)=>Padding(padding:EdgeInsets.only(bottom:12),child:DropdownButtonFormField<String>(initialValue:value,isExpanded:true,decoration:InputDecoration(labelText:name),items:values.toSet().map((v)=>DropdownMenuItem(value:v,child:Text(v,overflow:TextOverflow.ellipsis))).toList(),onChanged:changed));
 @override Widget build(BuildContext context)=>NuPage(title:'Fee Checker',child:ListView(padding:EdgeInsets.all(18),children:[NuTitle('Plan your registration',subtitle:'Course and fee records from NOUN Update.'),select('Programme',program,options.map((x)=>'${x['program']}').toList(),(v)=>setState((){program=v;level=null;semester=null;result=null;})),KeyedSubtree(key:ValueKey(program),child:select('Level',level,options.where((x)=>x['program']==program).map((x)=>'${x['level']}').toList(),(v)=>setState((){level=v;semester=null;result=null;}))),KeyedSubtree(key:ValueKey('$program-$level'),child:select('Semester',semester,options.where((x)=>x['program']==program&&'${x['level']}'==level).map((x)=>'${x['semester']}').toList(),(v)=>setState(()=>semester=v))),FilledButton(onPressed:busy?null:calculate,child:Text('Check fees')),if(busy)LinearProgressIndicator(),if(error!=null)AsyncError(error!,load),if(result!=null)...[NuTitle('Fee summary'),NuPanel(color:nuMint,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('DATABASE-LISTED TOTAL'),Text(result!['total_kobo']==null?'Semester fee needs confirmation':naira(result!['total_kobo']),style:TextStyle(fontSize:28,fontWeight:FontWeight.w800,color:Theme.of(context).colorScheme.primary)),Text('Course fees ${naira(result!['course_kobo'])} · Exam fees ${naira(result!['exam_kobo'])}'),Text('${result!['units']} units'),SizedBox(height:10),Text('${result!['notice']}',style:TextStyle(fontSize:12))])),for(final r in records(result!['items']))NuPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('${r['code']} · ${r['title']}',style:TextStyle(fontWeight:FontWeight.w700)),Text('${r['units']} units · ${r['status']}'),Text('Course ${naira(r['course_kobo'])} · Exam ${naira(r['exam_kobo'])}'),if(r['examinable']==false)Text('Not examinable',style:TextStyle(color:Theme.of(context).colorScheme.primary))]))]]));}

class NativeCalendar extends StatefulWidget {
 const NativeCalendar(this.api,{super.key,this.embedded=false,this.initialCalendar,this.bottomInset=0});
 final ApiClient api;
 final bool embedded;
 final double bottomInset;
 final Future<Map<String,dynamic>>? initialCalendar;
 @override State<NativeCalendar> createState()=>_NativeCalendarState();
}
class _NativeCalendarState extends State<NativeCalendar>{
 late Future<Map<String,dynamic>> data;
 String query='',period='All';
 @override void initState(){super.initState();data=widget.initialCalendar??_fetch();}
 @override void didUpdateWidget(covariant NativeCalendar oldWidget){
  super.didUpdateWidget(oldWidget);
  if(widget.initialCalendar!=null&&oldWidget.initialCalendar!=widget.initialCalendar)data=widget.initialCalendar!;
 }
 Future<Map<String,dynamic>> _fetch()=>widget.api.getJson('/calendar').then(unpack);
 void reload(){data=_fetch();}
 Widget _eventRow(BuildContext context,Map<String,dynamic> ev,int index,int total){
  final label=[date(context,ev['start_at']),if(ev['end_at']!=null)date(context,ev['end_at'])].join(' – ');
  if(GreenGlass.of(context)==null)return GlassRow(icon:Icons.event_available_outlined,title:'${ev['title']}',
    subtitle:label,onTap:()=>detail(ev));
  final scheme=Theme.of(context).colorScheme;
  final now=DateTime.now();
  final start=DateTime.tryParse('${ev['start_at']}');
  final end=DateTime.tryParse('${ev['end_at']}')??start;
  final endCutoff=end!=null&&end.hour==0&&end.minute==0&&end.second==0?
    DateTime(end.year,end.month,end.day+1):end;
  final complete=endCutoff?.isBefore(now)==true;
  final ongoing=!complete&&start!=null&&!start.isAfter(now);
  final status=complete?'Completed':ongoing?'Ongoing':start==null?'Date to be confirmed':'Upcoming';
  return Stack(children:[
   Positioned(top:index==0?23:0,bottom:index+1==total?null:0,height:index+1==total?23:null,
     left:10,width:2,child:ColoredBox(color:scheme.outlineVariant)),
   Padding(padding:const EdgeInsets.only(left:29),child:GlassRow(icon:Icons.event_available_outlined,
     title:'${ev['title']}',subtitle:'$label · $status',compact:true,onTap:()=>detail(ev))),
   Positioned(top:12,left:0,child:ExcludeSemantics(child:Container(width:22,height:22,
     decoration:BoxDecoration(shape:BoxShape.circle,color:complete?const Color(0xff098039):ongoing?const Color(0xffae7204):scheme.surfaceContainerHigh),
     child:Icon(complete?Icons.check_rounded:ongoing?Icons.circle_rounded:Icons.schedule_rounded,size:13,color:complete||ongoing?Colors.white:scheme.onSurfaceVariant)))),
  ]);
 }
 String session(Map<String,dynamic> event){
  final listed='${event['semester']??event['session']??''}';
  return RegExp(r'^[0-9]{4}_[12]$').hasMatch(listed)?listed:'';
 }
 String date(BuildContext context,Object? value){
  final d=DateTime.tryParse('${value??''}');
  if(d!=null)return MaterialLocalizations.of(context).formatMediumDate(d);
  final raw='${value??''}'.trim();
  return raw.isEmpty?'Date to be confirmed':raw;
 }
 void detail(Map<String,dynamic> event)=>pushNu(context,NuPage(title:'Academic date',child:ListView(
  padding:const EdgeInsets.all(18),children:[
   GlassHero(title:'${event['title']}',subtitle:date(context,event['start_at']),icon:Icons.calendar_month_outlined),
   const SizedBox(height:12),
   if(event['end_at']!=null)GlassRow(icon:Icons.flag_outlined,title:'Ends',subtitle:date(context,event['end_at'])),
   if('${event['description']??event['notes']??''}'.trim().isNotEmpty)
    NuPanel(child:SelectableText('${event['description']??event['notes']}')),
 ])));
 @override Widget build(BuildContext context){
  final content=FutureBuilder(
  future:data,builder:(context,snapshot){
   if(snapshot.hasError)return Center(child:AsyncError(snapshot.error!,()=>setState(reload)));
   if(!snapshot.hasData)return const Center(child:CircularProgressIndicator());
   final all=records(snapshot.data!['events']);
   final periods=all.map(session).where((v)=>v.isNotEmpty).toSet().toList()..sort();
   final events=all.where((ev)=>(period=='All'||session(ev)==period)&&
    '${ev['title']} ${ev['category']}'.toLowerCase().contains(query)).toList();
   return RefreshIndicator(onRefresh:() async {
    setState(reload);
    try{await data;}catch(_){/* The page shows a retry action. */}
   },child:ListView(physics:const AlwaysScrollableScrollPhysics(),
    padding:EdgeInsets.fromLTRB(15,8,15,25+widget.bottomInset),children:[
    if(periods.isNotEmpty)...[
     GlassSegments(labels:['All',...periods],selected:['All',...periods].indexOf(period),
       onSelected:(i)=>setState(()=>period=['All',...periods][i])),
     const SizedBox(height:8),
    ],
    TextField(onChanged:(v)=>setState(()=>query=v.trim().toLowerCase()),
     decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'Search dates and events')),
    const SizedBox(height:10),
    for(var i=0;i<events.length;i++)_eventRow(context,events[i],i,events.length),
    if(events.isEmpty)const NuPanel(child:Text('No dates match this search.')),
   ]));
  });
  return widget.embedded?content:NuPage(title:'Academic Calendar',child:content);
 }
}

class FocusTimer extends StatefulWidget{
 const FocusTimer({super.key,this.minutes=25});
 final int minutes;
 @override State<FocusTimer> createState()=>_FocusTimerState();
}
class _FocusTimerState extends State<FocusTimer>{
 late int seconds=widget.minutes*60;
 Timer? timer;
 @override void dispose(){timer?.cancel();super.dispose();}
 void toggle(){
   if(timer?.isActive==true){timer?.cancel();setState((){});return;}
   final start=seconds;
   final watch=Stopwatch()..start();
   timer=Timer.periodic(const Duration(milliseconds:250),(t){
     final left=(start-watch.elapsed.inSeconds).clamp(0,start);
     if(left==0)t.cancel();
     if(left!=seconds)setState(()=>seconds=left.toInt());
   });
   setState((){});
 }
 @override Widget build(BuildContext context)=>NuPage(title:'Pomodoro focus',child:ListView(
  padding:const EdgeInsets.all(26),children:[
   const SizedBox(height:36),
   Center(child:GlossIcon(Icons.timer_rounded,size:88)),
   NuTitle(seconds==0?'Session complete':'One focused session'),
   LinearProgressIndicator(value:1-seconds/(widget.minutes*60)),
   const SizedBox(height:18),
   FittedBox(fit:BoxFit.scaleDown,child:Text('${seconds~/60}:${(seconds%60).toString().padLeft(2,'0')}',style:TextStyle(fontSize:62,fontWeight:FontWeight.w800,color:Theme.of(context).colorScheme.primary))),
   FilledButton(onPressed:seconds==0?null:toggle,child:Text(timer?.isActive==true?'Pause':'Start')),
   TextButton(onPressed:(){timer?.cancel();setState(()=>seconds=widget.minutes*60);},child:Text('Reset ${widget.minutes} minutes')),
 ]));
}

class NativeCgpa extends StatefulWidget{const NativeCgpa({super.key});@override State<NativeCgpa> createState()=>_NativeCgpaState();}
class _NativeCgpaState extends State<NativeCgpa>{final units=TextEditingController();List<(int,int)> rows=[];int grade=5;@override void dispose(){units.dispose();super.dispose();}@override Widget build(BuildContext context){final total=rows.fold<int>(0,(v,r)=>v+r.$1),points=rows.fold<int>(0,(v,r)=>v+r.$1*r.$2);return NuPage(title:'CGPA Calculator',child:ListView(padding:EdgeInsets.all(20),children:[GreenBanner(title:total==0?'Your CGPA':'${(points/total).toStringAsFixed(2)} / 5.00',text:'Manual estimate · $total course units',icon:Icons.calculate),NuTitle('Add a course'),TextField(controller:units,keyboardType:TextInputType.number,decoration:InputDecoration(labelText:'Course units')),DropdownButton<int>(value:grade,items:[for(var i=5;i>=0;i--)DropdownMenuItem(value:i,child:Text('${['F','E','D','C','B','A'][i]} · $i points'))],onChanged:(v)=>setState(()=>grade=v!)),FilledButton(onPressed:(){final n=int.tryParse(units.text);if(n==null||n<1||n>30){nuMessage(context,'Enter valid course units.');return;}setState(()=>rows.add((n,grade)));units.clear();},child:Text('Add course')),for(var i=0;i<rows.length;i++)ListTile(title:Text('Course ${i+1} · ${rows[i].$1} units'),subtitle:Text('${rows[i].$2} grade points'),trailing:IconButton(icon:Icon(Icons.close),onPressed:()=>setState(()=>rows.removeAt(i)))),Text('This is a manual estimate. Your institution’s official result remains authoritative.') ]));}}

class AcademicOverview extends StatefulWidget {
 const AcademicOverview({super.key,required this.api});final ApiClient api;
 @override State<AcademicOverview> createState()=>_AcademicOverviewState();
}
class _AcademicOverviewState extends State<AcademicOverview>{
 late Future<Map<String,dynamic>> calendar;
 @override void initState(){super.initState();calendar=widget.api.getJson('/calendar').then(unpack);}
 @override Widget build(BuildContext context)=>FutureBuilder<Map<String,dynamic>>(future:calendar,builder:(c,s){
  final events=records(s.data?['events']);
  final upcoming=events.where((e){final date=DateTime.tryParse('${e['start_at']}');return date!=null&&date.isAfter(DateTime.now());}).toList()..sort((a,b)=>'${a['start_at']}'.compareTo('${b['start_at']}'));
  final next=upcoming.isEmpty?null:upcoming.first;
  final known=s.hasData&&s.data!['events'] is List;
  String count(String term)=>known?'${upcoming.where((e)=>'${e['category']} ${e['title']}'.toLowerCase().contains(term)).length}':'—';
  return Column(children:[Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
   for(final r in [('TMA',count('tma'),Icons.assignment_rounded,nuGreen),('Exams',count('exam'),Icons.assignment_rounded,nuRed),('Fees','Check',Icons.account_balance_wallet_rounded,nuGold),('Calendar',known?'${upcoming.length}':'—',Icons.calendar_month_rounded,nuGreen)])
    Expanded(child:Padding(padding:EdgeInsets.symmetric(horizontal:3),child:Material(color:Color.lerp(Theme.of(context).colorScheme.surface,r.$4,nuIsDark(context) ? 0.15 : 0.07),borderRadius:BorderRadius.circular(13),child:InkWell(borderRadius:BorderRadius.circular(13),onTap:()=>pushNu(context,r.$1=='Fees'?NativeFees(widget.api):NativeCalendar(widget.api)),child:Padding(padding:EdgeInsets.symmetric(vertical:12,horizontal:5),child:Column(children:[GlossIcon(r.$3,color:r.$4,size:29),SizedBox(height:8),Text(r.$1,style:TextStyle(fontSize:10,fontWeight:FontWeight.w700)),Text(r.$2,style:TextStyle(fontSize:17,fontWeight:FontWeight.w800,color:nuInk(context)))])))))),
  ]),SizedBox(height:16),PhotoBanner(title:next==null?'Your semester.\nOne step ahead.':'${next['title']}',text:next==null?'Plan your studies, registration and revision.':'${DateTime.parse('${next['start_at']}').difference(DateTime.now()).inDays} days to go',onTap:()=>pushNu(context,NativeCalendar(widget.api)))]);
 });
}

class StudyRecall extends StatefulWidget {
 const StudyRecall(this.sections,{super.key});final List<Map<String,dynamic>> sections;
 @override State<StudyRecall> createState()=>_StudyRecallState();
}
class _StudyRecallState extends State<StudyRecall>{int index=0;bool revealed=false;
 @override Widget build(BuildContext context)=>NuPage(title:'Active recall',child:widget.sections.isEmpty?Center(child:Text('Open a course with available material first.')):ListView(padding:EdgeInsets.all(20),children:[GlossIcon(Icons.psychology_rounded,color:nuGold,size:70),NuTitle('${widget.sections[index]['unit_title']}',subtitle:'Without looking, explain the key ideas in your own words.'),Text('This is self-study practice. It is not an assessed quiz.'),SizedBox(height:20),if(revealed)NuPanel(child:SelectableText('${widget.sections[index]['source_text']}',style:TextStyle(height:1.6)))else FilledButton(onPressed:()=>setState(()=>revealed=true),child:Text('Reveal course material')),TextButton(onPressed:()=>setState((){index=(index+1)%widget.sections.length;revealed=false;}),child:Text('Next unit'))]));
}

/// Re-resolve current website metadata; bookmarks contain no download entitlement.
class SavedMaterialPage extends StatefulWidget {
  const SavedMaterialPage({super.key,required this.api,required this.code,this.userId});
  final ApiClient api;final String code;final String? userId;
  @override State<SavedMaterialPage> createState()=>_SavedMaterialPageState();
}
class _SavedMaterialPageState extends State<SavedMaterialPage>{
  Map<String,dynamic>? row;Object? error;
  @override void initState(){super.initState();load();}
  Future<void> load()async{
    setState(()=>error=null);
    try{
      if(widget.code.length>32||!RegExp(r'^(?:[A-Z0-9]{1,10}-)*[A-Z]{2,8}[0-9]{3}[A-Z0-9]{0,5}(?:[-_][A-Z0-9]{1,10})*$').hasMatch(widget.code))throw const ApiException('Invalid saved course.');
      final data=unpack(await widget.api.getJson('/materials?q=${Uri.encodeQueryComponent(widget.code)}&page=1'));
      final matches=records(data['items']).where((r)=>'${r['course_code']}'.replaceAll(' ','').toUpperCase()==widget.code);
      if(matches.isEmpty)throw const ApiException('This material is no longer listed. Check the course library for an updated version.');
      if(mounted)setState(()=>row=matches.first);
    }catch(e){if(mounted)setState(()=>error=e);}
  }
  @override Widget build(BuildContext context)=>row!=null?NativeStudy(api:widget.api,row:row!,userId:widget.userId):NuPage(title:widget.code,child:Center(child:error!=null?AsyncError(error!,load):const CircularProgressIndicator()));
}

