import 'package:flutter/material.dart';

/// Original NOUN Update rank styling. Stage and XP come from the central Arena API.
class RoomRankBadge extends StatelessWidget {
  const RoomRankBadge({super.key,required this.rank,this.compact=false});
  final Map? rank;
  final bool compact;
  static const colors=[
    Color(0xff78828d),Color(0xff8d7657),Color(0xffb26a36),
    Color(0xffb78b35),Color(0xff438e73),Color(0xff168759),
    Color(0xff187d9e),Color(0xff3376c6),Color(0xff6755c4),
    Color(0xff9c57bf),Color(0xffa94e77),Color(0xffbb553b),
    Color(0xffbd8b18),Color(0xff1aa6a0),Color(0xffcb9b24),
  ];
  static int stage(Map? rank){
    final value=rank?['stage'];
    return value is num&&value>=1&&value<=15?value.toInt():0;
  }
  @override
  Widget build(BuildContext context){
    final data=rank;
    final level=stage(data);
    if(data==null||level==0||data['name'] is! String)return const SizedBox.shrink();
    final color=colors[level-1],scheme=Theme.of(context).colorScheme;
    final name=data['name'] as String;
    final xp=(data['xp'] as num?)?.toInt();
    return Semantics(label:'Arena rank $name, level $level${xp==null?'':', $xp XP'}',
      excludeSemantics:true,child:Container(
      padding:EdgeInsets.symmetric(horizontal:compact?6:9,vertical:compact?3:5),
      decoration:BoxDecoration(color:color.withValues(alpha:.13),border:Border.all(color:color.withValues(alpha:.6)),borderRadius:BorderRadius.circular(20)),
      child:Row(mainAxisSize:MainAxisSize.min,children:[
        Icon(level>=13?Icons.workspace_premium_rounded:level>=8?Icons.stars_rounded:level>=4?Icons.star_rounded:Icons.star_outline_rounded,size:compact?14:18,color:color),
        const SizedBox(width:4),
        Flexible(child:Text('$name · $level',maxLines:1,overflow:TextOverflow.ellipsis,
          style:TextStyle(fontSize:compact?10:12,fontWeight:FontWeight.w700,color:scheme.onSurface))),
      ]),
    ));
  }
}
