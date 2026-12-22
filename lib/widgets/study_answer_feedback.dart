import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

import 'study_coach_avatar.dart';
import 'study_review_turtle.dart';
import 'study_sprint_ui.dart';

const _soundPreference = 'nu-learning-sounds';
final _soundsEnabled = ValueNotifier(true);
int _soundChanges = 0;

bool get _supportsCues => !kIsWeb && (defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS);

Future<void> _readSoundPreference() async {
  final before = _soundChanges;
  try {
    final preferences = await SharedPreferences.getInstance();
    if (before == _soundChanges) _soundsEnabled.value = preferences.getBool(_soundPreference) ?? true;
  } catch (_) {
    // Keep the current sound choice if the device preference store is unavailable.
  }
}

class StudySoundButton extends StatefulWidget {
  const StudySoundButton({super.key});

  @override
  State<StudySoundButton> createState() => _StudySoundButtonState();
}

class _StudySoundButtonState extends State<StudySoundButton> {
  @override
  void initState() {
    super.initState();
    if (_supportsCues) unawaited(_readSoundPreference());
  }

  Future<void> _toggle() async {
    final enabled = !_soundsEnabled.value;
    final change = ++_soundChanges;
    _soundsEnabled.value = enabled;
    try {
      final preferences = await SharedPreferences.getInstance();
      if (change == _soundChanges) await preferences.setBool(_soundPreference, enabled);
    } catch (_) {
      // The selected setting still applies to the current session.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_supportsCues) return const SizedBox.shrink();
    return ValueListenableBuilder<bool>(valueListenable: _soundsEnabled, builder: (context, enabled, _) =>
      IconButton(tooltip: enabled ? 'Mute study sounds' : 'Turn on study sounds', onPressed: _toggle,
        icon: Icon(enabled ? Icons.volume_up_outlined : Icons.volume_off_outlined)));
  }
}

/// A saved answer changes both characters and plays one optional local cue.
class StudyAnswerFeedback extends StatefulWidget {
  const StudyAnswerFeedback({super.key, required this.correct, required this.title, required this.message,
    this.explanation = '', this.courseAnswer = '', this.xp = 0, this.muted = false, this.includeDara = true});

  final bool correct, muted, includeDara;
  final String title, message, explanation, courseAnswer;
  final int xp;

  @override
  State<StudyAnswerFeedback> createState() => _StudyAnswerFeedbackState();
}

class _StudyAnswerFeedbackState extends State<StudyAnswerFeedback> with WidgetsBindingObserver {
  VideoPlayerController? _cue;
  bool _cueRequested = false, _visible = false, _foreground = true;

  @override
  void initState() {
    super.initState();
    if (_supportsCues) {
      final state = WidgetsBinding.instance.lifecycleState;
      _foreground = state == null || state == AppLifecycleState.resumed;
      WidgetsBinding.instance.addObserver(this);
      _soundsEnabled.addListener(_soundChanged);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.of(context);
    if (!_supportsCues) return;
    if (!_visible) {
      unawaited(_releaseCue());
    } else if (!_cueRequested) {
      _cueRequested = true;
      unawaited(_playCue());
    }
  }

  @override
  void didUpdateWidget(StudyAnswerFeedback oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.muted) unawaited(_releaseCue());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) unawaited(_releaseCue());
  }

  void _soundChanged() {
    if (!_soundsEnabled.value) unawaited(_releaseCue());
  }

  bool get _canPlay => mounted && _visible && _foreground && !widget.muted && _soundsEnabled.value;

  Future<void> _playCue() async {
    await _readSoundPreference();
    if (!_canPlay) return;
    final player = VideoPlayerController.asset(
      widget.correct ? 'assets/sounds/study-answer-cheer.wav' : 'assets/sounds/study-answer-retry.wav',
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    _cue = player;
    try {
      await player.initialize();
      if (!_canPlay || !identical(_cue, player)) return;
      player.addListener(_checkCue);
      await player.play();
    } catch (_) {
      if (identical(_cue, player)) await _releaseCue();
    }
  }

  void _checkCue() {
    final current = _cue?.value;
    if (current != null && (current.isCompleted || current.hasError)) unawaited(_releaseCue());
  }

  Future<void> _releaseCue() async {
    final player = _cue;
    _cue = null;
    if (player == null) return;
    player.removeListener(_checkCue);
    try { await player.dispose(); } catch (_) { /* Feedback remains readable without audio. */ }
  }

  @override
  void dispose() {
    if (_supportsCues) {
      WidgetsBinding.instance.removeObserver(this);
      _soundsEnabled.removeListener(_soundChanged);
      unawaited(_releaseCue());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final won = widget.correct;
    final friends = LayoutBuilder(builder: (context, size) {
      final characterSize = math.min(138.0, size.maxWidth / (widget.includeDara ? 2 : 1));
      return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        StudyCoachAvatar(mood: won ? CoachMood.celebrating : CoachMood.disappointed,
          size: characterSize, reducedMotion: sprintReducedMotion(context)),
        if (widget.includeDara) StudyReviewTurtle(celebrating: won, disappointed: !won, size: characterSize),
      ]);
    });
    if (won) {
      return SprintCelebration(title: widget.title, message: widget.message, xp: widget.xp, character: friends);
    }
    final theme = Theme.of(context);
    return Semantics(liveRegion: true, child: SprintPanel(child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        friends,
        Text(widget.title, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(widget.message, style: theme.textTheme.bodyLarge),
        if (widget.explanation.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(widget.explanation, style: theme.textTheme.bodyMedium?.copyWith(height: 1.45)),
        ],
        if (widget.courseAnswer.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Course answer: ${widget.courseAnswer}', style: theme.textTheme.bodyMedium),
        ],
      ],
    )));
  }
}
