import 'dart:math' as math;

import 'package:flutter/material.dart';

enum CoachMood { idle, speaking, thinking, encouraging, celebrating }

/// An original green book character drawn locally, with no bitmap or animation runtime.
class StudyCoachAvatar extends StatefulWidget {
  const StudyCoachAvatar({super.key, required this.mood, required this.reducedMotion});
  final CoachMood mood;
  final bool reducedMotion;

  @override
  State<StudyCoachAvatar> createState() => _StudyCoachAvatarState();
}

class _StudyCoachAvatarState extends State<StudyCoachAvatar> with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(vsync: this, duration: const Duration(seconds: 2));

  @override
  void initState() {
    super.initState();
    _animate();
  }

  @override
  void didUpdateWidget(StudyCoachAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mood != widget.mood || oldWidget.reducedMotion != widget.reducedMotion) _animate();
  }

  void _animate() {
    if (widget.reducedMotion) {
      _motion.stop();
      _motion.value = 0;
      return;
    }
    _motion.duration = switch (widget.mood) {
      CoachMood.speaking => const Duration(milliseconds: 800),
      CoachMood.celebrating => const Duration(milliseconds: 1100),
      _ => const Duration(milliseconds: 2250),
    };
    _motion.repeat();
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: CustomPaint(
        size: const Size(108, 100),
        painter: _CoachIllustration(_motion, widget.mood, widget.reducedMotion),
      ),
    ),
  );
}

class _CoachIllustration extends CustomPainter {
  _CoachIllustration(this.animation, this.mood, this.reduced) : super(repaint: animation);
  final Animation<double> animation;
  final CoachMood mood;
  final bool reduced;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 108, size.height / 100);
    final wave = reduced ? 0.0 : math.sin(animation.value * math.pi * 2);
    final paint = Paint()..isAntiAlias = true;
    void fill(Color color, void Function(Paint) draw) {
      paint.color = color;
      paint.style = PaintingStyle.fill;
      draw(paint);
    }

    const green = Color(0xff146749);
    const deep = Color(0xff0a432f);
    const gold = Color(0xfff2c653);
    const paper = Color(0xffe7f5db);
    fill(const Color(0xffe5f3dd), (p) => canvas.drawCircle(const Offset(54, 48), 43, p));
    fill(const Color(0x1d0a432f), (p) => canvas.drawOval(const Rect.fromLTWH(23, 83, 62, 8), p));
    final bounce = mood == CoachMood.celebrating ? -8 * wave.abs() : -2.2 * wave;
    canvas.translate(54, 48 + bounce);
    canvas.rotate((mood == CoachMood.thinking ? 0.10 : 0.018) * (reduced ? 1 : wave));
    canvas.translate(-54, -48);
    fill(deep, (p) => canvas.drawRRect(RRect.fromLTRBR(24, 20, 83, 78, const Radius.circular(12)), p));
    fill(paper, (p) => canvas.drawRRect(RRect.fromLTRBR(29, 43, 81, 73, const Radius.circular(8)), p));
    fill(green, (p) => canvas.drawRRect(RRect.fromLTRBR(23, 19, 79, 67, const Radius.circular(11)), p));
    fill(const Color(0xff2c916b), (p) => canvas.drawRRect(RRect.fromLTRBR(25, 24, 29, 65, const Radius.circular(3)), p));
    final ribbon = Path()..moveTo(63, 18)..lineTo(71, 18)..lineTo(71, 32)..lineTo(67, 29)..lineTo(63, 32)..close();
    fill(gold, (p) => canvas.drawPath(ribbon, p));
    final gaze = mood == CoachMood.thinking ? 2.0 : 0.0;
    for (final x in [42.0, 61.0]) {
      fill(paper, (p) => canvas.drawOval(Rect.fromCenter(center: Offset(x + gaze, 40), width: 5.8,
        height: !reduced && animation.value > .91 && mood != CoachMood.speaking ? 1.8 : 8.4), p));
    }
    if (mood == CoachMood.speaking || mood == CoachMood.thinking) {
      final open = mood == CoachMood.speaking ? 3.5 + wave.abs() * 4.5 : 3.0;
      fill(paper, (p) => canvas.drawOval(Rect.fromCenter(center: const Offset(51.5, 52), width: 9, height: open), p));
    } else {
      final smile = Path()..moveTo(45, 50)..quadraticBezierTo(51.5, mood == CoachMood.celebrating ? 65 : 58, 58, 50);
      paint.color = paper;
      paint.style = PaintingStyle.stroke;
      paint.strokeWidth = 2.4;
      paint.strokeCap = StrokeCap.round;
      canvas.drawPath(smile, paint);
    }
    if (mood == CoachMood.celebrating || mood == CoachMood.encouraging) {
      for (final position in [const Offset(88, 27), const Offset(18, 47)]) {
        final y = position.dy + 2 * wave;
        final x = position.dx;
        final glint = Path()..moveTo(x, y - 6)..lineTo(x + 2, y - 2)..lineTo(x + 6, y)
          ..lineTo(x + 2, y + 2)..lineTo(x, y + 6)..lineTo(x - 2, y + 2)..lineTo(x - 6, y)..lineTo(x - 2, y - 2)..close();
        fill(gold, (p) => canvas.drawPath(glint, p));
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CoachIllustration oldDelegate) => mood != oldDelegate.mood || reduced != oldDelegate.reduced;
}
