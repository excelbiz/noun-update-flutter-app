import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import '../core/api_client.dart';
import '../widgets/native_ui.dart';
import 'native_tools.dart';

Future<int> folderBytes(Directory folder) async {
  var total=0;
  if(await folder.exists()){
    await for(final entry in folder.list(recursive:true,followLinks:false)){
      if(entry is File) total+=await entry.length();
    }
  }
  return total;
}

class StorageDataPage extends StatefulWidget {
  const StorageDataPage({super.key,required this.api,this.measure});
  final Future<List<int>> Function()? measure;
  final ApiClient api;
  @override
  State<StorageDataPage> createState()=>_StorageDataState();
}
class _StorageDataState extends State<StorageDataPage>{
  late Future<List<int>> _sizes=widget.measure?.call()??_measure();
  bool _busy=false;
  Future<List<int>> _measure()async{
    final cache=await getApplicationCacheDirectory();
    final root=await getApplicationSupportDirectory();
    final scope=await widget.api.coachCacheScope();
    return Future.wait([
      folderBytes(Directory('${cache.path}/nu-public-v1')),
      folderBytes(Directory('${root.path}/nu-public-materials')),
      if(scope!=null&&RegExp(r'^[0-9a-f]{32}$').hasMatch(scope))
        folderBytes(Directory('${root.path}/nu-coach/$scope')),
    ]);
  }
  void refresh(){if(mounted)setState(()=>_sizes=_measure());}
  Future<void> clear()async{
    setState(()=>_busy=true);
    try{
      await widget.api.clearPublicCache();
      refresh();
      final sizes=await _sizes;
      if(mounted)nuMessage(context,sizes.first==0?'Temporary lists cleared.':'Some files are still in use.');
    }catch(e){if(mounted)nuMessage(context,e);}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  @override
  Widget build(BuildContext context)=>NuPage(title:'Storage & Data',child:ListView(
    padding:const EdgeInsets.all(18),children:[
      const NuTitle('On this device',subtitle:'Measured folders only. Clearing lists keeps your downloads, sign-in, purchases, notes and pending answers.'),
      FutureBuilder<List<int>>(future:_sizes,builder:(context,s){
        if(s.hasError)return AsyncError('Storage could not be measured.',refresh);
        final bytes=s.data;
        if(bytes==null)return const LinearProgressIndicator();
        return NuPanel(child:Column(children:[
          for(var i=0;i<bytes.length;i++)ListTile(contentPadding:EdgeInsets.zero,
            title:Text(const ['Temporary public lists','Downloaded course PDFs','Study Hub · this session'][i]),
            subtitle:Text('${(bytes[i]/1048576).toStringAsFixed(2)} MB · ${bytes[i]} bytes')),
          OutlinedButton(onPressed:_busy||bytes.first==0?null:clear,child:const Text('Clear temporary lists')),
        ]));
      }),
      ListTile(leading:const Icon(Icons.download_done_rounded),title:const Text('Manage downloads'),
        onTap:()async{await pushNu(context,NativeDownloads(api:widget.api));refresh();}),
      const Text('In Study Hub, open a course journey to save activities before going offline. Reconnect to sync your reviews.'),
    ]));
}
