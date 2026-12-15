import 'package:flutter/material.dart';
import '../core/appearance.dart';
import '../core/ad_policy.dart';
import '../core/api_client.dart';
import '../widgets/native_ui.dart';
import '../widgets/glass_components.dart';
import 'study_connections.dart';

class AppearanceSettings extends StatefulWidget {
  const AppearanceSettings({super.key,required this.api});
  final ApiClient api;
  @override State<AppearanceSettings> createState()=>_AppearanceSettingsState();
}
class _AppearanceSettingsState extends State<AppearanceSettings> {
  bool saving=false,checking=false;
  String? connection;
  Future<void> save({ThemeMode? mode,String? font,String? accent,bool? automatic,String? textSize,bool? dataSaver}) async {
    if(saving)return;setState(()=>saving=true);
    try{await Appearance.instance.change(mode:mode,font:font,accent:accent,automatic:automatic,textSize:textSize,dataSaver:dataSaver,api:widget.api);if(mounted&&Appearance.instance.accountSyncPending)nuMessage(context,'Saved on this device. Your account preference will sync when you reconnect.');}
    catch(_){if(mounted)nuMessage(context,Appearance.instance.accountSyncPending?'Saved on this device. Your account preference will sync when you reconnect.':'Your preference could not be saved. Please try again.');}
    finally{if(mounted)setState(()=>saving=false);}
  }
  Future<void> check() async {
    setState((){checking=true;connection=null;});
    try{final result=unpack(await widget.api.getJson('/health'));if(mounted)setState(()=>connection=result['status']=='ok'?'Connected to NOUN Update. Website data is available.':'The service is not ready. Please try again later.');}
    catch(_){if(mounted)setState(()=>connection='Unable to connect to NOUN Update. Check your internet connection and try again.');}
    finally{if(mounted)setState(()=>checking=false);}
  }
  @override Widget build(BuildContext context)=>ListenableBuilder(listenable:Appearance.instance,builder:(context,_){final a=Appearance.instance;return NuPage(title:'Settings',child:ListView(padding:const EdgeInsets.all(18),children:[
    const ServiceHero(title:'Make it yours',subtitle:'Choose a comfortable reading style and appearance.',icon:Icons.tune_rounded),
    NuTitle('Appearance',subtitle:a.accountSyncPending?'Saved locally · account sync pending':'Saved on this device and restored from your account when signed in.'),
    NuPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('Display mode',style:TextStyle(fontWeight:FontWeight.w700)),const SizedBox(height:8),Wrap(spacing:8,runSpacing:4,children:[ChoiceChip(key:const ValueKey('mode-auto'),label:const Text('Auto'),selected:a.automatic,onSelected:saving?null:(_)=>save(automatic:true)),for(final m in [ThemeMode.light,ThemeMode.dark,ThemeMode.system])ChoiceChip(key:ValueKey('mode-${m.name}'),label:Text(switch(m){ThemeMode.system=>'System',ThemeMode.light=>'Light',ThemeMode.dark=>'Dark'}),selected:!a.automatic&&a.mode==m,onSelected:saving?null:(_)=>save(mode:m))])])),
    const Padding(padding:EdgeInsets.symmetric(vertical:8),child:Text('Auto uses light mode from 07:00 to 18:59 and dark mode from 19:00 to 06:59, using your device’s local time.')),
    NuPanel(child:SwitchListTile(contentPadding:EdgeInsets.zero,
      title:const Text('Transparent bottom menu',style:TextStyle(fontWeight:FontWeight.w700)),
      subtitle:const Text('Let content scroll behind the tinted glass dock. Your menu colours stay the same.'),
      value:a.transparentDock,onChanged:saving?null:(value)async{
        setState(()=>saving=true);
        try{await a.setTransparentDock(value);}
        catch(_){if(mounted)nuMessage(context,'The bottom menu preference could not be saved.');}
        finally{if(mounted)setState(()=>saving=false);}
      })),
    NuPanel(child:SwitchListTile(
      contentPadding:EdgeInsets.zero,
      title:const Text('First-use introductions',style:TextStyle(fontWeight:FontWeight.w700)),
      subtitle:const Text('Show a brief walkthrough the first time you open each feature.'),
      value:a.guidedHelp,onChanged:saving?null:(value)async{
        setState(()=>saving=true);
        try{await a.setGuidedHelp(value);}
        catch(_){if(mounted)nuMessage(context,'Your introduction preference could not be saved.');}
        finally{if(mounted)setState(()=>saving=false);}
      })),
    NuPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('Text size',style:TextStyle(fontWeight:FontWeight.w700)),const SizedBox(height:8),Wrap(spacing:8,children:[for(final size in Appearance.textSizes.keys)ChoiceChip(label:Text(size),selected:a.textSize==size,onSelected:saving?null:(_)=>save(textSize:size))])])),
    NuPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('Reading font',style:TextStyle(fontWeight:FontWeight.w700)),for(final entry in Appearance.fonts.entries)ListTile(contentPadding:EdgeInsets.zero,title:Text(entry.key,style:TextStyle(fontFamily:entry.value.isEmpty?null:entry.value)),subtitle:Text('Clear ideas. Confident learning.',style:TextStyle(fontFamily:entry.value.isEmpty?null:entry.value,fontSize:12)),trailing:Icon(a.font==entry.key?Icons.radio_button_checked:Icons.radio_button_off,color:Theme.of(context).colorScheme.primary),onTap:saving?null:()=>save(font:entry.key))])),
    NuPanel(child:SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Data saver',style:TextStyle(fontWeight:FontWeight.w700)),subtitle:const Text('Remember that you prefer lighter network usage on mobile data. Resource screens can use this preference as native/offline support expands.'),value:a.dataSaver,onChanged:saving?null:(v)=>save(dataSaver:v))),
    TextButton(onPressed:saving?null:()async{
      try{await a.setTransparentDock(false);}catch(_){if(mounted)nuMessage(context,'The bottom menu preference could not be reset.');}
      if(mounted)await save(automatic:true,textSize:'Default',mode:ThemeMode.system,font:'Modern sans',accent:'Emerald',dataSaver:false);
    },child:const Text('Restore default appearance')),
    const NuTitle('Connection'),
    GlassRow(icon:Icons.network_check_rounded,title:'Study connections',
      subtitle:'Check study resources and checkout without making a purchase',
      onTap:()=>pushNu(context,StudyConnections(api:widget.api))),
    ListenableBuilder(listenable:AdPolicy.instance,builder:(context,_) {
      if(!AdPolicy.instance.privacyOptionsAvailable)return const SizedBox.shrink();
      return GlassRow(icon:Icons.privacy_tip_outlined,title:'Advertising privacy choices',onTap:()async{
        try{await AdPolicy.instance.privacyChoices();}
        catch(_){if(context.mounted)nuMessage(context,'Advertising privacy choices could not open.');}
      });
    }),
NuPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('Website updates, course resources and account details are securely loaded from NOUN Update.'),const SizedBox(height:12),OutlinedButton.icon(onPressed:checking?null:check,icon:const Icon(Icons.sync_rounded),label:Text(checking?'Checking…':'Check connection')),if(connection!=null)Padding(padding:const EdgeInsets.only(top:10),child:Text(connection!,semanticsLabel:connection))])),
  ]));});
}

