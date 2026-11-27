import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../widgets/glass_components.dart';
import '../widgets/native_ui.dart';

/// Native welcome while Flutter hands off from the operating system splash.
class GlassWelcomeGate extends StatefulWidget {
  const GlassWelcomeGate({super.key,required this.home,this.autoLaunch=false});
  final Widget home;
  final bool autoLaunch;
  @override State<GlassWelcomeGate> createState()=>_GlassWelcomeGateState();
}
class _GlassWelcomeGateState extends State<GlassWelcomeGate> {
  static const keyName='nu-green-glass-intro-v1';
  bool ready=false;
  int step=0;
  @override void initState(){super.initState();load();}
  Future<void> load()async{
    if(widget.autoLaunch){
      await Future<void>.delayed(const Duration(milliseconds:1450));
      if(mounted)setState(()=>ready=true);
      return;
    }
    var complete=false;
    try{complete=(await SharedPreferences.getInstance()).getBool(keyName)??false;}catch(_){/* Continue with local onboarding. */}
    if(mounted)setState(()=>ready=complete);
  }
  Future<void> finish()async{
    setState(()=>ready=true);
    try{await (await SharedPreferences.getInstance()).setBool(keyName,true);}catch(_){/* The dashboard remains usable. */}
  }
  @override Widget build(BuildContext context){
    final dark=Theme.of(context).brightness==Brightness.dark;
    final disabled=MediaQuery.disableAnimationsOf(context);
    final splash=AnnotatedRegion<SystemUiOverlayStyle>(
      value:SystemUiOverlayStyle.light.copyWith(statusBarColor:Colors.transparent,
        systemNavigationBarColor:const Color(0xff052f1e)),
      child:Scaffold(backgroundColor:const Color(0xff044731),body:Stack(fit:StackFit.expand,children:[
        DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,
          end:Alignment.bottomCenter,colors:dark?
            const [Color(0xff042d20),Color(0xff076543),Color(0xff022719),Color(0xff021b12)]:
            const [Color(0xff087345),Color(0xffdbfae8),Color(0xff07834c),Color(0xff003d29)],
          stops:const [0,.42,.72,1]))),
        if(step==0)LayoutBuilder(builder:(context,box){
          final h=box.maxHeight;
          return Stack(children:[
            Positioned(top:h*.415,left:0,right:0,height:h*.40,child:Image.asset(
              'assets/images/skins/glass-campus.webp',fit:BoxFit.cover,alignment:const Alignment(0,.46),
              color:dark?const Color(0xff98c1a6):null,colorBlendMode:BlendMode.multiply,
              cacheWidth:880,errorBuilder:(_,__,___)=>const SizedBox.shrink())),
            Positioned(top:h*.40,left:0,right:0,height:h*.12,child:DecoratedBox(decoration:BoxDecoration(
              gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[
                dark?const Color(0xff07593c):const Color(0xffd3f7e3),Colors.transparent,
              ])))),
            Positioned(top:h*.64,left:0,right:0,bottom:0,child:DecoratedBox(decoration:BoxDecoration(
              gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[
                Colors.transparent,dark?const Color(0xff04412b):const Color(0xff00683d),const Color(0xff032d20),
              ],stops:const [0,.36,1])))),
            Positioned(top:h*.38,left:0,right:0,height:h*.37,child:const GlassWaves(gold:true)),
          ]);
        }),
        SafeArea(child:LayoutBuilder(builder:(context,box)=>SingleChildScrollView(
          padding:const EdgeInsets.fromLTRB(14,8,14,15),
          child:ConstrainedBox(constraints:BoxConstraints(minHeight:(box.maxHeight-23).clamp(0,double.infinity).toDouble()),
            child:Column(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
              if(!widget.autoLaunch)Align(alignment:Alignment.centerRight,child:TextButton(onPressed:finish,
                style:TextButton.styleFrom(foregroundColor:Colors.white),child:const Text('Skip')))
              else SizedBox(height:box.maxHeight*.073),
              if(step==0)...[
                Column(children:[
                  BrandLogo(size:(box.maxWidth*.53).clamp(149,220).toDouble()),
                  const SizedBox(height:4),
                  Text('Excellence in Your Academics',textAlign:TextAlign.center,style:TextStyle(
                    color:dark?Colors.white:const Color(0xff0f3425),fontSize:14,fontWeight:FontWeight.w800)),
                ]),
                SizedBox(height:box.maxHeight*(widget.autoLaunch ? .285:.20)),
              ]else const SizedBox(width:186,height:178,child:BookStackArt()),
              Padding(padding:const EdgeInsets.symmetric(horizontal:4,vertical:6),child:Column(children:[
                Text(step==0?'NOUN Update':'All your NOUN study tools',textAlign:TextAlign.center,
                  style:Theme.of(context).textTheme.headlineMedium?.copyWith(color:Colors.white,fontSize:32,fontWeight:FontWeight.w800)),
                const SizedBox(height:6),Text(step==0?
                    'Your Complete Study Companion for the National Open University of Nigeria (NOUN).':
                    'Organise your courses, read materials, save revision notes and check your exam timetable.',
                  textAlign:TextAlign.center,style:const TextStyle(color:Color(0xffeffbf3),height:1.29,fontSize:14)),
                const SizedBox(height:14),
                Semantics(label:widget.autoLaunch?'Opening NOUN Update':'Page ${step+1} of 2',
                  child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[
                    for(var i=0;i<3;i++)Padding(padding:const EdgeInsets.symmetric(horizontal:3.5),
                      child:Icon(Icons.circle,size:i==step?8:6,color:i==step?const Color(0xffeffff4):const Color(0xff79b395))),
                  ])),
              ])),
              if(!widget.autoLaunch)ConstrainedBox(constraints:const BoxConstraints(maxWidth:350),child:GlassAction(
                label:step==0?'Next':'Get started',icon:Icons.arrow_forward_rounded,
                onPressed:step==0?()=>setState(()=>step=1):finish)),
            ]))))),
      ])));
    if(!widget.autoLaunch)return ready?widget.home:splash;
    return AnimatedSwitcher(duration:disabled?Duration.zero:const Duration(milliseconds:230),
      child:ready?KeyedSubtree(key:const ValueKey('portal'),child:widget.home):
        KeyedSubtree(key:const ValueKey('splash'),child:splash));
  }
}
