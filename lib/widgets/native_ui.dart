import '../core/app_config.dart';
import 'glass_components.dart';
import 'feature_guidance.dart';
import 'whatsapp_support.dart';
import '../core/app_support.dart';
import '../core/api_client.dart';
import '../core/feature_help.dart';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../core/skin_theme.dart';
import '../core/green_glass.dart';
import 'skin_art.dart';

const nuGreen=Color(0xff006341),nuDeep=Color(0xff00452f),nuGold=Color(0xffffcf30),nuRed=Color(0xfff31e35),nuMint=Color(0xffe9f8f2);
bool nuIsDark(BuildContext context)=>Theme.of(context).brightness==Brightness.dark;
Color nuInk(BuildContext context)=>Theme.of(context).colorScheme.onSurface;
Color nuMuted(BuildContext context)=>Theme.of(context).colorScheme.onSurfaceVariant;
Color nuTint(BuildContext context)=>Theme.of(context).colorScheme.primaryContainer;
String naira(dynamic kobo)=>'₦${((num.tryParse('$kobo')??0)/100).toStringAsFixed(2)}';
Map<String,dynamic> unpack(Map<String,dynamic> r)=>Map<String,dynamic>.from(r['data'] as Map);
List<Map<String,dynamic>> records(dynamic x)=>(x as List? ?? []).map((e)=>Map<String,dynamic>.from(e as Map)).toList();
Future<T?> pushNu<T>(BuildContext context,Widget page,{FeatureHelp? introduction}) async {
 final guide=introduction??(page is FeatureHelpScope?page.guide:null);
 if(guide!=null&&!await showFeatureIntroduction(context,guide))return null;
 if(!context.mounted)return null;
 final navigator=Navigator.of(context);
 final content=SupportIdentity.of(context)?.wrap(context,page)??page;
 if(GreenGlass.of(context)!=null){
  final reduced=MediaQuery.disableAnimationsOf(context);
  if(reduced||Theme.of(context).platform==TargetPlatform.android){
   return navigator.push<T>(_NuPageRoute(builder:(_)=>content,reduced:reduced));
  }
  return navigator.push<T>(MaterialPageRoute(builder:(_)=>content));
 }
 final themes=InheritedTheme.capture(from:context,to:navigator.context);
 return navigator.push<T>(MaterialPageRoute(builder:(_)=>themes.wrap(content)));
}
class _NuPageRoute<T> extends MaterialPageRoute<T> {
 _NuPageRoute({required super.builder,required this.reduced});
 final bool reduced;
 @override Duration get transitionDuration=>reduced?Duration.zero:const Duration(milliseconds:220);
 @override Duration get reverseTransitionDuration=>reduced?Duration.zero:const Duration(milliseconds:180);

 @override Widget buildTransitions(BuildContext context,Animation<double> animation,Animation<double> secondary,Widget child){
  if(reduced)return child;
  final progress=animation.drive(CurveTween(curve:Curves.easeOutCubic));
  return FadeTransition(opacity:progress,child:SlideTransition(
   position:progress.drive(Tween(begin:const Offset(0,.025),end:Offset.zero)),child:child));
 }
}
void nuMessage(BuildContext context,Object message)=>ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(studentMessage(message))));
class BrandLogo extends StatelessWidget {
 const BrandLogo({super.key,this.size=42});final double size;
 @override Widget build(BuildContext context)=>Image.asset('assets/images/noun_update_logo.png',width:size,height:size,fit:BoxFit.contain,errorBuilder:(_,__,___)=>Icon(Icons.school_rounded,size:size,color:nuGold));
}
IconData serviceIcon(String id)=>switch(id){
 'lecture-centre'=>Icons.ondemand_video_outlined,'smart-voice-reader'=>Icons.record_voice_over_outlined,'growth-analytics'=>Icons.insights_rounded,
 'fees'||'fee-check'||'wallet'=>Icons.account_balance_wallet_rounded,'courses'||'course-materials'=>Icons.menu_book_rounded,
 'course-summary'||'study-hub'=>Icons.lightbulb_rounded,'exam-summary'=>Icons.description_rounded,'calendar'=>Icons.calendar_month_rounded,
 'mock'=>Icons.desktop_windows_rounded,'result'=>Icons.bar_chart_rounded,'cgpa-calculator'=>Icons.calculate_rounded,
 'personalized-timetable'=>Icons.more_time_rounded,'marketplace'=>Icons.shopping_cart_rounded,'news'=>Icons.campaign_rounded,
 'tma-archive'||'past-questions'=>Icons.inventory_2_rounded,
 'study-planner'=>Icons.event_note_rounded,'exam-practice.html'||'pop-practice'=>Icons.edit_note_rounded,'tma-service'=>Icons.quiz_rounded,
 'ai-course-tutor'||'student-advisor'=>Icons.forum_rounded,'ai-exam-coach'=>Icons.psychology_rounded,
 'ai-result-analytics'||'ai-result-analytics-auto'||'ai-result-analytics-dashboard'||'transcript-analyzer'||'gpa-rescue'=>Icons.insights_rounded,
 'graduation'||'graduation-predictor'=>Icons.workspace_premium_rounded,
 'smart-eligibility-finder'||'eligibility_checker'=>Icons.rule_rounded,'admission-requirements'=>Icons.checklist_rounded,
 'programmes'=>Icons.account_tree_rounded,'study-centres'=>Icons.location_city_rounded,
 'project-topic-generator'||'topic-generator'=>Icons.manage_search_rounded,
 'generate-project-slip'||'generate-seminar-slip'=>Icons.print_rounded,'project-seminar'||'projects'=>Icons.folder_copy_rounded,
 'business-plan'||'gst302'=>Icons.business_center_rounded,'turnitin'=>Icons.plagiarism_rounded,
 'dashboard'||'student-success-hub'=>Icons.dashboard_rounded,'my-account'=>Icons.person_rounded,'cart'=>Icons.shopping_bag_rounded,
 'career-hub'||'career-services'=>Icons.work_outline_rounded,'scholarships'=>Icons.savings_rounded,
 'fos'=>Icons.science_rounded,'foas'=>Icons.eco_rounded,'foa'=>Icons.palette_rounded,'fol'=>Icons.balance_rounded,
 'foms'=>Icons.business_rounded,'foss'=>Icons.groups_rounded,'foe'=>Icons.cast_for_education_rounded,'fohs'=>Icons.health_and_safety_rounded,'foc'=>Icons.computer_rounded,
 'search'=>Icons.search_rounded,'glossary'=>Icons.abc_rounded,'about-noun'||'about'=>Icons.info_rounded,
 'faqs'=>Icons.help_outline_rounded,'file-resizer'=>Icons.photo_size_select_large_rounded,'support'||'contact'=>Icons.support_agent_rounded,
 'premium'=>Icons.stars_rounded,'guides'=>Icons.explore_rounded,'noun-student-resource-centre'=>Icons.local_library_rounded,
 'editorial-policy'||'corrections'||'sources'||'advertising'=>Icons.policy_rounded,'privacy-policy'=>Icons.privacy_tip_rounded,'terms-of-use'=>Icons.gavel_rounded,
 'notes'=>Icons.sticky_note_2_rounded,'timer'=>Icons.timer_rounded,'quiz'=>Icons.psychology_rounded,_=>Icons.widgets_rounded};
Color serviceColour(String id)=>switch(id){'course-summary'||'study-hub'||'result'||'marketplace'=>nuGold,'courses'||'course-materials'||'mock'||'personalized-timetable'||'exam-summary'=>nuRed,_=>nuGreen};
class GlossIcon extends StatelessWidget {
 const GlossIcon(this.icon,{super.key,this.color=nuGreen,this.size=56,this.label});
 final IconData icon;final Color color;final double size;final String? label;
 @override Widget build(BuildContext context)=>ExcludeSemantics(child:Container(
  width:size,height:size,decoration:BoxDecoration(borderRadius:BorderRadius.circular(size*.24),
   gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[Color.lerp(color,Colors.white,.24)!,color,Color.lerp(color,Colors.black,.27)!]),
   border:Border.all(color:Colors.white.withValues(alpha:.7),width:1.3),
   boxShadow:[BoxShadow(color:color.withValues(alpha:.20),blurRadius:7,offset:Offset(0,5)),BoxShadow(color:Colors.white.withValues(alpha:.8),blurRadius:1,offset:Offset(-1,-1))]),
  child:ClipRRect(borderRadius:BorderRadius.circular(size*.22),child:Stack(alignment:Alignment.center,children:[
   Positioned(top:1,left:2,right:2,child:Container(height:size*.40,decoration:BoxDecoration(borderRadius:BorderRadius.circular(size*.2),gradient:LinearGradient(colors:[Colors.white.withValues(alpha:.18),Colors.white.withValues(alpha:0)],begin:Alignment.topCenter,end:Alignment.bottomCenter)))),
   if(label!=null)Text(label!,style:TextStyle(fontSize:size*.48,fontWeight:FontWeight.w800,color:Colors.white,shadows:[Shadow(color:Color(0x55000000),offset:Offset(1,2),blurRadius:2)]))
   else ...[Transform.translate(offset:Offset(1.7,2.7),child:Icon(icon,size:size*.58,color:Color.lerp(color,Colors.black,.50))),Transform.translate(offset:Offset(.7,1.3),child:Icon(icon,size:size*.58,color:Color(0xffd5e9df))),Icon(icon,size:size*.58,color:Colors.white)],
  ]))));
}
String serviceCaption(String id)=>switch(id){'lecture-centre'=>'Free course lectures and official videos','study-hub'=>'Semester study, practice and game XP','smart-voice-reader'=>'Listen to course PDFs offline','growth-analytics'=>'Semester history and course results','fees'=>'Check school fees and breakdown','cgpa-calculator'=>'Calculate your CGPA instantly','personalized-timetable'=>'Create your study schedule','result'=>'Check your exam results','courses'=>'Access study materials','calendar'=>'View important dates and events','marketplace'=>'Buy and sell study essentials','mock'=>'Practise with past questions','exam-practice.html'||'pop-practice'=>'Written answers for POP courses','news'=>'Stay informed on campus news','course-summary'=>'Understand every unit','exam-summary'=>'Focus your revision',_=>'Explore student resources'};
String serviceLabel(String id,String fallback)=>switch(id){'courses'=>'Course Materials','news'=>'News & Updates','course-summary'=>'Smart Course Summary','mock'=>'Mock e-Exam','exam-practice.html'||'pop-practice'=>'POP Exam Practice',_=>fallback};
class LearningBanner extends StatelessWidget {
 const LearningBanner({super.key});
 @override Widget build(BuildContext context)=>ServiceHero(title:'Your academic toolkit',subtitle:'Plan your semester, find resources and manage your studies.',icon:Icons.handyman_rounded);
}
class StudentHero extends StatelessWidget {
 const StudentHero({super.key,this.title='Welcome back!',this.subtitle='Your resources, academic updates and study progress in one place.',this.height=255});
 final String title,subtitle;final double height;
 @override Widget build(BuildContext context)=>SizedBox(height:height,child:Stack(fit:StackFit.expand,children:[
  Image.asset(SkinTokens.of(context).skin.isPremium?SkinTokens.of(context).heroAsset:'assets/images/student-hero.webp',cacheWidth:1024,fit:BoxFit.cover,alignment:Alignment.centerRight),
  DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(colors:[Color(0xbb003f2b),Color(0x00003f2b)],stops:[0,.75]))),
  Align(alignment:Alignment.centerLeft,child:FractionallySizedBox(widthFactor:.52,child:Padding(padding:EdgeInsets.fromLTRB(18,10,0,10),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,style:TextStyle(fontSize:23,fontWeight:FontWeight.w800,color:Colors.white,height:1.12)),SizedBox(height:10),Text(subtitle,style:TextStyle(fontSize:12,color:Colors.white,height:1.4))])))),
 ]));
}
class NuTitle extends StatelessWidget {const NuTitle(this.title,{super.key,this.subtitle,this.trailing});final String title;final String? subtitle;final Widget? trailing;
 @override Widget build(BuildContext context)=>Padding(padding:EdgeInsets.only(top:16,bottom:10),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,style:Theme.of(context).textTheme.titleLarge?.copyWith(fontSize:19,fontWeight:FontWeight.w800,color:nuInk(context))),if(subtitle!=null)Padding(padding:EdgeInsets.only(top:5),child:Text(subtitle!,style:TextStyle(fontSize:13,color:nuMuted(context))))])),if(trailing!=null)trailing!]));}
class NuPanel extends StatelessWidget {
 const NuPanel({required this.child,super.key,this.color=Colors.white,this.padding=16});
 final Widget child;final Color color;final double padding;
 @override Widget build(BuildContext context){
  final theme=Theme.of(context),tokens=Theme.of(context).extension<SkinTokens>();
  if(GreenGlass.of(context)!=null){
   final scheme=theme.colorScheme;
   final strong=color==nuDeep||color==nuGreen;
   if(strong)return Container(margin:const EdgeInsets.only(bottom:9),padding:EdgeInsets.all(padding),
    decoration:BoxDecoration(borderRadius:BorderRadius.circular(13),border:Border.all(color:scheme.outlineVariant),
     gradient:const LinearGradient(colors:[nuDeep,Color(0xff07663e)])),child:child);
   return Padding(padding:const EdgeInsets.only(bottom:9),child:GlassSurface(
    padding:EdgeInsets.all(padding),radius:13,highlight:color!=Colors.white,child:child));
  }
  final skinned=tokens!=null&&tokens.skin.isPremium;
  final glass=skinned&&tokens.skin==AppSkin.glassmorphism;
  final tech=skinned&&tokens.skin==AppSkin.futureTech;
  final luxury=skinned&&tokens.skin==AppSkin.premiumDark;
  final radius=tokens?.radius??18;
  final fill=skinned?(color==nuDeep||color==nuGreen?tokens.heroSurface:color==Colors.white?tokens.surface:Color.lerp(tokens.surface,color,nuIsDark(context) ? .10 : .075)!):nuIsDark(context)?(color==Colors.white?theme.colorScheme.surfaceContainerLow:Color.lerp(theme.colorScheme.surface,color,.10)!):color;
  final panel=Container(padding:EdgeInsets.all(padding),decoration:BoxDecoration(
   color:glass?fill.withValues(alpha:.70):fill,
   gradient:skinned&&(tech||luxury)?LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[fill,Color.lerp(fill,tokens.primary,.07)!]):null,
   borderRadius:BorderRadius.circular(radius),
   border:Border.all(color:skinned&&(tech||luxury||glass)?tokens.primary.withValues(alpha:tech ? .45 : .22):theme.colorScheme.outlineVariant),
  ),child:Material(color:Colors.transparent,child:child));
  return Container(margin:const EdgeInsets.only(bottom:12),decoration:BoxDecoration(borderRadius:BorderRadius.circular(radius),boxShadow:[
   if(tech)BoxShadow(color:tokens.primary.withValues(alpha:.10),blurRadius:14,spreadRadius:1)
   else if(!skinned||tokens.skin!=AppSkin.minimalAcademic)const BoxShadow(color:Color(0x09003422),blurRadius:12,offset:Offset(0,4)),
  ]),child:glass?ClipRRect(borderRadius:BorderRadius.circular(radius),child:BackdropFilter(filter:ui.ImageFilter.blur(sigmaX:5,sigmaY:5),child:panel)):panel);
 }
}
class NuPage extends StatelessWidget {const NuPage({super.key,required this.title,required this.child,this.actions,this.helpTopic,this.support});final String title;final Widget child;final List<Widget>? actions;final String? helpTopic;final SupportContext? support;
 @override Widget build(BuildContext context){
 final t=SkinTokens.of(context);
 final guide=guideForTitle(helpTopic??title)??FeatureHelpScope.maybeOf(context);
 final appBarActions=<Widget>[
  ...?actions,
  if(support!=null)WhatsAppSupport(iconOnly:true,details:support),
  if(guide!=null)IconButton(
   tooltip:'How to use this page',
   onPressed:()=>showFeatureGuide(context,guide),
   icon:const Icon(Icons.help_outline_rounded),
  ),
 ];
 final body=child;
 if(GreenGlass.of(context)!=null)return Scaffold(
  appBar:AppBar(
   title:Text(title,maxLines:2,overflow:TextOverflow.ellipsis),actions:appBarActions,
   centerTitle:true,
   leading:ModalRoute.of(context)?.canPop==true?IconButton(
     tooltip:MaterialLocalizations.of(context).backButtonTooltip,
     onPressed:()=>Navigator.maybePop(context),icon:const Icon(Icons.chevron_left_rounded,size:30),
     color:Theme.of(context).colorScheme.primary):null,
   bottom:PreferredSize(preferredSize:const Size.fromHeight(.7),child:Divider(
     height:.7,thickness:.7,color:Theme.of(context).colorScheme.outlineVariant)),
  ),
  body:SkinBackdrop(child:SafeArea(top:false,child:body)),
 );
 if(!t.skin.isPremium)return Scaffold(backgroundColor:nuDeep,appBar:AppBar(backgroundColor:nuDeep,foregroundColor:Colors.white,title:Row(children:[const BrandLogo(size:30),const SizedBox(width:9),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('NOUN Update',style:TextStyle(fontSize:17,fontWeight:FontWeight.w800)),Text(title,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:10,color:Color(0xffc9e9dc)))]))]),actions:appBarActions),body:ClipRRect(borderRadius:const BorderRadius.vertical(top:Radius.circular(24)),child:SkinBackdrop(child:SafeArea(top:false,child:body))));
 final scale=MediaQuery.textScalerOf(context).scale(14)/14;
 return Scaffold(backgroundColor:t.background,appBar:AppBar(backgroundColor:t.background,foregroundColor:t.ink,
  toolbarHeight:70+(scale-1).clamp(0,2)*48,elevation:0,scrolledUnderElevation:0,
  flexibleSpace:t.skin==AppSkin.futureTech?const SkinHeaderArt():null,
  title:Row(children:[const BrandLogo(size:30),const SizedBox(width:10),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
   Text(title,maxLines:2,overflow:TextOverflow.ellipsis,style:TextStyle(fontFamily:t.displayFont,fontSize:19,fontWeight:t.headingWeight,color:t.ink)),
   const SizedBox(height:3),Text('NOUN Update',style:TextStyle(fontFamily:t.bodyFont,fontSize:10,color:t.ink.withValues(alpha:.65))),
  ]))]),actions:appBarActions),body:SkinBackdrop(child:SafeArea(top:false,child:body)));
 }}
class NativeUnavailable extends StatelessWidget {const NativeUnavailable(this.title,{super.key});final String title;
 @override Widget build(BuildContext context)=>NuPage(title:title,child:Center(child:Padding(padding:EdgeInsets.all(28),child:Column(mainAxisSize:MainAxisSize.min,children:[GlossIcon(serviceIcon(title)),SizedBox(height:24),Text('$title is not connected yet',textAlign:TextAlign.center,style:TextStyle(fontSize:22,fontWeight:FontWeight.w800)),SizedBox(height:12),Text('This service will become available here when its app integration is enabled. You can continue using the other app tools.',textAlign:TextAlign.center),SizedBox(height:20),OutlinedButton(onPressed:()=>Navigator.pop(context),child:Text('Back to tools'))]))));}
class AsyncError extends StatelessWidget {const AsyncError(this.error,this.retry,{super.key});final Object error;final VoidCallback retry;
 @override Widget build(BuildContext context)=>Padding(padding:EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[Icon(Icons.cloud_off_rounded,size:36,color:Theme.of(context).colorScheme.primary),SizedBox(height:12),Text(studentMessage(error),textAlign:TextAlign.center),TextButton(onPressed:retry,child:Text('Try again'))]));}
class GreenBanner extends StatelessWidget {const GreenBanner({super.key,required this.title,required this.text,required this.icon,this.action});final String title,text;final IconData icon;final Widget? action;
 @override Widget build(BuildContext context)=>Container(padding:EdgeInsets.all(20),decoration:BoxDecoration(borderRadius:BorderRadius.circular(18),gradient:LinearGradient(colors:SkinTokens.of(context).skin.isPremium?[SkinTokens.of(context).heroSurface,Color.lerp(SkinTokens.of(context).heroSurface,SkinTokens.of(context).gold,.14)!]:[nuDeep,nuGreen,Color(0xff149269)],begin:Alignment.topLeft,end:Alignment.bottomRight)),child:Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,style:TextStyle(fontSize:24,fontWeight:FontWeight.w800,color:Colors.white,height:1.13)),SizedBox(height:9),Text(text,style:TextStyle(color:Color(0xffd8f7e8),fontSize:13)),if(action!=null)Padding(padding:EdgeInsets.only(top:12),child:action)])),SizedBox(width:10),ToolArtwork(icon:icon)]));}

class PhotoBanner extends StatelessWidget {
 const PhotoBanner({super.key,required this.title,required this.text,required this.onTap});
 final String title,text;final VoidCallback onTap;
 @override Widget build(BuildContext context)=>ClipRRect(borderRadius:BorderRadius.circular(16),child:SizedBox(height:MediaQuery.textScalerOf(context).scale(14)>18?250:176,child:Stack(fit:StackFit.expand,children:[
  Image.asset(SkinTokens.of(context).skin.isPremium?SkinTokens.of(context).heroAsset:'assets/images/student-hero.webp',cacheWidth:1024,fit:BoxFit.cover,alignment:Alignment.topRight),
  DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(colors:SkinTokens.of(context).skin.isPremium?[SkinTokens.of(context).heroSurface.withValues(alpha:.94),SkinTokens.of(context).heroSurface.withValues(alpha:.64),Colors.transparent]:[Color(0xf000472f),Color(0xa0005039),Color(0x0000472f)],stops:[0,.48,1]))),
  Padding(padding:EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('STUDENT PLANNER',style:TextStyle(fontSize:8,letterSpacing:1,color:nuGold,fontWeight:FontWeight.w800)),SizedBox(height:6),FractionallySizedBox(widthFactor:.64,child:Text(title,maxLines:2,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:22,fontWeight:FontWeight.w800,height:1.08,color:Colors.white))),SizedBox(height:7),FractionallySizedBox(widthFactor:.62,child:Text(text,maxLines:2,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:10,color:Colors.white))),Spacer(),FilledButton.icon(style:FilledButton.styleFrom(backgroundColor:nuGold,foregroundColor:nuDeep,minimumSize:Size(0,30),padding:EdgeInsets.symmetric(horizontal:13),textStyle:TextStyle(fontFamily:Theme.of(context).textTheme.bodyMedium?.fontFamily,fontSize:10,fontWeight:FontWeight.w800)),onPressed:onTap,icon:Icon(Icons.arrow_forward,size:14),label:Text('View academic calendar'))])),
 ])));
}

class CentralWalletCard extends StatelessWidget {
 const CentralWalletCard({super.key,required this.balance,required this.onFund,required this.onHistory,required this.onTools});
 final String balance;final VoidCallback onFund,onHistory,onTools;
 @override Widget build(BuildContext context)=>Container(padding:EdgeInsets.all(14),decoration:BoxDecoration(borderRadius:BorderRadius.circular(17),gradient:LinearGradient(colors:SkinTokens.of(context).skin.isPremium?[SkinTokens.of(context).heroSurface,Color.lerp(SkinTokens.of(context).heroSurface,SkinTokens.of(context).gold,.12)!]:[Color(0xff003f2e),Color(0xff007146)],begin:Alignment.topLeft,end:Alignment.bottomRight)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
  Row(children:[GlossIcon(Icons.account_balance_wallet_rounded,size:52),SizedBox(width:13),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('Central Wallet',style:TextStyle(fontSize:12,fontWeight:FontWeight.w700,color:Colors.white)),FittedBox(fit:BoxFit.scaleDown,child:Text(balance,style:TextStyle(fontSize:27,fontWeight:FontWeight.w800,color:Colors.white))),Text('One wallet. More possibilities.',style:TextStyle(fontSize:10,color:Color(0xffd9f5e8)))]))]),
  SizedBox(height:14),Wrap(spacing:7,runSpacing:6,children:[if(!AppConfig.playStoreEdition)FilledButton.icon(style:FilledButton.styleFrom(backgroundColor:nuGold,foregroundColor:nuDeep,minimumSize:Size(0,36),padding:EdgeInsets.symmetric(horizontal:10),textStyle:TextStyle(fontFamily:Theme.of(context).textTheme.bodyMedium?.fontFamily,fontSize:11,fontWeight:FontWeight.w800)),onPressed:onFund,icon:Icon(Icons.add_circle,size:16),label:Text('Add funds')),OutlinedButton.icon(style:OutlinedButton.styleFrom(foregroundColor:Colors.white,side:BorderSide(color:Color(0xff39a680)),minimumSize:Size(0,36),padding:EdgeInsets.symmetric(horizontal:10),textStyle:TextStyle(fontFamily:Theme.of(context).textTheme.bodyMedium?.fontFamily,fontSize:11)),onPressed:onHistory,icon:Icon(Icons.receipt_long,size:16),label:Text('History')),if(!AppConfig.playStoreEdition)TextButton(style:TextButton.styleFrom(foregroundColor:Colors.white,textStyle:TextStyle(fontFamily:Theme.of(context).textTheme.bodyMedium?.fontFamily,fontSize:11)),onPressed:onTools,child:Text('Use with tools →'))]),
 ]));
}

/// Lightweight vector artwork: no image requests, animation controller or bitmap files.
class ToolArtwork extends StatelessWidget {
 const ToolArtwork({super.key,required this.icon});
 final IconData icon;
 @override Widget build(BuildContext context)=>ExcludeSemantics(child:SizedBox(width:86,height:86,child:Stack(alignment:Alignment.center,children:[
  Transform.rotate(angle:-.15,child:Container(width:66,height:73,decoration:BoxDecoration(color:Theme.of(context).colorScheme.primaryContainer,borderRadius:BorderRadius.circular(14),border:Border.all(color:Theme.of(context).colorScheme.outlineVariant)))),
  Positioned(top:5,right:3,child:Icon(Icons.auto_awesome_rounded,size:17,color:nuGold)),
  Transform.rotate(angle:.07,child:GlossIcon(icon,size:54)),
  Positioned(bottom:0,left:2,child:GlossIcon(Icons.check_rounded,color:nuGold,size:24)),
 ])));
}
class ServiceHero extends StatelessWidget {
 const ServiceHero({super.key,required this.title,required this.subtitle,required this.icon});
 final String title,subtitle;final IconData icon;
 @override Widget build(BuildContext context)=>SkinTokens.of(context).skin.isPremium?SkinHero(title:title,subtitle:subtitle):NuPanel(color:nuMint,child:Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,style:TextStyle(fontSize:20,fontWeight:FontWeight.w700,color:nuInk(context))),SizedBox(height:8),Text(subtitle,style:TextStyle(fontSize:12,color:nuMuted(context),height:1.45))])),SizedBox(width:12),ToolArtwork(icon:icon)]));
}

class SkinQuotePanel extends StatelessWidget {
 const SkinQuotePanel({super.key,required this.child});final Widget child;
 @override Widget build(BuildContext context){
  final t=SkinTokens.of(context);
  if(!t.skin.isPremium)return NuPanel(child:child);
  if(t.skin==AppSkin.elegantEditorial)return Container(margin:const EdgeInsets.only(bottom:14),padding:const EdgeInsets.all(16),decoration:BoxDecoration(color:t.surface,borderRadius:BorderRadius.circular(13),border:Border.all(color:t.gold.withValues(alpha:.16))),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Icon(Icons.format_quote_rounded,color:t.gold,size:28),const SizedBox(width:12),Expanded(child:child)]));
  if(t.skin==AppSkin.boldPremium)return Container(margin:const EdgeInsets.only(bottom:14),padding:const EdgeInsets.symmetric(horizontal:18,vertical:14),decoration:BoxDecoration(color:Color.lerp(t.surface,t.primary,.075),borderRadius:BorderRadius.circular(13),border:Border.all(color:t.primary.withValues(alpha:.12))),child:child);
  final dark=nuIsDark(context);
  return Container(margin:const EdgeInsets.only(bottom:14),decoration:BoxDecoration(borderRadius:BorderRadius.circular(t.radius),border:Border.all(color:t.gold.withValues(alpha:.35))),child:ClipRRect(borderRadius:BorderRadius.circular(t.radius),child:Stack(children:[
   Positioned.fill(child:ExcludeSemantics(child:Image.asset('assets/images/skins/study.webp',cacheWidth:768,fit:BoxFit.cover,alignment:Alignment.centerRight))),
   Positioned.fill(child:DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(colors:dark?[const Color(0xfa102c22),const Color(0xe61b3022)]:[const Color(0xfffff2ca),const Color(0xecf8edca)])))),
   Padding(padding:const EdgeInsets.all(18),child:child),
  ])));
 }
}

