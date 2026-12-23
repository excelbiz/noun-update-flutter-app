import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'study_sprint_ui.dart';

class StudyFlashcardPamphlet extends StatelessWidget {
  const StudyFlashcardPamphlet({
    super.key,
    required this.course,
    required this.topic,
    required this.question,
    required this.answer,
    required this.revealed,
    required this.onFlip,
  });

  final String course, topic, question, answer;
  final bool revealed;
  final VoidCallback? onFlip;

  @override
  Widget build(BuildContext context) {
    Widget face(bool back) => _PamphletFace(
      course: course,
      topic: topic,
      text: back ? answer : question,
      back: back,
      onFlip: onFlip,
    );
    if (sprintReducedMotion(context)) return face(revealed);
    final front = face(false);
    final back = face(true);
    return AnimatedSize(
      duration: const Duration(milliseconds: 180),
      alignment: Alignment.topCenter,
      curve: Curves.easeOut,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: revealed ? 1.0 : 0.0),
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeInOut,
        builder: (context, turn, _) {
          final answerSide = turn >= .5;
          final angle = (turn - (answerSide ? 1 : 0)) * math.pi;
          return Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()..setEntry(3, 2, .001)..rotateY(angle),
            child: answerSide ? back : front,
          );
        },
      ),
    );
  }
}

class _PamphletFace extends StatelessWidget {
  const _PamphletFace({required this.course, required this.topic,
    required this.text, required this.back, required this.onFlip});

  final String course, topic, text;
  final bool back;
  final VoidCallback? onFlip;

  static const _corners = BorderRadius.only(
    topLeft: Radius.circular(6), bottomLeft: Radius.circular(6),
    topRight: Radius.circular(21), bottomRight: Radius.circular(21),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final cover = dark ? const Color(0xff092e25) : sprintGreen;
    final paper = dark ? const Color(0xff1d2c27) : const Color(0xfffff9e9);
    final ink = back && !dark ? sprintGreen : const Color(0xfffffbef);
    final accent = back && !dark ? const Color(0xff705013) : sprintGold;
    final action = back ? 'Show question' : 'Reveal answer';

    return Stack(children: [
      for (final edge in [7.0, 4.0])
        Positioned.fill(
          left: edge,
          top: edge,
          right: 8 - edge,
          bottom: 8 - edge,
          child: DecoratedBox(decoration: BoxDecoration(
            color: paper,
            borderRadius: _corners,
            border: Border.all(color: dark ? const Color(0xff506356) : const Color(0xffd2bc89)),
          )),
        ),
      Padding(
        padding: const EdgeInsets.only(right: 8, bottom: 8),
        child: Material(
          color: back ? paper : cover,
          shape: const RoundedRectangleBorder(borderRadius: _corners),
          clipBehavior: Clip.antiAlias,
          child: Semantics(
            button: onFlip != null,
            hint: onFlip == null ? null : action,
            child: InkWell(
              onTap: onFlip,
              child: Stack(children: [
                Positioned.fill(right: null, child: SizedBox(width: 10, child: ColoredBox(
                  color: back ? accent.withValues(alpha: .26) : sprintGold,
                ))),
                Padding(
                  padding: const EdgeInsets.fromLTRB(28, 20, 18, 17),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 224),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text(course, style: theme.textTheme.headlineMedium?.copyWith(
                        color: ink, fontWeight: FontWeight.w900, letterSpacing: 1,
                      )),
                      if (topic.isNotEmpty) Text(topic, style: theme.textTheme.bodyMedium?.copyWith(color: ink)),
                      const SizedBox(height: 12),
                      Divider(height: 16, color: accent.withValues(alpha: .46)),
                      Text(back ? 'Answer' : 'Question', style: theme.textTheme.labelLarge?.copyWith(
                        color: accent, fontWeight: FontWeight.w800,
                      )),
                      const SizedBox(height: 6),
                      Semantics(
                        liveRegion: back,
                        child: Text(text, style: theme.textTheme.bodyLarge?.copyWith(color: ink, height: 1.48)),
                      ),
                      const SizedBox(height: 16),
                      if (onFlip != null) Row(children: [
                        Icon(Icons.flip_rounded, color: accent, size: 20),
                        const SizedBox(width: 8),
                        Expanded(child: Text(action, style: theme.textTheme.labelLarge?.copyWith(color: ink))),
                      ]),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    ]);
  }
}
