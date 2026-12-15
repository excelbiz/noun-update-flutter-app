import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/appearance.dart';
import '../core/green_glass.dart';

/// Pearl/mint surfaces with an inset glint and a forest-tinted drop shadow.
class GlassSurface extends StatelessWidget {
  const GlassSurface({super.key,required this.child,this.padding=EdgeInsets.zero,
    this.radius=12,this.highlight=false,this.onTap,this.tone});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final bool highlight;
  final VoidCallback? onTap;
  final Color? tone;

  @override Widget build(BuildContext context) {
    final s=Theme.of(context).colorScheme;
    final dark=s.brightness==Brightness.dark;
    final curve=BorderRadius.circular(radius);
    final a=highlight?Color.lerp(s.surface,s.primaryContainer,.78)!:s.surface;
    final dashboardStyle=GreenGlass.of(context)!=null;
    final b=Color.lerp(a,tone??s.surfaceContainer,dashboardStyle ? .73 : (highlight ? .52 : .56))!;
    final border=highlight?Color.lerp(s.outlineVariant,s.primary,.25)!:s.outlineVariant;
    final decoration=BoxDecoration(borderRadius:curve,
      gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[a,b]),
      border:Border.all(color:dashboardStyle?border.withValues(alpha:dark ? .74 : .58):border,width:.8),
      boxShadow:[
        BoxShadow(color:Color(dark?0x58001109:0x100f3222),blurRadius:6,offset:const Offset(0,2)),
        if(!dark)const BoxShadow(color:Color(0xc4ffffff),blurRadius:1,offset:Offset(0,-1)),
      ]);
    final content=Padding(padding:padding,child:child);
    if(onTap==null)return DecoratedBox(decoration:decoration,
      child:Material(type:MaterialType.transparency,borderRadius:curve,child:content));
    return _GlassPress(decoration:decoration,radius:curve,onTap:onTap!,child:content);
  }
}

class _GlassPress extends StatefulWidget {
  const _GlassPress({required this.decoration,required this.radius,required this.onTap,required this.child});
  final BoxDecoration decoration;
  final BorderRadius radius;
  final VoidCallback onTap;
  final Widget child;
  @override State<_GlassPress> createState()=>_GlassPressState();
}
class _GlassPressState extends State<_GlassPress> {
  bool _pressed=false;
  @override Widget build(BuildContext context) {
    final reduce=MediaQuery.disableAnimationsOf(context);
    return AnimatedScale(
      scale: _pressed && !reduce ? .986 : 1,
      duration:reduce?Duration.zero:const Duration(milliseconds:160),
      curve:Curves.easeOutCubic,
      child:DecoratedBox(decoration:widget.decoration,child:Material(
        type:MaterialType.transparency,borderRadius:widget.radius,
        child:InkWell(borderRadius:widget.radius,onTap: () {
          if (Appearance.instance.hapticFeedback && !Appearance.instance.performanceMode) {
            unawaited(HapticFeedback.selectionClick());
          }
          widget.onTap();
        },
          onHighlightChanged:reduce?null:(pressed)=>setState(()=>_pressed=pressed),
          child:widget.child),
      )),
    );
  }
}

class GlassFeatureIcon extends StatelessWidget {
  const GlassFeatureIcon(this.icon,this.tone,{super.key});
  final IconData icon;
  final Color tone;
  @override Widget build(BuildContext context) {
    final dark=Theme.of(context).brightness==Brightness.dark;
    final colors=Theme.of(context).colorScheme;
    if(GreenGlass.of(context)!=null)return ExcludeSemantics(
      child:SizedBox.square(dimension:36,child:Icon(icon,size:26,color:colors.primary)),
    );
    final vivid=dark?Color.lerp(tone,Colors.white,.34)!:tone;
    return ExcludeSemantics(child:SizedBox.square(dimension:36,child:Stack(alignment:Alignment.center,children:[
      Container(width:32,height:30,decoration:BoxDecoration(borderRadius:BorderRadius.circular(8),
        gradient:RadialGradient(colors:[vivid.withValues(alpha:dark ? .32:.15),vivid.withValues(alpha:0)]))),
      Transform.translate(offset:const Offset(0,2),child:Icon(icon,size:27,color:Color.lerp(vivid,Colors.black,.41))),
      Icon(icon,size:27,color:vivid,shadows:[Shadow(color:vivid.withValues(alpha:.24),blurRadius:7)]),
      Positioned(top:5,right:6,child:Container(width:8,height:3,
        decoration:BoxDecoration(color:Colors.white.withValues(alpha:dark ? .21:.35),borderRadius:BorderRadius.circular(4)))),
    ])));
  }
}

class GlassHero extends StatelessWidget {
  const GlassHero({super.key,required this.title,required this.subtitle,this.icon,this.artwork,this.photoAsset,this.compact=false,this.artOnLeft=false});
  final String title,subtitle;
  final IconData? icon;
  final Widget? artwork;
  final String? photoAsset;
  final bool compact,artOnLeft;

  @override Widget build(BuildContext context){
    final radius=BorderRadius.circular(compact?12:15);
    final dark=Theme.of(context).brightness==Brightness.dark;
    final tokens=GreenGlass.of(context);
    final overlay=tokens?.bannerEnd??const Color(0xff00452f);
    return DecoratedBox(decoration:BoxDecoration(borderRadius:radius,boxShadow:[
      BoxShadow(color:Color(dark?0x77000605:0x2500502c),blurRadius:10,offset:const Offset(0,4)),
    ]),child:ClipRRect(borderRadius:radius,child:DecoratedBox(decoration:BoxDecoration(
      gradient:tokens?.banner??LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:dark?
        const [Color(0xff117941),Color(0xff074c2b),Color(0xff021f15)]:
        const [Color(0xff10a343),Color(0xff087333),Color(0xff014328)])),
      child:Stack(children:[
        if(photoAsset!=null)Positioned.fill(child:Align(alignment:Alignment.centerRight,
          child:FractionallySizedBox(widthFactor:.68,heightFactor:1,child:Image.asset(photoAsset!,
            fit:BoxFit.fitHeight,alignment:Alignment.centerRight,
            cacheWidth:640,errorBuilder:(_,__,___)=>const SizedBox.shrink())))),
        if(photoAsset!=null)Positioned.fill(child:DecoratedBox(decoration:BoxDecoration(
          gradient:LinearGradient(colors:[overlay,overlay.withValues(alpha:.81),overlay.withValues(alpha:0)],
            stops:const [0,.46,.81])))),
        if(photoAsset==null&&GreenGlass.of(context)==null)const Positioned.fill(child:IgnorePointer(child:CustomPaint(painter:_GreenRibbons(gold:true)))),
        Padding(padding:compact?const EdgeInsets.fromLTRB(12,10,8,12):const EdgeInsets.fromLTRB(15,15,12,16),
          child:Row(children:[
            if(artOnLeft&&artwork!=null)...[SizedBox(width:63,height:62,child:artwork),const SizedBox(width:8)],
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(title,style:Theme.of(context).textTheme.titleLarge?.copyWith(color:Colors.white,
                fontWeight:FontWeight.w800,height:1.08,fontSize:compact?19:null)),
              if(subtitle.isNotEmpty)...[const SizedBox(height:5),Text(subtitle,
                style:TextStyle(color:const Color(0xffe9fbef),fontWeight:FontWeight.w600,fontSize:compact?10.5:12,height:1.16))],
            ])),
            if(photoAsset!=null)SizedBox(width:compact?100:105,height:compact?71:76),
            if(!artOnLeft&&(artwork!=null||icon!=null))...[const SizedBox(width:8),
              SizedBox(width:compact?79:79,height:compact?63:69,
                child:artwork??Icon(icon,size:compact?42:47,color:const Color(0xffb2fbc2)))],
          ])),
      ]))));
  }
}

class GlassLineIcon extends StatelessWidget {
  const GlassLineIcon(this.icon,{super.key,this.tone,this.size=37});
  final IconData icon;
  final Color? tone;
  final double size;
  @override Widget build(BuildContext context){
    final s=Theme.of(context).colorScheme;
    final dark=s.brightness==Brightness.dark;
    final colour=tone??s.primary;
    if(GreenGlass.of(context)!=null)return ExcludeSemantics(child:Container(
      width:size,height:size,
      decoration:BoxDecoration(color:s.secondaryContainer,borderRadius:BorderRadius.circular(size*.26)),
      child:Icon(icon,size:size*.63,color:colour),
    ));
    return ExcludeSemantics(child:Container(width:size,height:size,
      decoration:BoxDecoration(borderRadius:BorderRadius.circular(10),
        gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[
          Color.lerp(s.surface,colour,dark ? .25 : .12)!,Color.lerp(s.surface,colour,dark ? .12 : .05)!,
        ]),border:Border.all(color:colour.withValues(alpha:.22))),
      child:Stack(alignment:Alignment.center,children:[
        Transform.translate(offset:const Offset(0,1.4),
          child:Icon(icon,size:size*.61,color:Color.lerp(colour,Colors.black,.38))),
        Icon(icon,size:size*.61,color:dark?Color.lerp(colour,Colors.white,.47):colour),
      ])));
  }
}

class GlassRow extends StatelessWidget {
  const GlassRow({super.key,required this.icon,required this.title,this.subtitle,this.onTap,this.end,this.tone,this.compact=false,this.highlight=false,this.progress});
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? end;
  final Color? tone;
  final bool compact,highlight;
  final double? progress;
  @override Widget build(BuildContext context){
    final s=Theme.of(context).colorScheme;
    return Padding(padding:EdgeInsets.only(bottom:compact?5:7),child:GlassSurface(
      radius:compact?10:12,highlight:highlight,child:ListTile(
        minTileHeight:compact?46:54, minVerticalPadding:compact?4:8,
        horizontalTitleGap:compact?8:12,
        contentPadding:EdgeInsets.symmetric(horizontal:compact?8:10,vertical:compact?0:3),
        leading:GlassLineIcon(icon,tone:tone,size:compact?27:37),
        title:Text(title,style:TextStyle(fontSize:compact?13:14,fontWeight:FontWeight.w800,height:1.12)),
        subtitle:subtitle==null&&progress==null?null:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          if(subtitle!=null)Text(subtitle!,style:TextStyle(fontSize:compact?11:12,height:1.18,color:s.onSurfaceVariant)),
          if(progress!=null)Padding(padding:const EdgeInsets.only(top:4),child:ExcludeSemantics(
            child:LinearProgressIndicator(value:progress,minHeight:3,borderRadius:BorderRadius.circular(4),
              backgroundColor:s.primaryContainer,color:s.primary))),
        ]),
        trailing:end??(onTap==null?null:Icon(Icons.chevron_right_rounded,size:19,color:s.onSurfaceVariant)),
        onTap:onTap,
      )));
  }
}

/// Rounded tabs used in the native course, exam and calendar screens.
class GlassSegments extends StatelessWidget {
  const GlassSegments({super.key,required this.labels,required this.selected,required this.onSelected});
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme=Theme.of(context),s=theme.colorScheme;
    return LayoutBuilder(builder:(context,box){
      final large=MediaQuery.textScalerOf(context).scale(12)>15;
      Widget button(int i){
        final active=selected==i;
        return Semantics(selected:active,button:true,child:Material(
          color:Colors.transparent,borderRadius:BorderRadius.circular(20),clipBehavior:Clip.antiAlias,
          child:Ink(decoration:BoxDecoration(borderRadius:BorderRadius.circular(20),
            gradient:active?GreenGlass.actionOf(context):null),
            child:InkWell(onTap:()=>onSelected(i),child:ConstrainedBox(
              constraints:const BoxConstraints(minHeight:44),
              child:Padding(padding:const EdgeInsets.symmetric(horizontal:6,vertical:6),
                child:Align(alignment:Alignment.center,widthFactor:1,heightFactor:1,
                  child:Text(labels[i],textAlign:TextAlign.center,style:theme.textTheme.labelSmall?.copyWith(
                    fontSize:11,height:1.12,fontWeight:active?FontWeight.w800:FontWeight.w600,
                    color:active?Colors.white:s.onSurface)))))))));
      }
      return DecoratedBox(decoration:BoxDecoration(color:s.surfaceContainer,borderRadius:BorderRadius.circular(22),
        border:Border.all(color:s.outlineVariant)),child:Padding(padding:const EdgeInsets.all(3),
          child:large||box.maxWidth<labels.length*63
            ?Wrap(runSpacing:3,spacing:3,children:[for(var i=0;i<labels.length;i++)button(i)])
            :Row(children:[for(var i=0;i<labels.length;i++)Expanded(child:button(i))])));
    });
  }
}

class GlassProgress extends StatelessWidget {
  const GlassProgress({super.key,required this.value});
  final double value;
  @override Widget build(BuildContext context){
    final scheme=Theme.of(context).colorScheme;
    final percent='${(value*100).round()}%';
    return Semantics(label:'$percent of units marked as read',child:SizedBox.square(dimension:35,
      child:ExcludeSemantics(child:Stack(alignment:Alignment.center,children:[
        SizedBox.expand(child:CircularProgressIndicator(value:value,strokeWidth:3,
          backgroundColor:scheme.primaryContainer,color:scheme.primary)),
        Text(percent,style:TextStyle(color:scheme.onSurface,fontSize:9,fontWeight:FontWeight.w800)),
      ]))));
  }
}

class GlassAction extends StatelessWidget {
  const GlassAction({super.key,required this.label,required this.onPressed,this.icon});
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  @override Widget build(BuildContext context){
    final border=BorderRadius.circular(14);
    return DecoratedBox(decoration:BoxDecoration(borderRadius:border,gradient:onPressed==null?null:GreenGlass.actionOf(context),
      boxShadow:[if(onPressed!=null)const BoxShadow(color:Color(0x2900462d),blurRadius:7,offset:Offset(0,3))]),
      child:FilledButton(onPressed:onPressed,style:FilledButton.styleFrom(
        backgroundColor:Colors.transparent,shadowColor:Colors.transparent,foregroundColor:Colors.white,
        textStyle:Theme.of(context).textTheme.labelLarge?.copyWith(fontWeight:FontWeight.w800),
        minimumSize:const Size(double.infinity,44),shape:RoundedRectangleBorder(borderRadius:border)),
        child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[
          if(icon!=null)...[Icon(icon,size:18),const SizedBox(width:8)],
          Flexible(child:Text(label,textAlign:TextAlign.center)),
        ])));
  }
}

class GlassWaves extends StatelessWidget {
  const GlassWaves({super.key,this.gold=false});
  final bool gold;
  @override Widget build(BuildContext context)=>IgnorePointer(child:CustomPaint(painter:_GreenRibbons(gold:gold)));
}
class _GreenRibbons extends CustomPainter {
  const _GreenRibbons({required this.gold});
  final bool gold;
  @override void paint(Canvas canvas,Size size){
    final w=size.width,h=size.height;
    final lift=gold ? .77:.48;
    final path=Path()..moveTo(0,h*(gold ? .77:.63))
      ..cubicTo(w*.34,h*(gold ? .98:1.01),w*.71,h*.94,w,h*(1-lift*.48))
      ..lineTo(w,h)..lineTo(0,h)..close();
    canvas.drawPath(path,Paint()..shader=LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:gold?
      const [Color(0xb0159c50),Color(0xff04482d)]:const [Color(0x3921cc78),Color(0x1262e6aa)])
      .createShader(Offset.zero&size));
    final edge=Path()..moveTo(w*.02,h*.93)..cubicTo(w*.43,h*1.03,w*.81,h*.93,w,h*(1-lift*.57))
      ..lineTo(w,h*(1-lift*.39))..cubicTo(w*.78,h*.97,w*.35,h*1.03,w*.05,h*.95)..close();
    canvas.drawPath(edge,Paint()..shader=LinearGradient(colors:gold?
      const [Color(0x11e4ba37),Color(0xffe7bd2b),Color(0xffedca42)]:
      const [Color(0x2238c989),Color(0x449ef4b5),Color(0x6752b887)]).createShader(Offset.zero&size));
  }
  @override bool shouldRepaint(_GreenRibbons oldDelegate)=>oldDelegate.gold!=gold;
}

class BookStackArt extends StatelessWidget {
  const BookStackArt({super.key});
  @override Widget build(BuildContext context)=>const ExcludeSemantics(child:CustomPaint(painter:_BookStackPainter()));
}
class _BookStackPainter extends CustomPainter {
  const _BookStackPainter();
  @override void paint(Canvas canvas,Size size){
    canvas.save();canvas.scale(size.width/100,size.height/90);
    final p=Paint();
    for(var i=0;i<3;i++){
      final y=53.0+11*i,x=i.isOdd?19.0:10.0,w=i.isOdd?65.0:77.0;
      final c=[const Color(0xff139760),const Color(0xfff4b93c),const Color(0xff175b43)][i];
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x,y,w,11),const Radius.circular(3)),p..color=c);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x+6,y+2,w-8,7),const Radius.circular(2)),p..color=const Color(0xfffff4d8));
      canvas.drawLine(Offset(x+10,y+5),Offset(x+w-4,y+5),p..color=const Color(0xffdfd4b3)..strokeWidth=.6);
    }
    final cap=Path()..moveTo(25,34)..lineTo(71,31)..lineTo(69,48)..quadraticBezierTo(49,58,28,47)..close();
    canvas.drawPath(cap,p..color=const Color(0xff0b2522));
    final top=Path()..moveTo(6,30)..lineTo(51,13)..lineTo(95,27)..lineTo(51,44)..close();
    canvas.drawPath(top,p..color=const Color(0xff092e27));
    canvas.drawPath(top,p..color=const Color(0xff8accac)..style=PaintingStyle.stroke..strokeWidth=1.4);
    p.style=PaintingStyle.fill;
    canvas.drawLine(const Offset(54,29),const Offset(84,36),p..color=const Color(0xffffce48)..strokeWidth=2);
    canvas.drawLine(const Offset(84,36),const Offset(84,50),p);
    canvas.drawOval(const Rect.fromLTWH(81,48,6,10),p);
    canvas.restore();
  }
  @override bool shouldRepaint(_BookStackPainter oldDelegate)=>false;
}
