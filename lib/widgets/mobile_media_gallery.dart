import 'package:flutter/material.dart';
import '../core/api_client.dart';
import '../core/app_config.dart';

/// Official public images managed from Power Space. Not part of student statuses.
class MobileMediaGallery extends StatefulWidget {
  const MobileMediaGallery({super.key, required this.api, required this.revision});
  final ApiClient api;
  final int revision;
  @override
  State<MobileMediaGallery> createState() => _MobileMediaGalleryState();
}

class _MobileMediaGalleryState extends State<MobileMediaGallery>
    with WidgetsBindingObserver {
  List<Map<String,dynamic>> _items=[];
  int _generation=0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }
  @override
  void didUpdateWidget(covariant MobileMediaGallery oldWidget) {
    super.didUpdateWidget(oldWidget);
    if(oldWidget.revision!=widget.revision||oldWidget.api!=widget.api) _load();
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if(state==AppLifecycleState.resumed) _load();
  }
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
  Future<void> _load() async {
    final generation=++_generation;
    try {
      final response=await widget.api.getJson('/app/media/photos');
      final data=response['data'];
      final list=data is Map?data['items']:null;
      final rows=list is List?list.whereType<Map>().map((e)=>Map<String,dynamic>.from(e))
        .where((e)=>RegExp(r'^[1-9][0-9]{0,17}$').hasMatch(e['id'].toString())).toList():<Map<String,dynamic>>[];
      if(mounted&&generation==_generation) setState(()=>_items=rows);
    } catch (_) {
      // A missing endpoint/connection must not block the student dashboard.
      if(mounted&&generation==_generation) setState(()=>_items=[]);
    }
  }
  String _url(Map<String,dynamic> item) {
    final base=Uri.parse(AppConfig.apiBaseUrl);
    return base.replace(path:'/api/central/index.php',queryParameters:{'route':'/app/media/photo/${item['id']}'}).toString();
  }
  void _open(Map<String,dynamic> item) {
    showDialog<void>(context:context,builder:(context)=>Dialog(
      insetPadding:const EdgeInsets.all(16),
      child:SingleChildScrollView(child:Padding(padding:const EdgeInsets.all(12),
        child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[Expanded(child:Text(item['title'].toString(),style:Theme.of(context).textTheme.titleMedium)),
            IconButton(onPressed:()=>Navigator.pop(context),icon:const Icon(Icons.close),tooltip:'Close')]),
          ClipRRect(borderRadius:BorderRadius.circular(10),child:Image.network(_url(item),fit:BoxFit.contain,
            errorBuilder:(_,__,___)=>const Center(child:Text('Picture is unavailable.')))),
          if((item['caption']??'').toString().isNotEmpty)Padding(padding:const EdgeInsets.only(top:10),child:Text(item['caption'].toString())),
        ])),
      ),
    ));
  }
  @override
  Widget build(BuildContext context) {
    if(_items.isEmpty)return const SizedBox.shrink();
    final colors=Theme.of(context).colorScheme;
    final width=MediaQuery.sizeOf(context).width;
    return Padding(padding:const EdgeInsets.only(top:8,bottom:12),
      child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('Official updates',style:Theme.of(context).textTheme.titleMedium),
        const SizedBox(height:8),
        SizedBox(height:190,child:ListView.separated(
          scrollDirection:Axis.horizontal,itemCount:_items.length,
          separatorBuilder:(_,__)=>const SizedBox(width:10),
          itemBuilder:(context,index){
            final item=_items[index];
            return SizedBox(width:(width*.72).clamp(190.0,310.0).toDouble(),child:Material(
              color:colors.surfaceContainerLow,borderRadius:BorderRadius.circular(14),clipBehavior:Clip.antiAlias,
              child:InkWell(onTap:()=>_open(item),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                Expanded(child:Image.network(_url(item),width:double.infinity,fit:BoxFit.cover,cacheWidth:640,
                  errorBuilder:(_,__,___)=>Center(child:Icon(Icons.image_not_supported_outlined,color:colors.onSurfaceVariant)))),
                Padding(padding:const EdgeInsets.all(10),child:Text(item['title'].toString(),maxLines:2,overflow:TextOverflow.ellipsis,
                  style:Theme.of(context).textTheme.labelLarge)),
              ])),
            ));
          },
        )),
      ]),
    );
  }
}
