import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

import '../core/appearance.dart';
import '../core/green_glass.dart';
import 'glass_components.dart';
import 'native_ui.dart';

enum _Lesson {
  read('Read one concept', 'Choose a topic in your course material and read it carefully.', Icons.menu_book_outlined),
  recall('Recall it from memory', 'Put the course material aside and explain the concept in your own words.', Icons.psychology_outlined),
  practise('Try exam practice', 'Answer a practice question and check which parts need more revision.', Icons.fact_check_outlined);

  const _Lesson(this.title, this.instruction, this.icon);
  final String title, instruction;
  final IconData icon;
}

/// A three-activity path for each student, course, and local study day.
class StudyPath extends StatefulWidget {
  const StudyPath({super.key, required this.scope, required this.courses,
    required this.onCourses, required this.openCourse, this.onMock, this.onPop});
  final String scope;
  final List<String> courses;
  final VoidCallback onCourses;
  final Future<void> Function(String course) openCourse;
  final VoidCallback? onMock, onPop;

  @override
  State<StudyPath> createState() => _StudyPathState();
}

class _StudyPathState extends State<StudyPath> {
  late String? _course = widget.courses.firstOrNull;
  late final _prefs = SharedPreferences.getInstance();
  Set<String> _done = {};
  bool _sounds = true, _loading = true, _saving = false;
  String _recall = '';
  VideoPlayerController? _cue;
  Timer? _releaseCue;
  int _cueRequest = 0;
  int _loadRequest = 0;
  String? _error;

  String get _root => 'nu-study-path-v1.${widget.scope}.';
  String get _date {
    final local = DateTime.now().toUtc().add(const Duration(hours: 1));
    return local.toIso8601String().substring(0, 10);
  }
  String get _path => '$_root$_date.$_course';
  String get _note => '$_root$_course.recall';

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant StudyPath oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scope != widget.scope || !widget.courses.contains(_course)) {
      _course = widget.courses.firstOrNull;
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final request = ++_loadRequest;
    try {
      final preferences = await _prefs;
      if (!mounted || request != _loadRequest) return;
      final previous = preferences.getString('${_root}course');
      if (_loading && widget.courses.contains(previous)) _course = previous;
      setState(() {
        _sounds = preferences.getBool('${_root}sounds') ?? true;
        _done = (preferences.getStringList(_path) ?? []).toSet();
        _recall = preferences.getString(_note) ?? '';
        _loading = false;
        _error = null;
      });
    } catch (_) {
      if (mounted && request == _loadRequest) {
        setState(() {
          _loading = false;
          _error = 'Could not load your study path on this device.';
        });
      }
    }
  }

  Future<void> _choose(String? course) async {
    if (course == null || _saving || _loading || course == _course) return;
    try {
      await (await _prefs).setString('${_root}course', course);
      if (!mounted) return;
      setState(() => _course = course);
      await _load();
    } catch (_) {
      if (mounted) nuMessage(context, 'Could not select this course. Try again.');
    }
  }

  Future<void> _toggleSounds() async {
    final enabled = !_sounds;
    try {
      if (!await (await _prefs).setBool('${_root}sounds', enabled)) throw StateError('Preference unavailable');
      if (!mounted) return;
      setState(() => _sounds = enabled);
      if (!enabled) {
        await _stopCue();
      } else {
        unawaited(_playCue(false));
      }
    } catch (_) {
      if (mounted) nuMessage(context, 'Could not save the Study Hub sound preference.');
    }
  }

  Future<void> _stopCue() async {
    _cueRequest++;
    _releaseCue?.cancel();
    final old = _cue;
    _cue = null;
    if (old != null) await old.dispose();
  }

  Future<void> _playCue(bool goal) async {
    if (!_sounds) return;
    await _stopCue();
    if (!mounted || !_sounds) return;
    final request = _cueRequest;
    final player = VideoPlayerController.asset(
      goal ? 'assets/sounds/study-goal.wav' : 'assets/sounds/study-step.wav',
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    _cue = player;
    try {
      await player.initialize();
      if (!mounted || !_sounds || request != _cueRequest) return;
      await player.play();
      if (!mounted || request != _cueRequest) return;
      _releaseCue = Timer(const Duration(milliseconds: 700), () => unawaited(_stopCue()));
    } catch (_) {
      if (identical(_cue, player)) await _stopCue();
    }
  }

  Future<void> _complete(_Lesson lesson, String note) async {
    if (_saving || _done.contains(lesson.name)) return;
    final next = {..._done, lesson.name};
    final key = _path;
    final recallKey = _note;
    setState(() => _saving = true);
    try {
      final preferences = await _prefs;
      if (lesson == _Lesson.recall && note.trim().isNotEmpty) {
        await preferences.setString(recallKey, note.trim());
      }
      if (!await preferences.setStringList(key, next.toList())) throw StateError('Study progress unavailable');
      if (!mounted || key != _path) return;
      setState(() {
        _done = next;
        if (lesson == _Lesson.recall) _recall = note.trim();
      });
      final goal = next.length == _Lesson.values.length;
      if (Appearance.instance.hapticFeedback && !Appearance.instance.performanceMode) {
        unawaited(HapticFeedback.selectionClick());
      }
      unawaited(_playCue(goal));
      nuMessage(context, goal ? 'You completed today’s study path.' : 'Activity recorded.');
    } catch (_) {
      if (mounted) nuMessage(context, 'Could not save this activity. Try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _lesson(_Lesson lesson) async {
    final course = _course;
    if (course == null || _saving) return;
    final finished = _done.contains(lesson.name);
    var note = _recall;
    final done = await showModalBottomSheet<bool>(
      context:context,isScrollControlled:true,useSafeArea:true,showDragHandle:true,
      sheetAnimationStyle: MediaQuery.disableAnimationsOf(context) ? AnimationStyle.noAnimation : null,
      builder:(context)=>SafeArea(
        top:false,
        child:SingleChildScrollView(
          padding:EdgeInsets.fromLTRB(18,0,18,18+MediaQuery.viewInsetsOf(context).bottom),
          child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
            Text(lesson.title,style:Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height:6),
            Text(course,style:Theme.of(context).textTheme.labelLarge),
            const SizedBox(height:8),
            Text(lesson.instruction),
            const SizedBox(height:12),
            if (lesson == _Lesson.recall)
              TextFormField(initialValue:note,onChanged:(value)=>note=value,minLines:3,maxLines:4,maxLength:600,
                decoration:const InputDecoration(labelText:'Your recall notes (optional)')),
            if (lesson == _Lesson.read)
              OutlinedButton.icon(onPressed:()=>widget.openCourse(course),
                icon:const Icon(Icons.menu_book_outlined),label:const Text('Open course materials')),
            if (lesson == _Lesson.practise)...[
              if(widget.onMock!=null)OutlinedButton.icon(onPressed:widget.onMock,
                icon:const Icon(Icons.quiz_outlined),label:const Text('Open Mock Examination')),
              if(widget.onPop!=null)OutlinedButton.icon(onPressed:widget.onPop,
                icon:const Icon(Icons.edit_note_outlined),label:const Text('Open POP Exam Practice')),
            ],
            if (!finished)
              FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('I finished this activity'))
            else
              TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Done')),
          ]),
        ),
      ),
    );
    if (done==true && mounted && course==_course) await _complete(lesson,note);
  }

  @override
  void dispose() {
    unawaited(_stopCue());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors=Theme.of(context).colorScheme;
    final animation=MediaQuery.disableAnimationsOf(context)?Duration.zero:const Duration(milliseconds:210);
    final goalComplete=_done.length==_Lesson.values.length;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      GlassHero(
        title:goalComplete?'Study path complete':'Today’s study path',
        subtitle:goalComplete?'Come back when you are ready for another session.':'Read, recall and practise one topic from your course.',
        icon:goalComplete?Icons.emoji_events_outlined:Icons.explore_outlined,
      ),
      const SizedBox(height:10),
      Align(alignment:AlignmentDirectional.centerEnd,child:TextButton.icon(
        onPressed:_loading?null:_toggleSounds,
        icon:Icon(_sounds?Icons.volume_up_outlined:Icons.volume_off_outlined),
        label:Text('Study sounds ${_sounds?'on':'off'}'),
      )),
      if (_loading) const LinearProgressIndicator()
      else if (_error != null) AsyncError(_error!,_load)
      else if (_course == null) GlassRow(icon:Icons.add_circle_outline,title:'Add a course',
        subtitle:'Choose a registered course to start a study path.',onTap:widget.onCourses)
      else ...[
        DropdownButtonFormField<String>(
          key:ValueKey(_course),initialValue:_course,decoration:const InputDecoration(labelText:'Course for this session'),
          items:[for(final course in widget.courses)DropdownMenuItem(value:course,child:Text(course))],
          onChanged:_saving?null:_choose,
        ),
        const SizedBox(height:12),
        Semantics(liveRegion:true,child:Text('${_done.length} of ${_Lesson.values.length} activities complete',
          style:Theme.of(context).textTheme.labelLarge)),
        const SizedBox(height:6),
        TweenAnimationBuilder<double>(
          tween:Tween(end:_done.length/_Lesson.values.length),duration:animation,
          builder:(context,value,_)=>LinearProgressIndicator(value:value,borderRadius:BorderRadius.circular(8)),
        ),
        const SizedBox(height:16),
        for(final lesson in _Lesson.values) ...[
          Row(
            crossAxisAlignment:CrossAxisAlignment.center,
            children:[
              AnimatedContainer(
                duration:animation,width:48,height:48,
                decoration:BoxDecoration(
                  shape:BoxShape.circle,
                  gradient:_done.contains(lesson.name)?GreenGlass.of(context)?.banner:null,
                  color:_done.contains(lesson.name)?colors.primary:colors.primaryContainer,
                ),
                child:Icon(_done.contains(lesson.name)?Icons.check_rounded:lesson.icon,
                  color:_done.contains(lesson.name)?Colors.white:colors.onPrimaryContainer),
              ),
              const SizedBox(width:9),
              Expanded(child:GlassRow(icon:lesson.icon,title:lesson.title,subtitle:_done.contains(lesson.name)?'Complete':lesson.instruction,
                compact:true,onTap:()=>_lesson(lesson))),
            ],
          ),
          if(lesson!=_Lesson.values.last)Padding(
            padding:const EdgeInsetsDirectional.only(start:23),
            child:Align(alignment:AlignmentDirectional.centerStart,
              child:Container(width:2,height:14,color:colors.outlineVariant)),
          ),
        ],
      ],
    ]);
  }
}
