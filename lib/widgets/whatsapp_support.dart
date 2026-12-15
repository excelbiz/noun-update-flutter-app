import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api_client.dart';
import '../core/app_config.dart';
import '../core/app_support.dart';
import 'glass_components.dart';
import 'native_ui.dart';

final whatsAppSupportUri = Uri.https('wa.me', '/${AppConfig.supportWhatsAppNumber}');

class WhatsAppSupport extends StatelessWidget {
  const WhatsAppSupport({super.key, this.iconOnly = false, this.details});
  final bool iconOnly;
  final SupportContext? details;

  @override
  Widget build(BuildContext context) {
    void open() {
      final identity = SupportIdentity.of(context);
      pushNu(context, SupportCentre(api: identity?.api ?? ApiClient(), identity: identity, details: details));
    }
    if (iconOnly) {
      return IconButton(tooltip: 'WhatsApp support', icon: const Icon(Icons.support_agent_rounded), onPressed: open);
    }
    return ListTile(
      leading: const GlassLineIcon(Icons.chat_bubble_outline_rounded),
      title: const Text('WhatsApp support'),
      subtitle: const Text('Choose a topic and review your message'),
      trailing: const Icon(Icons.chevron_right),
      onTap: open,
    );
  }
}

class SupportCentre extends StatefulWidget {
  const SupportCentre({super.key, required this.api, this.identity, this.details});
  final ApiClient api;
  final SupportIdentity? identity;
  final SupportContext? details;
  @override
  State<SupportCentre> createState() => _SupportCentreState();
}

class _SupportCentreState extends State<SupportCentre> {
  late final _config = SupportConfiguration.load(widget.api);
  bool _opening = false;

  Future<void> _compose(SupportCategory category) async {
    if (_opening) return;
    _opening = true;
    try {
      final version = await SupportDraft.installedVersion();
      if (!mounted) return;
      final details = widget.details;
      final draft = SupportDraft(
        context: SupportContext(
          category:category, origin:details?.origin ?? details?.category.name ?? category.name,
          course:details?.course, transaction:details?.transaction, diagnostic:details?.diagnostic,
        ),
        name:widget.identity?.name, programme:widget.identity?.programme, level:widget.identity?.level,
        version:version, platform:SupportDraft.platformName,
      );
      await pushNu(context, _ComposeSupport(api:widget.api,config:_config,draft:draft));
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) => NuPage(
    title: 'Support Centre',
    child: ListView(
      padding: const EdgeInsets.fromLTRB(15, 12, 15, 25),
      children: [
        GlassHero(title:'NOUN Update Support',subtitle:'WhatsApp help for your account and studies',
          icon:Icons.support_agent_rounded),
        FutureBuilder(
          future:_config,
          builder:(context,snapshot) {
            final config=snapshot.data;
            if(config==null || (config.hours==null && config.reply==null))return const SizedBox(height:12);
            return Padding(padding:const EdgeInsets.symmetric(vertical:10),child:Wrap(
              spacing:12,runSpacing:5,children:[if(config.hours!=null)Text(config.hours!),if(config.reply!=null)Text(config.reply!)]));
          },
        ),
        GlassAction(label:'Contact WhatsApp Support',icon:Icons.chat_bubble_outline,
          onPressed:()=>_compose(widget.details?.category??SupportCategory.general)),
        const SizedBox(height:12),
        GlassRow(icon:Icons.help_outline,title:'Frequently asked questions',onTap:()=>pushNu(context,const _SupportFaq())),
        for(final category in SupportCategory.values)
          Padding(padding:const EdgeInsets.only(top:7),child:GlassRow(icon:_icon(category),
            title:category.label,compact:true,onTap:()=>_compose(category))),
      ],
    ),
  );

  IconData _icon(SupportCategory category) => switch(category) {
    SupportCategory.technical=>Icons.build_circle_outlined,
    SupportCategory.wallet=>Icons.account_balance_wallet_outlined,
    SupportCategory.materials=>Icons.menu_book_outlined,
    SupportCategory.summaries=>Icons.description_outlined,
    SupportCategory.papers=>Icons.library_books_outlined,
    SupportCategory.mock=>Icons.fact_check_outlined,
    SupportCategory.tma=>Icons.assignment_outlined,
    SupportCategory.account=>Icons.person_outline_rounded,
    SupportCategory.suggestions=>Icons.lightbulb_outline_rounded,
    SupportCategory.general=>Icons.support_agent_outlined,
  };
}

class _SupportFaq extends StatelessWidget {
  const _SupportFaq();

  @override
  Widget build(BuildContext context) => NuPage(
    title:'Frequently asked questions',
    child:ListView(padding:const EdgeInsets.all(16),children: [
      for(final faq in const [
        ('Where are my purchases?', 'Sign in with the same NOUN Update account used on the website. Find your purchased resources in your account.'),
        ('My wallet payment is pending', 'Open Wallet and check the pending payment. If you contact support, open the transaction details to include its reference.'),
        ('A purchased document will not open', 'Check your connection and retry from the purchased resources list. Use support in the reader to share the relevant document type.'),
        ('How do I change my theme?', 'Open App Settings, choose Premium styles or Profile styles, preview your selection and tap Apply style.'),
        ('How do I recover my account?', 'Use Forgot password on the sign-in screen with the email address registered to your NOUN Update account.'),
      ])
        NuPanel(padding:0,child:ExpansionTile(title:Text(faq.$1),
          children:[Padding(padding:const EdgeInsets.fromLTRB(16,0,16,16),child:Text(faq.$2))])),
    ]),
  );
}

class _ComposeSupport extends StatefulWidget {
  const _ComposeSupport({required this.api, required this.config, required this.draft});
  final ApiClient api;
  final Future<SupportConfiguration> config;
  final SupportDraft draft;
  @override
  State<_ComposeSupport> createState() => _ComposeSupportState();
}

class _ComposeSupportState extends State<_ComposeSupport> {
  final _description = TextEditingController();
  bool _includeProfile = true, _diagnostics = false;
  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => NuPage(
    title:widget.draft.context.category.label,
    child:ListView(
      padding:const EdgeInsets.all(16),
      children:[
        TextField(controller:_description, minLines:4,maxLines:7,maxLength:1200,
          textCapitalization:TextCapitalization.sentences,
          decoration:const InputDecoration(labelText:'Describe what happened',alignLabelWithHint:true)),
        SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Include student details'),
          subtitle:const Text('Name, programme and academic level if available'),
          value:_includeProfile,onChanged:(value)=>setState(()=>_includeProfile=value)),
        if(widget.draft.context.category==SupportCategory.technical || widget.draft.context.diagnostic!=null)
          SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Include diagnostic information'),
            subtitle:const Text('Share the service error code if one is available'),
            value:_diagnostics,onChanged:(value)=>setState(()=>_diagnostics=value)),
        const SizedBox(height:8),
        FilledButton(onPressed:(){
          FocusScope.of(context).unfocus();
          final message=widget.draft.compose(_description.text,
            includeProfile:_includeProfile,includeDiagnostics:_diagnostics);
          pushNu(context,_ReviewSupport(api:widget.api,config:widget.config,draft:widget.draft,initial:message));
        },child:const Text('Review message')),
      ],
    ),
  );
}

class _ReviewSupport extends StatefulWidget {
  const _ReviewSupport({required this.api, required this.config, required this.draft, required this.initial});
  final ApiClient api;
  final Future<SupportConfiguration> config;
  final SupportDraft draft;
  final String initial;
  @override
  State<_ReviewSupport> createState()=>_ReviewSupportState();
}

class _ReviewSupportState extends State<_ReviewSupport> {
  late final _message=TextEditingController(text:widget.initial);
  bool _launching=false;
  @override void dispose(){_message.dispose();super.dispose();}

  Future<void> _open() async {
    if(_launching)return;
    setState(()=>_launching=true);
    final reviewed=widget.draft.reviewed(_message.text);
    final session=widget.api.sessionGeneration;
    try{
      final config=await widget.config;
      if(!mounted)return;
      final url=config.urlFor(reviewed);
      var opened=false;
      try{opened=await launchUrl(url,mode:LaunchMode.externalApplication);}catch(_){}
      if(!opened && mounted){
        try{opened=await launchUrl(url,mode:LaunchMode.platformDefault);}catch(_){}
      }
      if(opened){
        if(session==widget.api.sessionGeneration)unawaited(widget.draft.recordInitiated(widget.api));
        if(mounted)nuMessage(context,'WhatsApp opened. Tap Send in WhatsApp when you are ready.');
      }else if(mounted){
        nuMessage(context,'Could not open WhatsApp. Copy your message to open it manually.');
      }
    }finally{if(mounted)setState(()=>_launching=false);}
  }

  @override
  Widget build(BuildContext context) => NuPage(
    title:'Review support message',
    child:ListView(
      padding:EdgeInsets.fromLTRB(16,12,16,20+MediaQuery.viewInsetsOf(context).bottom),
      children:[
        TextField(controller:_message,maxLength:3000,minLines:8,maxLines:14,
          decoration:const InputDecoration(labelText:'Message to NOUN Update Support',alignLabelWithHint:true)),
        const SizedBox(height:8),
        FilledButton.icon(onPressed:_launching?null:_open,icon:const Icon(Icons.open_in_new),
          label:const Text('Open WhatsApp')),
        OutlinedButton.icon(onPressed:()async{
          await Clipboard.setData(ClipboardData(text:widget.draft.reviewed(_message.text)));
          if(mounted)nuMessage(context,'Support message copied.');
        },icon:const Icon(Icons.copy_outlined), label:const Text('Copy Support Message')),
      ],
    ),
  );
}
