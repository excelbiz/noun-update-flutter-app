import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

import '../core/api_client.dart';
import '../core/appearance.dart';
import '../core/study_coach_store.dart';
import '../widgets/native_ui.dart';
import '../widgets/study_answer_feedback.dart';
import '../widgets/study_coach_avatar.dart';
import '../widgets/study_sprint_reader.dart';
import '../widgets/study_sprint_ui.dart';
import 'study_sprint.dart';

enum _Step {
  introduction('Introduction'),
  concept('The concept'),
  practice('Quick practice'),
  feedback('Feedback'),
  recap('Recap and next step');

  const _Step(this.label);
  final String label;
}

class StudyCoachLessonScreen extends StatefulWidget {
  const StudyCoachLessonScreen({super.key, required this.store, required this.target});
  final StudyCoachStore store;
  final CoachTarget target;

  @override
  State<StudyCoachLessonScreen> createState() => _StudyCoachLessonScreenState();
}

class _StudyCoachLessonScreenState extends State<StudyCoachLessonScreen> with WidgetsBindingObserver {
  _Step _step = _Step.introduction;
  CoachSnapshot? _lesson;
  Object? _loadError;
  Map<String, dynamic>? _result;
  VideoPlayerController? _voice;
  final _scroll = ScrollController();
  Timer? _leaseTimer;
  bool _loading = true, _downloading = false, _sending = false, _pending = false;
  bool _muted = false, _played = false, _sessionExpired = false;
  bool _deviceReading=false;
  double _speed=1;
  double? _scrub;
  int? _selected;
  int _audioRun = 0;
  String? _requestId, _audioError;
  bool get _audioSupported => !kIsWeb && {TargetPlatform.android,TargetPlatform.iOS}.contains(defaultTargetPlatform);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.store.addListener(_syncResult);
    unawaited(_preferences());
    unawaited(_load());
  }

  Future<void> _preferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (mounted) setState(() => _muted = prefs.getBool('nu_coach_muted') ?? false);
    } catch (_) { /* Session-only controls still work. */ }
  }

  Future<void> _load() async {
    _leaseTimer?.cancel();
    await _dropVoice();
    if (!mounted) return;
    setState(() { _loading = true; _loadError = null; _sessionExpired = false; });
    try {
      final loaded = await widget.store.lesson(widget.target);
      if (!mounted) return;
      final saved = await widget.store.answerState(widget.target, loaded.revision);
      if (!mounted) return;
      final queued = saved?['pending'] == true;
      setState(() {
        _lesson = loaded;
        _result = null;
        _selected = queued ? (saved?['answer_index'] as int?) : null;
        _pending = queued;
        _step = _pending ? _Step.practice : _Step.introduction;
        _requestId = null;
        _audioError = null;
        _played = false;
      });
      final remaining = loaded.expires.difference(DateTime.now());
      if (remaining > Duration.zero) {
        _leaseTimer = Timer(remaining, () {
          if (!mounted) return;
          unawaited(_dropVoice());
          setState(() => _sessionExpired = true);
        });
      }
      unawaited(widget.store.recordVisit(widget.target, loaded));
      if (_pending) unawaited(widget.store.sync());
    } catch (error) {
      if (mounted) setState(() => _loadError = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_pending) unawaited(widget.store.sync());
    } else {
      final voice = _voice;
      if (voice != null) unawaited(voice.pause());
      if (_downloading) {
        _audioRun++;
        if (mounted) setState(() => _downloading = false);
      }
    }
  }

  void _syncResult() {
    if (_pending && !_sending) unawaited(_readReceipt());
  }

  Future<void> _readReceipt() async {
    final lesson = _lesson;
    if (lesson == null) return;
    final result = await widget.store.answerState(widget.target, lesson.revision);
    if (!mounted || !identical(lesson, _lesson) || result == null) return;
    _showResult(result);
  }

  void _showResult(Map<String, dynamic> result) {
    if (result['pending'] == true) {
      setState(() => _pending = true);
      return;
    }
    setState(() {
      _pending = false;
      _result = result['correct'] is bool || result['error'] != null ? result :
        {'error': 'Your answer could not be checked. Refresh the lesson and try again.'};
      _requestId = null;
    });
    _go(_Step.feedback);
    if (result['correct'] == true && Appearance.instance.hapticFeedback) {
      unawaited(HapticFeedback.lightImpact());
    }
  }

  Future<void> _answer() async {
    final lesson = _lesson;
    final selected = _selected;
    if (_sending || _pending || lesson == null || selected == null) return;
    _requestId ??= coachRequestId();
    setState(() => _sending = true);
    try {
      final result = await widget.store.answer(widget.target, lesson, selected, _requestId!);
      if (!mounted) return;
      if (result != null) _showResult(result);
    } catch (error) {
      if (mounted) nuMessage(context, error);
    } finally {
      if (mounted) {
        setState(() => _sending = false);
        if (_pending) unawaited(_readReceipt());
      }
    }
  }

  void _go(_Step step) {
    if (step != _Step.concept) {
      final voice = _voice;
      if (voice != null) unawaited(voice.pause());
      if (_downloading) {
        _audioRun++;
        _downloading = false;
      }
    }
    setState(() { _step = step; _deviceReading=false; });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _mute() async {
    setState(() => _muted = !_muted);
    if (_muted) {
      await _dropVoice();
      if (mounted) setState(() {});
    }
    try { await (await SharedPreferences.getInstance()).setBool('nu_coach_muted', _muted); }
    catch (_) { /* The control still applies to this lesson. */ }
  }

  Future<void> _dropVoice() async {
    _audioRun++;
    _downloading = false;
    final player = _voice;
    _voice = null;
    if (player == null) return;
    player.removeListener(_voiceChanged);
    await player.dispose();
  }

  void _voiceChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _listen({bool replay = false}) async {
    final lesson = _lesson;
    if (_muted || _downloading || lesson == null) return;
    final live = _voice;
    if (live != null) {
      if (!widget.store.offlineAllowed(lesson)) {
        await _dropVoice();
        if (mounted) {
          setState(() => _audioError = 'Refresh the lesson to confirm your access.');
        }
        return;
      }
      try {
        if (live.value.isPlaying && !replay) {
          await live.pause();
          return;
        }
        if (replay || live.value.isCompleted) await live.seekTo(Duration.zero);
        await live.play();
      } catch (_) {
        if (mounted) setState(() => _audioError = 'Audio could not play. The transcript is available.');
      }
      return;
    }
    final run = ++_audioRun;
    setState(() { _downloading = true; _audioError = null; });
    VideoPlayerController? player;
    try {
      final file = await widget.store.audio(widget.target, lesson);
      if (!mounted || run != _audioRun || _muted || _step != _Step.concept) return;
      player = VideoPlayerController.file(file, videoPlayerOptions: VideoPlayerOptions(allowBackgroundPlayback: false));
      await player.initialize();
      if (!mounted || run != _audioRun || _muted || _step != _Step.concept) return;
      await player.setPlaybackSpeed(_speed);
      await player.play();
      if (!mounted || run != _audioRun || _muted || _step != _Step.concept) return;
      _voice = player;
      player.addListener(_voiceChanged);
      player = null;
      if (!_played) {
        _played = true;
        unawaited(widget.store.event(widget.target, lesson, 'play'));
      }
    } catch (error) {
      if (mounted && run == _audioRun) setState(() => _audioError = studentMessage(error,
        fallback: 'Audio could not play. The transcript is available.'));
    } finally {
      if (player != null) await player.dispose();
      if (mounted && run == _audioRun) setState(() => _downloading = false);
    }
  }

  Future<void> _clearAudio() async {
    await _dropVoice();
    try {
      await widget.store.clearAudio();
      if (mounted) {
        setState(() => _audioError = null);
        nuMessage(context, 'Downloaded coach audio cleared.');
      }
    } catch (error) {
      if (mounted) nuMessage(context, error);
    }
  }

  CoachMood get _mood {
    if (_voice?.value.isPlaying == true || _deviceReading) return CoachMood.speaking;
    if (_sending || _downloading) return CoachMood.thinking;
    if (_step == _Step.recap) return CoachMood.encouraging;
    return CoachMood.idle;
  }

  @override
  void dispose() {
    _leaseTimer?.cancel();
    widget.store.removeListener(_syncResult);
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_dropVoice());
    _scroll.dispose();
    super.dispose();
  }

  Widget _copy(String title, dynamic body) => SprintPanel(
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      NuTitle(title),
      SelectableText('$body', style: const TextStyle(height: 1.55)),
    ]),
  );

  void _ask(CoachSnapshot lesson) {
    final playing=_voice;
    if(playing!=null)unawaited(playing.pause());
    final data=lesson.data;
    showModalBottomSheet<void>(context:context,useSafeArea:true,isScrollControlled:true,builder:(_)=>
      SprintAdvice(passage:[data['introduction'],data['explanation'],data['transcript'],_result?['explanation']].whereType<String>().join('\n'),replies:{
        'Walk me through the concept':'${data['explanation']}',
        'What should I look for?':'Find the course term used in the question. Recall its meaning before choosing an answer.',
        if(_result?['explanation'] case final String feedback when feedback.isNotEmpty) 'Review my feedback':feedback,
        'Give me a smaller step':'Read one passage and pause. Try recalling one idea before you continue.',
      }));
  }

  Future<void> _seek(Duration offset, {bool absolute=false}) async {
    final player=_voice;
    if(player==null || _muted)return;
    final base=absolute?Duration.zero:player.value.position;
    final ms=(base+offset).inMilliseconds.clamp(0,player.value.duration.inMilliseconds).toInt();
    try{await player.seekTo(Duration(milliseconds:ms));}catch(_){
      if(mounted)setState(()=>_audioError='The recording could not seek. Try replaying it.');
    }
  }

  List<Widget> _content(CoachSnapshot lesson) {
    final data = lesson.data;
    final options = (data['options'] as List).whereType<String>().toList();
    final correct = _result?['correct'] == true;
    final playback = _voice?.value;
    return switch (_step) {
      _Step.introduction => [
        _copy('Introduction', data['introduction']),
        FilledButton(onPressed: () => _go(_Step.concept), child: const Text('Start lesson')),
      ],
      _Step.concept => [
        _copy('The concept', data['explanation']),
        if (_audioSupported && data['audio'] != null)
          SprintPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Course narration',style:TextStyle(fontWeight:FontWeight.w800)),
            Wrap(spacing: 8, runSpacing: 4, children: [
              FilledButton.tonalIcon(
                onPressed: _muted || _downloading ? null : _listen,
                icon: Icon(playback?.isPlaying == true ? Icons.pause_rounded : Icons.play_arrow_rounded),
                label: Text(_downloading ? 'Loading recording…' :
                    _muted ? 'Coach muted' : playback?.isPlaying == true ? 'Pause coach' : 'Play coach'),
              ),
              if (_voice != null)
                OutlinedButton.icon(onPressed: _muted ? null : () => _listen(replay: true),
                  icon: const Icon(Icons.replay_rounded), label: const Text('Replay')),
            ]),
            if(playback!=null && playback.duration.inMilliseconds>0) ...[
              Slider(semanticFormatterCallback:(ms)=>'${(ms/1000).round()} seconds',
                value:(_scrub??playback.position.inMilliseconds).clamp(0,playback.duration.inMilliseconds).toDouble(),
                max:playback.duration.inMilliseconds.toDouble(),
                onChanged:_muted?null:(ms)=>setState(()=>_scrub=ms),
                onChangeEnd:(ms)async{
                  await _seek(Duration(milliseconds:ms.round()),absolute:true);
                  if(mounted)setState(()=>_scrub=null);
                }),
              Wrap(spacing:5,crossAxisAlignment:WrapCrossAlignment.center,children:[
                IconButton(tooltip:'Back ten seconds',onPressed:()=>_seek(const Duration(seconds:-10)),icon:const Icon(Icons.replay_10)),
                IconButton(tooltip:'Forward ten seconds',onPressed:()=>_seek(const Duration(seconds:10)),icon:const Icon(Icons.forward_10)),
                PopupMenuButton<double>(tooltip:'Narration speed',initialValue:_speed,
                  onSelected:(speed)async{
                    setState(()=>_speed=speed);
                    try{await _voice?.setPlaybackSpeed(speed);}catch(_){
                      if(mounted)setState(()=>_audioError='Playback speed is temporarily unavailable.');
                    }
                  },
                  itemBuilder:(_)=>[for(final speed in [.8,1.0,1.2])PopupMenuItem(value:speed,child:Text('${speed.toStringAsFixed(1)}× speed'))],
                  child:Padding(padding:const EdgeInsets.all(10),child:Text('${_speed.toStringAsFixed(1)}×'))),
              ]),
            ],
            if (_downloading) const LinearProgressIndicator(minHeight: 2, semanticsLabel: 'Loading the coach recording'),
            if (_audioError != null) Text(_audioError!),
          ])),
        _copy('Transcript', data['transcript']),
        if(studyVoiceSupported && data['audio']==null && !_muted)
          ExpansionTile(title:const Text('Read the transcript aloud'),children:[
            SprintReader(text:'${data['transcript']}',nigeriaOnly:true,showPassage:false,
              onSpeaking:(value){if(mounted)setState(()=>_deviceReading=value);}),
          ]),
        if (data['source'] case final String source when source.isNotEmpty)
          Text(source, style: Theme.of(context).textTheme.bodySmall),
        FilledButton(onPressed: () => _go(_Step.practice), child: const Text('Try the practice question')),
      ],
      _Step.practice => [
        NuTitle('${data['question']}'),
        for (final (index, option) in options.indexed)
          Padding(padding: const EdgeInsets.only(bottom: 8),
            child: _selected == index
              ? FilledButton.tonalIcon(
                  onPressed: _sending || _pending ? null : () {},
                  icon: const Icon(Icons.radio_button_checked),
                  label: Align(alignment: AlignmentDirectional.centerStart, child: Text(option)),
                )
              : OutlinedButton.icon(
                  onPressed: _sending || _pending ? null : () => setState(() { _selected = index; _requestId = null; }),
                  icon: const Icon(Icons.radio_button_unchecked),
                  label: Align(alignment: AlignmentDirectional.centerStart, child: Text(option)),
                )),
        if (_pending)
          const NuPanel(child: Text('Your answer is saved. Reconnect for feedback and to sync your progress.')),
        if (_pending)
          OutlinedButton.icon(onPressed: widget.store.sync,
            icon: const Icon(Icons.sync), label: const Text('Sync answer'))
        else
          FilledButton(onPressed: _selected == null || _sending ? null : _answer,
            child: Text(_sending ? 'Checking answer…' : 'Check answer')),
        TextButton(onPressed: () => _go(_Step.concept), child: const Text('Review the concept')),
      ],
      _Step.feedback => [
        if (_result?['error'] != null)
          Semantics(liveRegion: true, child: _copy('Answer needs attention', _result?['error']))
        else if (correct)
          StudyAnswerFeedback(correct: true, title: 'Answer correct', message: '${_result?['explanation'] ?? ''}',
            xp: (_result?['points_awarded'] as num? ?? 0).toInt(), muted: _muted)
        else
          StudyAnswerFeedback(correct: false, title: 'Try a different approach',
            message: 'One missed answer is a chance to practise. Look at the explanation and have another go.',
            explanation: '${_result?['explanation'] ?? ''}', muted: _muted),
        if (_result?['error'] != null)
          FilledButton(onPressed: _load, child: const Text('Refresh lesson'))
        else if (correct) ...[
          FilledButton(onPressed: () => _go(_Step.recap), child: const Text('See recap')),
          TextButton(onPressed: () => Navigator.pop(context,!widget.target.sample), child: const Text('Skip recap')),
        ] else ...[
          FilledButton(onPressed: () {
            _selected = null;
            _result = null;
            _go(_Step.practice);
          }, child: const Text('Try again')),
          TextButton(onPressed: () => _go(_Step.concept), child: const Text('Review the concept')),
        ],
      ],
      _Step.recap => [
        _copy('Recap and next step', data['recap']),
        FilledButton.icon(onPressed: () => Navigator.pop(context,!widget.target.sample), icon: const Icon(Icons.arrow_forward),
          label: Text(widget.target.sample ? 'Back to Study Hub' : 'Next activity')),
      ],
    };
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Appearance.instance,
    builder: (context, child) {
      final lesson = _lesson;
      return NuPage(
        title: 'Study Coach',
        actions: [
          IconButton(tooltip: _muted ? 'Unmute coach' : 'Mute coach', onPressed: _mute,
            icon: Icon(_muted ? Icons.volume_off_outlined : Icons.volume_up_outlined)),
          PopupMenuButton<String>(
            onSelected: (choice) async {
              if (choice == 'audio') {
                await _clearAudio();
                return;
              }
              try {
                await Appearance.instance.setDeviceEffects(reduced: !Appearance.instance.reducedMotion);
              } catch (error) {
                if (mounted) nuMessage(context, error);
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(value: 'motion', child: Text(Appearance.instance.reducedMotion
                ? 'Use standard animation' : 'Reduce coach motion')),
              const PopupMenuItem(value: 'audio', child: Text('Clear downloaded coach audio')),
            ],
          ),
        ],
        child: _loading ? const Center(child: CircularProgressIndicator()) :
          _loadError != null ? Center(child: AsyncError(_loadError!, _load)) :
          _sessionExpired ? Center(child: AsyncError(
            const ApiException('Connect to the internet to refresh your Study Coach access.'), _load)) :
          lesson == null ? const SizedBox.shrink() :
          ListView(controller: _scroll, padding: const EdgeInsets.fromLTRB(16, 10, 16, 26), children: [
            if(_step!=_Step.feedback || _result?['error']!=null)
              SprintHero(title:'${lesson.data['title']}',mood:_mood,onCoachTap:()=>_ask(lesson),
                kicker:'${lesson.data['course']} · ${widget.target.sample?'Free sample':'Coached lesson'}',
                message:lesson.cached?'Downloaded lesson · available offline':'Read or listen, then practise one idea.'),
            const SizedBox(height:10),
            SprintSteps(count:_Step.values.length,active:_step.index,label:_step.label),
            const SizedBox(height:8),
            ..._content(lesson),
          ]),
      );
    },
  );
}
