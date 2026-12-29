import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/api_client.dart';
import '../core/app_support.dart';
import '../widgets/native_ui.dart';
import '../widgets/glass_components.dart';

/// The live ledger is fetched independently of the dashboard's optional snapshot.
class WalletHistoryPage extends StatefulWidget {
  const WalletHistoryPage({super.key,required this.api,required this.accountId,
    this.initial=const []});
  final ApiClient api;
  final String accountId;
  final List<Map<String,dynamic>> initial;
  @override State<WalletHistoryPage> createState()=>_WalletHistoryPageState();
}
class _WalletHistoryPageState extends State<WalletHistoryPage>{
  late List<Map<String,dynamic>> rows=List.of(widget.initial);
  late final int session=widget.api.sessionGeneration;
  String? cursor;
  String filter='All';
  bool loading=false,verified=false;
  Object? error;
  @override void initState(){super.initState();load();}
  bool get current=>mounted&&session==widget.api.sessionGeneration;
  Future<void> load({bool more=false})async{
    if(loading||!current||(more&&cursor==null))return;
    setState((){loading=true;error=null;});
    try{
      Map<String,dynamic> data;
      try{
        data=unpack(await widget.api.getJson('/wallet/history${more?'?before=${Uri.encodeQueryComponent(cursor!)}':''}'));
        if('${data['account_id']}'!=widget.accountId||data['items'] is! List)throw const ApiException('Wallet history could not be verified.');
      }on ApiException catch(e){
        if(more||!(e.statusCode==404||e.code=='NOT_AVAILABLE'))rethrow;
        final fallback=unpack(await widget.api.getJson('/wallet'));
        if(fallback['transactions'] is! List)throw const ApiException('Wallet history is unavailable. Please refresh.');
        data={'items':fallback['transactions'],'next_cursor':null};
      }
      if(!current)return;
      final recent=records(data['items']);
      final seen=<String>{};
      setState((){
        rows=[if(more)...rows,...recent].where((row)=>seen.add('${row['id']??row['reference']}')).toList();
        cursor=data['next_cursor']?.toString();
        verified=true;
      });
    }catch(e){if(current)setState(()=>error=e);}
    finally{if(mounted)setState(()=>loading=false);}
  }
  String type(Map row)=>'${row['type']??''}'.toLowerCase();
  @override Widget build(BuildContext context){
    final visible=rows.where((row)=>filter=='All'||(filter=='Credits'&&type(row)=='credit')||(filter=='Debits'&&type(row)=='debit')).toList();
    return NuPage(title:'Wallet history',actions:[IconButton(onPressed:loading?null:()=>load(),tooltip:'Refresh wallet history',icon:const Icon(Icons.refresh))],
      child:RefreshIndicator(onRefresh:()=>load(),child:ListView(
        physics:const AlwaysScrollableScrollPhysics(),padding:const EdgeInsets.all(16),children:[
        const NuTitle('Transactions',subtitle:'Credits and debits from your NOUN Update central wallet.'),
        if(loading)const LinearProgressIndicator(),
        if(error!=null)NuPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(rows.isEmpty?'Unable to load wallet history.':'Showing previously loaded records. Live history could not refresh.'),
          Text(studentMessage(error!)),
          TextButton.icon(onPressed:()=>load(),icon:const Icon(Icons.refresh),label:const Text('Try again')),
        ])),
        if(!verified&&error==null&&rows.isNotEmpty)const Text('Refreshing your latest transactions…'),
        Wrap(spacing:8,children:[for(final label in ['All','Credits','Debits'])ChoiceChip(label:Text(label),selected:filter==label,onSelected:(_)=>setState(()=>filter=label))]),
        if(verified&&visible.isEmpty&&!loading&&error==null)const NuPanel(child:Text('No transactions match this filter.')),
        for(final row in visible)GlassRow(icon:type(row)=='credit'?Icons.south_west_rounded:Icons.north_east_rounded,
          title:'${row['title']??'Wallet transaction'}',subtitle:'${row['created_at']??''}',compact:true,
          end:Text('${type(row)=='credit'?'+':type(row)=='debit'?'−':''}${naira(row['amount_kobo'])}',
            style:TextStyle(fontWeight:FontWeight.w800,color:type(row)=='credit'?Theme.of(context).colorScheme.primary:Theme.of(context).colorScheme.onSurface)),
          onTap:()=>pushNu(context,NuPage(title:'Transaction details',support:SupportContext(category:SupportCategory.wallet,origin:'wallet_transaction',transaction:row['reference']?.toString()),
            child:ListView(padding:const EdgeInsets.all(16),children:[
              GlassHero(title:naira(row['amount_kobo']),subtitle:'${row['title']??'Wallet transaction'}',icon:Icons.receipt_long_outlined),
              for(final entry in [('Reference','reference'),('Date','created_at'),('Type','type'),('Status','status'),('Service','service')])
                if(row[entry.$2]!=null)GlassRow(icon:Icons.info_outline,title:entry.$1,subtitle:'${row[entry.$2]}',compact:true),
              if(row['reference']!=null)TextButton.icon(onPressed:()async{
                await Clipboard.setData(ClipboardData(text:'${row['reference']}'));
                if(context.mounted)nuMessage(context,'Transaction reference copied.');
              },icon:const Icon(Icons.copy),label:const Text('Copy reference')),
            ])))),
        if(cursor!=null)OutlinedButton(onPressed:loading?null:()=>load(more:true),child:const Text('Load older transactions')),
      ])));
  }
}
