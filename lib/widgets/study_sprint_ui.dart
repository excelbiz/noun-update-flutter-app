import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/appearance.dart';
import 'study_coach_avatar.dart';

const sprintGreen = Color(0xff0c4234);
const sprintGold = Color(0xffffcc65);
const sprintMint = Color(0xffc6efbc);

bool sprintReducedMotion(BuildContext context) => MediaQuery.disableAnimationsOf(context) ||
    Appearance.instance.reducedMotion || Appearance.instance.performanceMode;

class SprintHero extends StatelessWidget {
  const SprintHero({super.key, required this.title, required this.message, this.kicker, this.action, this.onCoachTap,
    this.mood = CoachMood.idle});
  final String title, message;
  final String? kicker;
  final Widget? action;
  final VoidCallback? onCoachTap;
  final CoachMood mood;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget coach(double size) => onCoachTap == null
        ? StudyCoachAvatar(mood:mood,size:size,reducedMotion:sprintReducedMotion(context))
        : Semantics(button:true,label:'Talk to Timi',child:Tooltip(message:'Talk to Timi',child:Material(type:MaterialType.transparency,child:InkWell(
            key:const ValueKey('talk-to-timi'),borderRadius: BorderRadius.circular(size), onTap:onCoachTap,
            child:StudyCoachAvatar(mood:mood,size:size,reducedMotion:sprintReducedMotion(context)),
          ))));
    final copy = Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      if(kicker != null) Text(kicker!,style:theme.textTheme.labelLarge?.copyWith(color:sprintGold,fontWeight:FontWeight.w800)),
      const SizedBox(height:5),
      Text(title,style:theme.textTheme.headlineSmall?.copyWith(color:Colors.white,fontWeight:FontWeight.w900,height:1.1)),
      const SizedBox(height:8),
      Text(message,style:theme.textTheme.bodyMedium?.copyWith(color:const Color(0xffdeefe4),height:1.4)),
    ]);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(gradient:const LinearGradient(
        colors:[sprintGreen,Color(0xff156f54)],begin:Alignment.bottomLeft,end:Alignment.topRight),
        borderRadius:BorderRadius.circular(25)),
      child: Stack(children:[
        Positioned(top:-52,right:-27,child:Container(width:195,height:195,decoration:BoxDecoration(
          shape:BoxShape.circle,border:Border.all(color:Colors.white.withValues(alpha:.13),width:26)))),
        Padding(padding:const EdgeInsets.all(18),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          LayoutBuilder(builder:(context,limits) {
            final compact=limits.maxWidth<265 || MediaQuery.textScalerOf(context).scale(1)>1.5;
            if(compact)return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Align(alignment:AlignmentDirectional.centerEnd,child:coach(92)),copy,
            ]);
            return Row(children:[Expanded(child:copy),const SizedBox(width:6),coach(limits.maxWidth>=400?148:114)]);
          }),
          if(action != null) ...[const SizedBox(height:13),action!],
        ])),
      ]),
    );
  }
}

class SprintPanel extends StatelessWidget {
  const SprintPanel({super.key,required this.child,this.padding=const EdgeInsets.all(17)});
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final scheme=Theme.of(context).colorScheme;
    return Material(color:scheme.surfaceContainerLow,clipBehavior:Clip.antiAlias,shape:RoundedRectangleBorder(
      side:BorderSide(color:scheme.outlineVariant.withValues(alpha:.68)),
      borderRadius:BorderRadius.circular(19),
    ),child:Padding(padding:padding,child:child));
  }
}

class SprintSteps extends StatelessWidget {
  const SprintSteps({super.key,required this.count,required this.active,required this.label});
  final int count,active;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme=Theme.of(context).colorScheme;
    return Semantics(label:'$label, step ${active+1} of $count',child:ExcludeSemantics(
      child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[
          for(var i=0;i<count;i++) Expanded(child:Padding(padding:EdgeInsetsDirectional.only(end:i==count-1?0:5),
            child:Container(height:6,decoration:BoxDecoration(
              color:i==active?sprintGold:i<active?scheme.primary:scheme.surfaceContainerHighest,
              borderRadius:BorderRadius.circular(8),
            )))),
        ]),
        const SizedBox(height:8),
        Text(label,style:Theme.of(context).textTheme.labelLarge),
      ]),
    ));
  }
}

class SprintCelebration extends StatefulWidget {
  const SprintCelebration({super.key,required this.title,required this.message,this.xp=0,this.character});
  final String title,message;
  final int xp;
  final Widget? character;

  @override
  State<SprintCelebration> createState()=>_SprintCelebrationState();
}

class _SprintCelebrationState extends State<SprintCelebration> with SingleTickerProviderStateMixin {
  late final _motion=AnimationController(vsync:this,duration:const Duration(milliseconds:1200));
  bool _started=false;

  @override
  void didChangeDependencies(){
    super.didChangeDependencies();
    if(!_started){
      _started=true;
      if(sprintReducedMotion(context))_motion.value=1;
      else _motion.forward();
    }
  }

  @override
  void dispose(){_motion.dispose();super.dispose();}

  @override
  Widget build(BuildContext context){
    final theme=Theme.of(context);
    return Semantics(liveRegion:true,child:Stack(clipBehavior:Clip.hardEdge,alignment:Alignment.topCenter,children:[
      Container(width:double.infinity,decoration:BoxDecoration(
        color:sprintGreen,borderRadius:BorderRadius.circular(23)),
        padding:const EdgeInsets.fromLTRB(16,14,16,22),
        child:Column(children:[
          widget.character ?? StudyCoachAvatar(mood:CoachMood.celebrating,size:133,reducedMotion:sprintReducedMotion(context)),
          Text(widget.title,textAlign:TextAlign.center,
            style:theme.textTheme.headlineSmall?.copyWith(color:Colors.white,fontWeight:FontWeight.w900)),
          if(widget.xp>0) Padding(padding:const EdgeInsets.only(top:5),child:
            Text('+${widget.xp} XP',style:theme.textTheme.titleLarge?.copyWith(color:sprintGold,fontWeight:FontWeight.w900))),
          const SizedBox(height:6),
          Text(widget.message,textAlign:TextAlign.center,style:theme.textTheme.bodyMedium?.copyWith(color:sprintMint,height:1.42)),
        ]),
      ),
      if(!sprintReducedMotion(context)) Positioned.fill(child:IgnorePointer(child:RepaintBoundary(
        child:CustomPaint(painter:_SprintConfetti(_motion)),
      ))),
    ]));
  }
}

class _SprintConfetti extends CustomPainter {
  _SprintConfetti(this.motion):super(repaint:motion);
  final Animation<double> motion;

  @override
  void paint(Canvas canvas,Size size){
    final progress=Curves.easeOut.transform(motion.value);
    if(progress>=1 || progress<=0)return;
    final ink=Paint();
    for(var i=0;i<22;i++){
      final angle=math.pi*2*i/22;
      final x=size.width*.5+math.cos(angle)*progress*(42+i%6*12);
      final y=75+math.sin(angle)*progress*(60+i%7*12)+progress*progress*24;
      ink.color=(i%3==0?Colors.white:i%3==1?sprintGold:sprintMint).withValues(alpha:(1-progress)*.9);
      canvas.save();
      canvas.translate(x,y);
      canvas.rotate(angle+progress*4);
      canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-2,-4,4,8),const Radius.circular(1.4)),ink);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_SprintConfetti oldDelegate)=>false;
}
