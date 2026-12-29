import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/study_coach_store.dart';

const _audio = MethodChannel('nounupdate/study_audio');
final _readerEvents = StreamController<Map>.broadcast();
bool _handlerBound=false;

bool get studyVoiceSupported => !kIsWeb && defaultTargetPlatform==TargetPlatform.android;

Future<void> openStudyVoiceSettings() async {
  if(!studyVoiceSupported)return;
  try{await _audio.invokeMethod<void>('voiceSettings');}catch(_){}
}

List<String> studyPassages(String text,{int limit=425}) {
  final passages=<String>[];
  for(final paragraph in text.split(RegExp(r'\n\s*\n'))){
    var current='';
    for(var sentence in paragraph.trim().split(RegExp(r'(?<=[.!?])\s+|\n+'))){
      sentence=sentence.trim();
      while(sentence.length>limit){
        if(current.isNotEmpty){passages.add(current);current='';}
        var boundary=sentence.lastIndexOf(' ',limit);
        if(boundary<limit~/2)boundary=limit;
        if(boundary>0 && sentence.codeUnitAt(boundary-1)>=0xd800 && sentence.codeUnitAt(boundary-1)<=0xdbff)boundary--;
        passages.add(sentence.substring(0,boundary).trim());
        sentence=sentence.substring(boundary).trim();
      }
      if(sentence.isEmpty)continue;
      if(current.isNotEmpty&&current.length+sentence.length+1>limit){
        passages.add(current);
        current='';
      }
      current=current.isEmpty?sentence:'$current $sentence';
    }
    if(current.isNotEmpty)passages.add(current);
  }
  return passages;
}

/// Study narration stays on-device. Pausing preserves the current passage.
class SprintReader extends StatefulWidget {
  const SprintReader({super.key,required this.text,this.onSpeaking,this.nigeriaOnly=false,this.showPassage=true});
  final String text;
  final ValueChanged<bool>? onSpeaking;
  final bool nigeriaOnly,showPassage;

  @override
  State<SprintReader> createState()=>_SprintReaderState();
}

class _SprintReaderState extends State<SprintReader> with WidgetsBindingObserver {
  late List<String> _passages=studyPassages(widget.text);
  StreamSubscription<Map>? _subscriber;
  String? _utterance,_notice,_locale;
  var _index=0;
  var _rate=1.0;
  bool _playing=false,_starting=false;

  @override
  void initState(){
    super.initState();
    if(studyVoiceSupported){
      WidgetsBinding.instance.addObserver(this);
      if(!_handlerBound){
        _handlerBound=true;
        _audio.setMethodCallHandler((call) async {
          if(call.method=='readerState' && call.arguments is Map)_readerEvents.add(call.arguments as Map);
        });
      }
      _subscriber=_readerEvents.stream.listen(_event);
    }
  }

  @override
  void didUpdateWidget(SprintReader oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.text!=widget.text){
      unawaited(_stop(notify:false));
      _passages=studyPassages(widget.text);
      _index=0;
      _notice=null;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state){
    if(state!=AppLifecycleState.resumed && (_playing||_starting))unawaited(_stop());
  }

  void _event(Map event){
    final id=_utterance;
    if(!mounted || id==null || event['id']!=id)return;
    switch(event['state']){
      case 'speaking':
        setState((){_starting=false;_playing=true;});
        widget.onSpeaking?.call(true);
      case 'finished':
        if(_index+1<_passages.length){
          setState(()=>_index++);
          unawaited(_read());
        }else{
          setState((){_playing=false;_starting=false;_utterance=null;});
          widget.onSpeaking?.call(false);
        }
      case 'error':
        setState((){_playing=false;_starting=false;_utterance=null;_notice='This passage could not play. You can keep reading.';});
        widget.onSpeaking?.call(false);
      case 'stopped':
        setState((){_playing=false;_starting=false;_utterance=null;});
        widget.onSpeaking?.call(false);
    }
  }

  Future<void> _read() async {
    if(!studyVoiceSupported||_passages.isEmpty)return;
    final id='nu-reader-${coachRequestId()}';
    setState((){_utterance=id;_notice=null;_starting=true;});
    try {
      final locale=await _audio.invokeMethod<String>('readSegment',{
        'text':_passages[_index],'id':id,'rate':_rate,'nigeriaOnly':widget.nigeriaOnly,
      });
      if(!mounted||_utterance!=id)return;
      if(locale==null){
        setState((){_notice=widget.nigeriaOnly
          ?'Install a Nigerian English (Nigeria) offline voice in Android text-to-speech settings. The reader does not switch to another accent.'
          :'Install an offline English voice in Android text-to-speech settings.';
          _starting=false;_playing=false;_utterance=null;});
        widget.onSpeaking?.call(false);
      }else{
        setState(()=>_locale=locale);
      }
    }catch(_){
      if(!mounted||_utterance!=id)return;
      setState((){_notice='Read-aloud is unavailable. You can keep reading the passage.';_starting=false;_playing=false;_utterance=null;});
      widget.onSpeaking?.call(false);
    }
  }

  Future<void> _stop({bool notify=true}) async {
    final wasReading=_playing||_starting;
    _utterance=null;
    if(mounted&&notify)setState((){_playing=false;_starting=false;});
    else{_playing=false;_starting=false;}
    if(wasReading){
      try{await _audio.invokeMethod<void>('stop');}catch(_){}
      if(mounted&&notify)widget.onSpeaking?.call(false);
    }
  }

  Future<void> _jump(int index,{bool repeat=false}) async {
    if(index<0||index>=_passages.length)return;
    final resume=_playing||_starting||repeat;
    await _stop();
    if(!mounted)return;
    setState(()=>_index=index);
    if(resume)await _read();
  }

  @override
  void dispose(){
    if(studyVoiceSupported)WidgetsBinding.instance.removeObserver(this);
    unawaited(_subscriber?.cancel());
    unawaited(_stop(notify:false));
    super.dispose();
  }

  @override
  Widget build(BuildContext context){
    if(_passages.isEmpty)return const SizedBox.shrink();
    final theme=Theme.of(context);
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(widget.showPassage)...[
        Text('Passage ${_index+1} of ${_passages.length}',style:theme.textTheme.labelMedium),
        const SizedBox(height:6),
        SelectableText(_passages[_index],style:theme.textTheme.bodyLarge?.copyWith(height:1.55)),
      ],
      if(studyVoiceSupported || _passages.length>1) ...[
        const SizedBox(height:10),
        Wrap(spacing:4,runSpacing:5,crossAxisAlignment:WrapCrossAlignment.center,children:[
          if(studyVoiceSupported) FilledButton.tonalIcon(
            onPressed:_starting?null:_playing?()=>_stop():_read,
            icon:Icon(_playing?Icons.pause_rounded:Icons.play_arrow_rounded),
            label:Text(_starting?'Preparing voice…':_playing?'Pause reader':'Listen'),
          ),
          if(_passages.length>1) IconButton(tooltip:'Previous passage',onPressed:_index>0?()=>_jump(_index-1):null,
            icon:const Icon(Icons.skip_previous_rounded)),
          if(studyVoiceSupported) IconButton(tooltip:'Replay current passage',onPressed:()=>_jump(_index,repeat:true),
            icon:const Icon(Icons.replay_rounded)),
          if(_passages.length>1) IconButton(tooltip:'Next passage',onPressed:_index+1<_passages.length?()=>_jump(_index+1):null,
            icon:const Icon(Icons.skip_next_rounded)),
          if(studyVoiceSupported) PopupMenuButton<double>(
            tooltip:'Reading speed',initialValue:_rate,
            onSelected:(rate) async {
              final resume=_playing||_starting;
              await _stop();
              if(!mounted)return;
              setState(()=>_rate=rate);
              if(resume)await _read();
            },
            itemBuilder:(_)=>[for(final rate in [.8,1.0,1.2])
              PopupMenuItem(value:rate,child:Text('${rate.toStringAsFixed(1)}× speed'))],
            child:Padding(padding:const EdgeInsets.symmetric(horizontal:10,vertical:11),child:Text('${_rate.toStringAsFixed(1)}×')),
          ),
        ]),
      ],
      if(_locale!=null)Text(_locale=='en-NG'?'On-device Nigerian English':'On-device English reader',
        style:theme.textTheme.labelSmall),
      if(_notice!=null)Text(_notice!,style:theme.textTheme.bodySmall),
    ]);
  }
}
