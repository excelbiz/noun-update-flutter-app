import 'dart:convert';
import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart';
import '../core/api_client.dart';
import '../core/app_config.dart';
import '../core/premium_service.dart';
import '../core/skin_theme.dart';
import '../core/green_glass.dart';
import '../widgets/native_ui.dart';
import '../widgets/glass_components.dart';
import 'profile_cosmetics.dart';

class PremiumPage extends StatefulWidget {
  const PremiumPage({super.key,required this.api,this.onSignIn,this.onWalletChanged});
  final ApiClient api;
  final Future<bool> Function()? onSignIn;
  final Future<void> Function()? onWalletChanged;
  @override State<PremiumPage> createState()=>_PremiumPageState();
}
class _PremiumPageState extends State<PremiumPage>{
  late Future<Map<String,dynamic>> config;
  bool purchasing=false;
  @override void initState(){super.initState();config=widget.api.getJson('/premium/config').then(unpack);}
  String _money(Map<String,dynamic> p)=>'${p['currency']} ${((p['price_minor'] as num)/100).toStringAsFixed(0)}';
  String _purchaseStorageKey(String account,String plan)=>'nu-premium-purchase-key-$account-$plan';
  Future<String> _purchaseKey(String account,String plan)async{
    final prefs=await SharedPreferences.getInstance();final storage=_purchaseStorageKey(account,plan);
    var key=prefs.getString(storage);
    if(key==null||key.isEmpty){key='premium-${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(0x7fffffff)}';await prefs.setString(storage,key);}
    return key;
  }
  Future<void> _clearPurchaseKey(String account,String plan)async=>(await SharedPreferences.getInstance()).remove(_purchaseStorageKey(account,plan));
  Future<void> _buy(Map<String,dynamic> plan)async{
    final premium=PremiumService.instance;
    if(purchasing)return;
    if(premium.accountId==null){
      final signIn=widget.onSignIn;
      if(signIn==null){nuMessage(context,'Sign in to purchase Premium.');return;}
      if(!await signIn()||!mounted)return;
    }
    final account=premium.accountId;
    if(account==null)return;
    final session=widget.api.sessionGeneration;
    final amount=_money(plan);
    final confirmed=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:Text('${plan['name']} Premium'),content:Text('Confirm $amount for ${plan['billing_period']}. The server will recheck the current plan price and your central wallet before any debit. Your free academic tools stay free.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(context,true),child:Text('Pay $amount'))],
    ));
    if(confirmed!=true||!mounted||session!=widget.api.sessionGeneration)return;
    setState(()=>purchasing=true);
    final planId='${plan['id']}';
    try{
      final key=await _purchaseKey(account,planId);
      final result=unpack(await widget.api.postJson('/premium/purchase',{
        'plan_id':planId,'expected_price_minor':(plan['price_minor'] as num).toInt(),'expected_currency':'${plan['currency']}',
      },idempotencyKey:key));
      await _clearPurchaseKey(account,planId);
      await premium.refresh(widget.api,account);
      await widget.onWalletChanged?.call();
      if(!mounted)return;
      final expires=DateTime.tryParse('${result['expires_at']}');
      final expiry=expires==null?'': ' Access now runs until ${expires.toLocal().day}/${expires.toLocal().month}/${expires.toLocal().year}.';
      nuMessage(context,'Premium activated successfully.$expiry');
      setState(()=>config=widget.api.getJson('/premium/config').then(unpack));
    }on ApiException catch(e){
      const definitelyNoDebit={'INVALID_PLAN','INVALID_PRICE','INVALID_REQUEST_KEY','PREMIUM_DISABLED','PLAN_UNAVAILABLE','PRICE_CHANGED','RENEWALS_DISABLED','SUBSCRIPTIONS_DISABLED','WALLET_UNAVAILABLE','PREMIUM_WALLET_SETUP','INSUFFICIENT_BALANCE','WALLET_LINK_REQUIRED'};
      if(definitelyNoDebit.contains(e.code))await _clearPurchaseKey(account,planId);
      if(e.code=='PRICE_CHANGED'&&mounted)setState(()=>config=widget.api.getJson('/premium/config').then(unpack));
      if(mounted)nuMessage(context,e.message);
    }catch(e){if(mounted)nuMessage(context,'The Premium purchase could not be confirmed. Use “Check Premium access” before trying a different payment.');}
    finally{if(mounted)setState(()=>purchasing=false);}
  }
  @override Widget build(BuildContext context)=>NuPage(title:'NOUN Update Premium',child:ListView(padding:const EdgeInsets.all(20),children:[
    const ServiceHero(title:'Make it yours.\nUnderstand your progress.',subtitle:'Your academic essentials stay free.',icon:Icons.workspace_premium_outlined),
    const SizedBox(height:8),OutlinedButton.icon(onPressed:()=>pushNu(context,ProfileCosmeticsPage(api:widget.api)),icon:const Icon(Icons.account_circle_outlined),label:const Text('Preview Premium profile styles')),
    FutureBuilder<Map<String,dynamic>>(future:config,builder:(context,s){
      if(s.hasError)return AsyncError('Premium plans are not available right now. No payment has been started.',()=>setState(()=>config=widget.api.getJson('/premium/config').then(unpack)));
      if(!s.hasData)return const Center(child:CircularProgressIndicator());
      final c=s.data!;
      if(c['premium_enabled']!=true)return const NuPanel(child:Text('Premium is currently unavailable. Your study tools remain available.'));
      final features=Map<String,dynamic>.from(c['premium_features'] as Map? ?? {});
      const labels={'ad_free':'Completely ad-free','premium_skins':'10 Premium skins','mock_analytics':'Advanced Mock analytics','pop_analytics':'Advanced POP analytics','reports':'Downloadable analytics reports','custom_icons':'Custom app icons','profile_frames':'Premium profile styles','seasonal_skins':'Seasonal skins','milestone_celebrations':'Enhanced milestone celebrations'};
      final premium=PremiumService.instance;
      final checkoutReady=c['wallet_checkout_ready']!=false;
      final saleOpen=premium.isPremium?c['renewals_enabled']==true:c['new_subscriptions_enabled']==true;
      return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        const NuTitle('Your Premium experience'),for(final entry in labels.entries)if(features[entry.key]==true&&(GreenGlass.of(context)==null||!['premium_skins','seasonal_skins','custom_icons'].contains(entry.key)))ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.check_circle_outline),title:Text(entry.value)),
        if (AppConfig.playStoreEdition)
          NuPanel(child: Text(premium.isPremium
              ? 'Your existing Premium membership is active.'
              : 'Sign in to check whether Premium is active on your account.')),
        if (!AppConfig.playStoreEdition)...[
        const NuTitle('Choose your plan'),for(final p in records(c['plans']))NuPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          if(p['badge']!=null)Chip(label:Text('${p['badge']}')),Text('${p['name']}',style:Theme.of(context).textTheme.titleLarge),
          if(p['promotion_active']==true)Text('${p['currency']} ${((p['regular_price_minor'] as num)/100).toStringAsFixed(0)}',style:const TextStyle(decoration:TextDecoration.lineThrough)),
          Text('${p['currency']} ${((p['price_minor'] as num)/100).toStringAsFixed(0)} / ${p['billing_period']}',style:const TextStyle(fontSize:26,fontWeight:FontWeight.w800)),
          if(p['promotion_active']==true&&p['promotion_text']!=null)Text('${p['promotion_text']}'),const SizedBox(height:12),
          FilledButton.icon(onPressed:saleOpen&&checkoutReady&&!purchasing?()=>_buy(p):null,icon:const Icon(Icons.account_balance_wallet_outlined),label:Text(premium.isPremium?'Extend with central wallet':'Buy with central wallet')),
        ])),
        if(!saleOpen)NuPanel(child:Text(premium.isPremium?'Premium renewals are currently closed.':'Premium subscriptions are currently closed.'))
        else if(!checkoutReady)const NuPanel(child:Text('Premium checkout could not connect to the Central Wallet.')),
        const NuPanel(child:Text('Premium payments use your existing NOUN Update central wallet. The server rechecks the live price, entitlement and wallet balance before any debit.')),
        ],
      ]);
    }),
    TextButton.icon(onPressed:purchasing?null:()async{final p=PremiumService.instance;final id=p.accountId;if(id==null){nuMessage(context,'Sign in to check your Premium access.');return;}await p.refresh(widget.api,id);if(context.mounted){setState((){});nuMessage(context,p.isPremium?'Your Premium access is active.':p.error??'No active Premium access was returned. If you already paid, contact support with your payment reference. Do not pay again.');}},icon:const Icon(Icons.sync),label:const Text('Check Premium access')),
  ]));
}

class BirthdaySettings extends StatefulWidget {
  const BirthdaySettings({super.key,required this.api});final ApiClient api;
  @override State<BirthdaySettings> createState()=>_BirthdaySettingsState();
}
class _BirthdaySettingsState extends State<BirthdaySettings>{
  int? month,day;bool enabled=true,saving=false;
  static const months=['January','February','March','April','May','June','July','August','September','October','November','December'];
  @override void initState(){super.initState();final b=PremiumService.instance.birthday;month=b['month'] as int?;day=b['day'] as int?;enabled=b['celebration_enabled']!=false;}
  Future<void> save({bool remove=false})async{
    if(!remove&&(month==null||day==null)){nuMessage(context,'Choose your birthday month and day.');return;}
    setState(()=>saving=true);
    try{await PremiumService.instance.save(widget.api,{'birthday':{'month':remove?null:month,'day':remove?null:day,'celebration_enabled':enabled}});if(mounted)Navigator.pop(context);}
    catch(e){if(mounted)nuMessage(context,e);}finally{if(mounted)setState(()=>saving=false);}
  }
  @override Widget build(BuildContext context)=>NuPage(title:'Your birthday',child:ListView(padding:const EdgeInsets.all(20),children:[
    const ServiceHero(title:'Let’s celebrate you',subtitle:'Birthday celebrations are free for everyone.',icon:Icons.cake_outlined),
    const SizedBox(height:16),const Text('We only use your birthday month and day to celebrate with you in NOUN Update. We do not need your birth year.'),const SizedBox(height:20),
    DropdownButtonFormField<int>(initialValue:month,decoration:const InputDecoration(labelText:'Month'),items:[for(int i=1;i<=12;i++)DropdownMenuItem(value:i,child:Text(months[i-1]))],onChanged:saving?null:(v)=>setState((){month=v;if(day!=null&&day!>DateTime(2000,v!+1,0).day)day=null;})),
    const SizedBox(height:14),DropdownButtonFormField<int>(key:ValueKey('$month-$day'),initialValue:day,decoration:const InputDecoration(labelText:'Day'),items:[for(int i=1;i<=(month==null?31:DateTime(2000,month!+1,0).day);i++)DropdownMenuItem(value:i,child:Text('$i'))],onChanged:saving?null:(v)=>setState(()=>day=v)),
    Material(color:Colors.transparent,child:SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Celebrate my birthday'),value:enabled,onChanged:saving?null:(v)=>setState(()=>enabled=v))),
    FilledButton(onPressed:saving?null:save,child:Text(saving?'Saving…':'Save birthday')),
    TextButton(onPressed:saving?null:()=>save(remove:true),child:const Text('Remove birthday')),
  ]));
}
class BirthdayBanner extends StatefulWidget {
  const BirthdayBanner({super.key,required this.name});final String name;
  @override State<BirthdayBanner> createState()=>_BirthdayBannerState();
}
class _BirthdayBannerState extends State<BirthdayBanner> with WidgetsBindingObserver {
  String? dismissed;Timer? clock;
  @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);clock=Timer.periodic(const Duration(minutes:1),(_){if(mounted)setState((){});});}
  @override void didChangeAppLifecycleState(AppLifecycleState state){if(state==AppLifecycleState.resumed&&mounted)setState((){});}
  @override void dispose(){clock?.cancel();WidgetsBinding.instance.removeObserver(this);super.dispose();}
  @override Widget build(BuildContext context)=>ListenableBuilder(listenable:PremiumService.instance,builder:(context,_){
    final today=DateTime.now();final key='${PremiumService.instance.accountId}-${today.year}-${today.month}-${today.day}';
    if(!PremiumService.instance.isBirthday(today)||dismissed==key)return const SizedBox.shrink();
    final first=widget.name.trim().split(RegExp(r'\s+')).first;
    return NuPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[const Icon(Icons.cake_outlined),const Spacer(),IconButton(tooltip:'Dismiss birthday greeting',onPressed:()=>setState(()=>dismissed=key),icon:const Icon(Icons.close))]),
      Text('Happy Birthday, $first!',style:Theme.of(context).textTheme.headlineMedium),const SizedBox(height:8),const Text('Another year of learning, growth and possibilities. NOUN Update is celebrating you today.'),
      TextButton.icon(onPressed:()=>pushNu(context,BrandedShareCard(title:'Happy Birthday, $first!',message:'May this new chapter bring you growth, knowledge and achievements worth celebrating.',author:'NOUN Update')),icon:const Icon(Icons.share_outlined),label:const Text('Share Birthday Card')),
    ]));
  });
}

class MotivationCard extends StatefulWidget {
  const MotivationCard({super.key,required this.api,this.preview=false,this.dashboard=false,this.refreshRevision=0});
  final ApiClient api;
  final bool preview,dashboard;
  final int refreshRevision;
  @override State<MotivationCard> createState()=>_MotivationCardState();
}
class _MotivationCardState extends State<MotivationCard> with WidgetsBindingObserver {
  Timer? clock;String? loadedDay;
  Map<String,dynamic>? quote;bool offline=false,saving=false,loading=false,loadFailed=false;
  int _request=0;
  String get today=>DateTime.now().toUtc().add(const Duration(hours:1)).toIso8601String().substring(0,10);
  @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);load();clock=Timer.periodic(const Duration(minutes:1),(_){if(loadedDay!=today)load();});}
  @override void didUpdateWidget(covariant MotivationCard oldWidget){
    super.didUpdateWidget(oldWidget);
    if(widget.refreshRevision!=oldWidget.refreshRevision)load();
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){if(state==AppLifecycleState.resumed&&loadedDay!=today)load();}
  @override void dispose(){clock?.cancel();WidgetsBinding.instance.removeObserver(this);super.dispose();}
  Future<void> load()async{
    final request=++_request;
    loadedDay=today;
    if(mounted)setState((){if(quote?['date']!=today)quote=null;offline=false;loading=true;loadFailed=false;});
    SharedPreferences? prefs;
    try{
      if(!widget.preview){
        try{prefs=await SharedPreferences.getInstance();}catch(_){/* The quote can still load without device storage. */}
      }
      final r=unpack(await widget.api.getJson('/motivation/today'));
      final q=r['quote']==null?null:Map<String,dynamic>.from(r['quote'] as Map);
      if(!mounted||request!=_request)return;
      setState(()=>quote=q);
      if(prefs!=null){
        try{
          if(q==null){await prefs.remove('nu-daily-motivation');}
          else{await prefs.setString('nu-daily-motivation',jsonEncode(q));}
        }catch(_){/* Keep the quote available for this session. */}
      }
    }catch(_){
      if(!mounted||request!=_request||widget.preview)return;
      try{
        final q=jsonDecode(prefs?.getString('nu-daily-motivation')??'null');
        if(q is Map&&q['date']==today){
          setState((){quote=Map<String,dynamic>.from(q);offline=true;});
          return;
        }
      }catch(_){/* Discard damaged cache. */}
      setState((){loadFailed=true;offline=quote!=null;});
    }finally{
      if(mounted&&request==_request)setState(()=>loading=false);
    }
  }
  void shareQuote(Map<String,dynamic> q)=>pushNu(context,BrandedShareCard(title:'Today’s motivation',message:'${q['quote']}',author:'${q['author']}'));
  Future<void> saveQuote(Map<String,dynamic> q)async{
    if(PremiumService.instance.accountId==null){nuMessage(context,'Sign in to save your favourite quotes.');return;}
    setState(()=>saving=true);
    try{await widget.api.postJson('/motivation/saved',{'quote_id':int.parse('${q['id']}'),'saved':true});if(mounted)nuMessage(context,'Added to Saved Motivation.');}
    catch(e){if(mounted)nuMessage(context,e);}
    finally{if(mounted)setState(()=>saving=false);}
  }
  Widget _dashboardQuote(Map<String,dynamic>? q){
    final theme=Theme.of(context);
    return GlassSurface(
      padding:const EdgeInsets.fromLTRB(12,8,8,12),
      radius:14,
      child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[
          Icon(Icons.format_quote_rounded,color:theme.colorScheme.primary,size:22),
          const SizedBox(width:6),
          Expanded(child:Text('Quote of the Day',style:theme.textTheme.titleMedium)),
          if(q!=null)PopupMenuButton<String>(
            tooltip:'Quote actions',
            onSelected:(action){if(action=='share'){shareQuote(q);}else if(!saving){saveQuote(q);}},
            itemBuilder:(_)=>[
              const PopupMenuItem(value:'share',child:Text('Share Quote')),
              PopupMenuItem(value:'save',enabled:!saving,child:const Text('Save Quote')),
            ],
          ),
        ]),
        if(q!=null)...[
          const SizedBox(height:3),
          Text('“${q['quote']}”',style:theme.textTheme.bodyLarge?.copyWith(fontFamily:'NUReading',height:1.35)),
          const SizedBox(height:5),
          Text('${q['author']}',style:theme.textTheme.labelMedium?.copyWith(color:theme.colorScheme.primary)),
          if(offline)const Text('Saved for today · Offline',style:TextStyle(fontSize:11)),
        ]else if(loading)
          const LinearProgressIndicator(minHeight:2)
        else if(loadFailed)
          Row(children:[const Expanded(child:Text('Today’s quote could not load.')),
            TextButton(onPressed:load,child:const Text('Retry'))])
        else
          const Padding(padding:EdgeInsets.only(top:4),child:Text('No quote published for today.')),
      ]),
    );
  }
  @override Widget build(BuildContext context){
    final q=quote?['date']==today?quote:null;
    if(widget.dashboard)return _dashboardQuote(q);
    if(q==null)return const SizedBox.shrink();
    final editorial=SkinTokens.of(context).skin==AppSkin.elegantEditorial;
    if(SkinTokens.of(context).skin==AppSkin.boldPremium)return SkinQuotePanel(child:Column(children:[
      Text('“${q['quote']}”',textAlign:TextAlign.center,style:const TextStyle(fontFamily:'NUReading',fontSize:17,fontStyle:FontStyle.italic,height:1.25,fontWeight:FontWeight.w600)),
      const SizedBox(height:7),Row(mainAxisAlignment:MainAxisAlignment.center,children:[
        Flexible(child:Text('— ${q['author']}',textAlign:TextAlign.center,style:const TextStyle(fontFamily:'NUSans',fontSize:11))),
        const SizedBox(width:5),SizedBox(width:28,height:28,child:PopupMenuButton<String>(tooltip:'Quote actions',padding:EdgeInsets.zero,iconSize:17,
          onSelected:(action){if(action=='share'){shareQuote(q);}else if(!saving){saveQuote(q);}},
          itemBuilder:(_)=>[const PopupMenuItem(value:'share',child:Text('Share Quote')),PopupMenuItem(value:'save',enabled:!saving,child:Text(saving?'Saving…':'Save Quote'))],
        )),
      ]),if(offline)const Text('Saved for today · Offline',style:TextStyle(fontSize:11)),
    ]));
    return SkinQuotePanel(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      if(!editorial)...[Text('TODAY’S MOTIVATION',style:TextStyle(color:Theme.of(context).colorScheme.primary,fontSize:11,fontWeight:FontWeight.w800,letterSpacing:1.5)),const SizedBox(height:12)],
      Text(editorial?'${q['quote']}':'“${q['quote']}”',style:TextStyle(fontFamily:editorial?'NUSans':null,fontSize:editorial?14:21,height:editorial?1.25:1.4,fontWeight:editorial?FontWeight.w400:FontWeight.w700)),const SizedBox(height:10),
      if(editorial) Row(children:[
        Expanded(child:Text('— ${q['author']}',textAlign:TextAlign.right,style:const TextStyle(fontFamily:'NUSans',fontSize:11))),
        PopupMenuButton<String>(tooltip:'Quote actions',padding:EdgeInsets.zero,iconSize:18,constraints:const BoxConstraints(minWidth:180),
          onSelected:(action){if(action=='share'){shareQuote(q);}else if(!saving){saveQuote(q);}},
          itemBuilder:(_)=>[const PopupMenuItem(value:'share',child:Text('Share Quote')),PopupMenuItem(value:'save',enabled:!saving,child:Text(saving?'Saving…':'Save Quote'))],
        ),
      ]) else Text('— ${q['author']}'),
      if(offline)const Text('Saved for today · Offline',style:TextStyle(fontSize:11)),
      if(!editorial) Wrap(spacing:8,children:[
        TextButton.icon(onPressed:()=>shareQuote(q),icon:const Icon(Icons.share_outlined),label:const Text('Share Quote')),
        TextButton.icon(onPressed:saving?null:()=>saveQuote(q),icon:const Icon(Icons.favorite_border),label:const Text('Save Quote')),
      ]),
    ]));
  }
}
class SavedMotivation extends StatefulWidget {
  const SavedMotivation({super.key,required this.api});final ApiClient api;
  @override State<SavedMotivation> createState()=>_SavedMotivationState();
}
class _SavedMotivationState extends State<SavedMotivation>{
  late Future<Map<String,dynamic>> data;
  @override void initState(){super.initState();data=widget.api.getJson('/motivation/saved').then(unpack);}
  @override Widget build(BuildContext context)=>NuPage(title:'Saved Motivation',child:FutureBuilder<Map<String,dynamic>>(future:data,builder:(context,s){
    if(s.hasError)return AsyncError('Sign in and reconnect to load your saved quotes.',()=>setState(()=>data=widget.api.getJson('/motivation/saved').then(unpack)));
    if(!s.hasData)return const Center(child:CircularProgressIndicator());final rows=records(s.data!['items']);
    return ListView(padding:const EdgeInsets.all(20),children:[if(rows.isEmpty)const NuPanel(child:Text('Quotes you save will appear here.')),
    for(final q in rows)NuPanel(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('“${q['quote']}”',style:const TextStyle(fontSize:20)),Text('— ${q['author']}'),Wrap(children:[TextButton(onPressed:()=>pushNu(context,BrandedShareCard(title:'A little motivation',message:'${q['quote']}',author:'${q['author']}')),child:const Text('Share Quote')),TextButton(onPressed:()async{try{await widget.api.postJson('/motivation/saved',{'quote_id':int.parse('${q['id']}'),'saved':false});if(mounted)setState(()=>data=widget.api.getJson('/motivation/saved').then(unpack));}catch(e){if(context.mounted)nuMessage(context,e);}},child:const Text('Remove'))])]))]);
  }));
}

/// Captures only the branded card, never personal account details or screen controls.
class BrandedShareCard extends StatefulWidget {
  const BrandedShareCard({super.key,required this.title,required this.message,required this.author});
  final String title,message,author;
  @override State<BrandedShareCard> createState()=>_BrandedShareCardState();
}
class _BrandedShareCardState extends State<BrandedShareCard> {
  final captureKey = GlobalKey();
  final shareKey = GlobalKey();
  bool busy = false;

  Future<void> share() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await precacheImage(const AssetImage('assets/images/noun_update_logo.png'), context);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final boundary = captureKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      final anchor = shareKey.currentContext?.findRenderObject() as RenderBox?;
      if (boundary == null || anchor == null) return;
      final image = await boundary.toImage(pixelRatio: min(3.0, 1080.0 / boundary.size.width));
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (!mounted || bytes == null) return;
      await SharePlus.instance.share(ShareParams(
        files: [XFile.fromData(bytes.buffer.asUint8List(), mimeType: 'image/png')],
        fileNameOverrides: ['noun-update-card.png'],
        sharePositionOrigin: anchor.localToGlobal(Offset.zero) & anchor.size,
      ));
    } catch (_) {
      if (mounted) nuMessage(context, 'The sharing menu could not open. Please try again.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return NuPage(title: 'Share your card', child: ListView(
      padding: const EdgeInsets.fromLTRB(15, 12, 15, 22),
      children: [
        Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 460),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(3, 0, 3, 8),
              child: Text('CARD PREVIEW', style: theme.textTheme.labelSmall?.copyWith(
                letterSpacing: 1.5, fontWeight: FontWeight.w800, color: theme.colorScheme.primary,
              )),
            ),
            DecoratedBox(
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(26), boxShadow: [
                BoxShadow(color: Colors.black.withValues(alpha: .18),
                  blurRadius: 21, offset: const Offset(0, 9)),
              ]),
              child: RepaintBoundary(key: captureKey, child: QuoteShareArtwork(
                title: widget.title, message: widget.message, author: widget.author,
              )),
            ),
            const SizedBox(height: 18),
            GlassAction(key: shareKey, label: busy ? 'Preparing your card…' : 'Share your card',
              onPressed: busy ? null : share, icon: Icons.ios_share_rounded),
            const SizedBox(height: 8),
            Text('Share the image through your phone’s sharing menu.', textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ]),
        )),
      ],
    ));
  }
}

class QuoteShareArtwork extends StatelessWidget {
  const QuoteShareArtwork({super.key,required this.title,required this.message,required this.author});
  final String title, message, author;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const cream = Color(0xfff3f9ee);
    const gold = Color(0xffeccc78);
    final pill = theme.textTheme.labelSmall?.copyWith(
      color: gold, fontWeight: FontWeight.w800, letterSpacing: 1.2, fontSize: 10,
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: DecoratedBox(
        decoration: const BoxDecoration(gradient: LinearGradient(
          colors: [Color(0xff116446),Color(0xff063e2b),Color(0xff031f17)],
          begin: Alignment.topLeft, end: Alignment.bottomRight,
        )),
        child: Stack(children: [
          const Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _CardGoldLine()))),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 21, 22, 21),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  width: 46, height: 46, padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: .84), borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: gold.withValues(alpha: .65)),
                  ),
                  child: const BrandLogo(size: 36),
                ),
                const SizedBox(width: 11),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('NOUN UPDATE', style: theme.textTheme.labelLarge?.copyWith(
                    color: cream, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
                  const SizedBox(height: 2),
                  Text('THE STUDENT EDITION', style: pill),
                ])),
              ]),
              const SizedBox(height: 28),
              Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: gold.withValues(alpha: .12), borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: gold.withValues(alpha: .27)),
                ),
                child: Text(title.toUpperCase(), style: pill),
              ),
              const SizedBox(height: 13),
              const Icon(Icons.format_quote_rounded, size: 35, color: gold),
              const SizedBox(height: 4),
              Text(message, style: const TextStyle(
                fontFamily: 'NUReading', fontSize: 28, height: 1.24, fontWeight: FontWeight.w600, color: cream,
              )),
              if (author.trim().isNotEmpty) ...[
                const SizedBox(height: 15),
                Text('— $author', style: theme.textTheme.bodySmall?.copyWith(
                  color: gold, fontWeight: FontWeight.w700, height: 1.3)),
              ],
              const SizedBox(height: 43),
              const Divider(color: Color(0x55eccc78), height: 1),
              const SizedBox(height: 11),
              Text('STUDY  ·  PREPARE  ·  SUCCEED', style: pill),
              const SizedBox(height: 4),
              Text('nounupdate.com', style: theme.textTheme.bodySmall?.copyWith(color: cream, fontWeight: FontWeight.w700)),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _CardGoldLine extends CustomPainter {
  const _CardGoldLine();

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    final w = size.width, h = size.height;
    final haze = Paint()..shader = const RadialGradient(
      center: Alignment(1, -.85), radius: 1.1,
      colors: [Color(0x48ffe3a2), Color(0x00ffe3a2)],
    ).createShader(box);
    canvas.drawRect(box, haze);
    final ribbon = Path()..moveTo(0, h - 48)
      ..cubicTo(w * .28, h - 90, w * .61, h - 44, w, h - 118)
      ..lineTo(w, h - 108)
      ..cubicTo(w * .61, h - 39, w * .27, h - 83, 0, h - 43)
      ..close();
    canvas.drawPath(ribbon, Paint()..shader = const LinearGradient(colors: [
      Color(0x46ae792a), Color(0xb6edcc75), Color(0x62977236), Color(0xe8f6d88b),
    ], stops: [0,.32,.57,1]).createShader(box));
    final border = RRect.fromRectAndRadius(box.deflate(.5), const Radius.circular(26));
    canvas.drawRRect(border, Paint()..color = const Color(0x67eccc78)
      ..style = PaintingStyle.stroke..strokeWidth = 1);
  }

  @override
  bool shouldRepaint(covariant _CardGoldLine oldDelegate) => false;
}
