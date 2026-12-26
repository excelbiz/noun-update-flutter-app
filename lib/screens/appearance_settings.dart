import 'storage_data.dart';
import 'package:flutter/material.dart';
import '../core/appearance.dart';
import '../core/ad_policy.dart';
import '../core/api_client.dart';
import '../core/personal_style.dart';
import '../core/premium_service.dart';
import '../widgets/feature_guidance.dart';
import 'style_customizer.dart';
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
  Future<void> _display(DisplayPreference value) async {
    try { await Appearance.instance.change(display:value,api:widget.api); }
    on AppearanceSyncException { if(mounted)nuMessage(context,'Display preference saved on this device.'); }
    catch (_) { if(mounted)nuMessage(context,'The display preference could not be saved.'); }
  }
  Future<void> _time({required bool start}) async {
    final a=Appearance.instance;
    final minute=start?a.darkStart:a.darkEnd;
    final value=await showTimePicker(context:context,initialTime:TimeOfDay(hour:minute~/60,minute:minute%60));
    if(!mounted||value==null)return;
    final selected=value.hour*60+value.minute;
    try{await a.change(startMinute:start?selected:null,endMinute:start?null:selected,api:widget.api);}
    catch(_){if(mounted)nuMessage(context,'Choose different times for dark and light mode.');}
  }
  Future<void> _effects({bool? motion,bool? haptic,bool? performance}) async {
    try{await Appearance.instance.setDeviceEffects(reduced:motion,haptics:haptic,performance:performance);}
    catch(_){if(mounted)nuMessage(context,'The device preference could not be saved.');}
  }
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable:Listenable.merge([Appearance.instance,PremiumService.instance]),
    builder:(context,_) {
      final a=Appearance.instance;
      String time(int value)=>TimeOfDay(hour:value~/60,minute:value%60).format(context);
      final style=a.glassStyle??GlassStyle.fromLegacy(PremiumService.instance.effectiveSkin);
      return NuPage(title:'App Settings',child:ListView(
        padding:const EdgeInsets.fromLTRB(16,12,16,24),
        children:[
          const NuTitle('Appearance and personalisation'),
          NuPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('Appearance mode',style:Theme.of(context).textTheme.titleSmall),
            const SizedBox(height:8),
            Wrap(spacing:6,runSpacing:5,children:[
              for(final display in DisplayPreference.values)
                ChoiceChip(key:ValueKey('mode-${display.name}'),label:Text(display.label),selected:a.displayPreference==display,
                    onSelected:saving?null:(_)=>_display(display)),
            ]),
            if(a.scheduled)...[
              ListTile(contentPadding:EdgeInsets.zero,title:const Text('Dark mode starts'),
                trailing:Text(time(a.darkStart)),onTap:()=>_time(start:true)),
              ListTile(contentPadding:EdgeInsets.zero,title:const Text('Light mode starts'),
                trailing:Text(time(a.darkEnd)),onTap:()=>_time(start:false)),
            ]else if(a.automatic)const Padding(padding:EdgeInsets.only(top:6),
                child:Text('Dark mode from 7:00 PM to 7:00 AM.',style:TextStyle(fontSize:13))),
          ])),
          GlassRow(icon:Icons.palette_outlined,title:'Premium styles',subtitle:style.label,
            onTap:()=>pushNu(context,StyleCustomizer(api:widget.api))),
          GlassRow(icon:Icons.account_circle_outlined,title:'Profile styles',
            subtitle:a.scholarStyle?.label??'Choose your cover and frame',
            onTap:()=>pushNu(context,StyleCustomizer(api:widget.api,profileOnly:true))),
          const SizedBox(height:8),
          NuPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('Text size',style:Theme.of(context).textTheme.titleSmall),
            const SizedBox(height:8),
            Wrap(spacing:6,children:[for(final size in Appearance.textSizes.keys)
              ChoiceChip(label:Text(size),selected:a.textSize==size,onSelected:saving?null:(_)=>save(textSize:size))]),
            const SizedBox(height:8),
            Text('Reading font',style:Theme.of(context).textTheme.titleSmall),
            const SizedBox(height:5),
            Wrap(spacing:6,runSpacing:4,children:[
              for(final font in Appearance.fonts.keys)ChoiceChip(label:Text(font),selected:a.font==font,
                onSelected:saving?null:(_)=>save(font:font)),
            ]),
          ])),
          SwitchListTile(title:const Text('Frosted bottom navigation'),value:a.transparentDock,
            onChanged:(value)async{try{await a.setTransparentDock(value);}catch(_){if(mounted)nuMessage(this.context,'The navigation preference could not be saved.');}}),
          SwitchListTile(title:const Text('Reduced motion'),value:a.reducedMotion,onChanged:(value)=>_effects(motion:value)),
          SwitchListTile(title:const Text('Haptic feedback'),value:a.hapticFeedback,onChanged:(value)=>_effects(haptic:value)),
          TextButton(onPressed:()async{
            try{
              await a.change(display:DisplayPreference.automatic,style:GlassStyle.classic,
                profileStyle:ScholarStyle.classic,textSize:'Default',font:'Modern sans',
                startMinute:1140,endMinute:420,api:widget.api);
              if(context.mounted)nuMessage(context,'Default appearance restored.');
            }catch(_){if(context.mounted)nuMessage(context,'Appearance could not be reset.');}
          },child:const Text('Restore default appearance')),
          const NuTitle('Performance and storage'),
          ListTile(leading:const Icon(Icons.storage_rounded),title:const Text('Storage & Data'),onTap:()=>pushNu(context,StorageDataPage(api:widget.api))),
          SwitchListTile(title:const Text('Data Saver'),subtitle:const Text('Reuse saved lists, load smaller reader pages, and load news images and status media on demand.'),
            value:a.dataSaver,onChanged:saving?null:(value)=>save(dataSaver:value)),
          TextButton.icon(
            onPressed: () async {
              await widget.api.clearPublicCache();
              if (context.mounted) nuMessage(context, 'Saved feeds and catalogue cache cleared.');
            },
            icon: const Icon(Icons.cleaning_services_outlined),
            label: const Text('Clear browsing cache'),
          ),
          SwitchListTile(title:const Text('Performance Mode'),subtitle:const Text('Reduce motion and background blur.'),
            value:a.performanceMode,onChanged:(value)=>_effects(performance:value)),
          const NuTitle('Help and support'),
          SwitchListTile(title:const Text('First-use introductions'),value:a.guidedHelp,
            onChanged:(value)async{try{await a.setGuidedHelp(value);}catch(_){if(mounted)nuMessage(this.context,'The introduction preference could not be saved.');}}),
          GlassRow(icon:Icons.restart_alt,title:'Reset first-use introductions',onTap:()async{
            try{await resetFeatureIntroductions();if(context.mounted)nuMessage(context,'First-use introductions have been reset.');}
            catch(_){if(context.mounted)nuMessage(context,'The introductions could not be reset.');}
          }),
          GlassRow(icon:Icons.network_check_rounded,title:'Study connections',
            subtitle:'Check study resources and checkout',onTap:()=>pushNu(context,StudyConnections(api:widget.api))),
          ListenableBuilder(listenable:AdPolicy.instance,builder:(context,_) {
            if(!AdPolicy.instance.privacyOptionsAvailable)return const SizedBox.shrink();
            return GlassRow(icon:Icons.privacy_tip_outlined,title:'Advertising privacy choices',onTap:()async{
              try{await AdPolicy.instance.privacyChoices();}
              catch(_){if(context.mounted)nuMessage(context,'Advertising privacy choices could not open.');}
            });
          }),
          TextButton.icon(onPressed:checking?null:check,icon:const Icon(Icons.sync_rounded),
            label:Text(checking?'Checking…':'Check connection')),
          if(connection!=null)Text(connection!),
        ],
      ));
    },
  );
}
