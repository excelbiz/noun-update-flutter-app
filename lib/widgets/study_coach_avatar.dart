import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/appearance.dart';

enum CoachMood { idle, speaking, thinking, encouraging, celebrating }

/// Timi is drawn and animated locally, including on an offline lesson.
class StudyCoachAvatar extends StatefulWidget {
  const StudyCoachAvatar({super.key, required this.mood, this.size = 112, this.reducedMotion = false});
  final CoachMood mood;
  final double size;
  final bool reducedMotion;

  @override
  State<StudyCoachAvatar> createState() => _StudyCoachAvatarState();
}

class _StudyCoachAvatarState extends State<StudyCoachAvatar> with SingleTickerProviderStateMixin {
  late final AnimationController _animation = AnimationController(vsync: this);
  bool _reduced = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _configure();
  }

  @override
  void didUpdateWidget(StudyCoachAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mood != widget.mood || oldWidget.reducedMotion != widget.reducedMotion) _configure();
  }

  void _configure() {
    _reduced = widget.reducedMotion || MediaQuery.disableAnimationsOf(context) ||
        Appearance.instance.reducedMotion || Appearance.instance.performanceMode;
    if (_reduced) {
      _animation.stop();
      _animation.value = 0;
      return;
    }
    _animation.duration = switch (widget.mood) {
      CoachMood.speaking => const Duration(milliseconds: 690),
      CoachMood.celebrating => const Duration(milliseconds: 1120),
      _ => const Duration(milliseconds: 2900),
    };
    if (widget.mood == CoachMood.speaking) {
      _animation.repeat();
    } else {
      _animation.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(child: RepaintBoundary(
    child: CustomPaint(size: Size.square(widget.size), painter: _TimiPainter(_animation, widget.mood, _reduced)),
  ));
}

class _TimiPainter extends CustomPainter {
  _TimiPainter(this.animation, this.mood, this.reduced) : super(repaint: animation);
  final Animation<double> animation;
  final CoachMood mood;
  final bool reduced;

  static const _ink = Color(0xff123e34);
  static const _leaf = Color(0xff32a77c);
  static const _deep = Color(0xff18765d);
  static const _lime = Color(0xffb7e2ab);
  static const _cream = Color(0xfffff4d6);
  static const _gold = Color(0xffffca59);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..isAntiAlias = true;
    void shape(Color color, Path path) => canvas.drawPath(path, paint..color = color);
    void oval(Color color, double left, double top, double width, double height) =>
      canvas.drawOval(Rect.fromLTWH(left, top, width, height), paint..color = color);
    void round(Color color, double left, double top, double width, double height, double radius) => canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(left, top, width, height), Radius.circular(radius)), paint..color = color);
    final beat = reduced ? 0.0 : math.sin(animation.value * math.pi * 2);
    final win = mood == CoachMood.celebrating;
    final thinking = mood == CoachMood.thinking;
    final speaking = mood == CoachMood.speaking;
    canvas.save();
    canvas.scale(size.width / 160, size.height / 160);
    oval(const Color(0x19203325), 35, 139, 87, 10);
    oval(const Color(0x24a7e8aa), 21, 10, 123, 123);

    if (win || speaking || mood == CoachMood.encouraging) {
      for (final (x, y, scale) in [(27.0, 38.0, 1.2),(135.0, 52.0, .9),(130.0, 104.0, .7)]) {
        canvas.save();
        canvas.translate(x, y + beat * 4);
        canvas.scale(scale);
        shape(_gold, Path()..moveTo(0, -7)..lineTo(2, -2)..lineTo(7, 0)..lineTo(2, 2)
          ..lineTo(0, 7)..lineTo(-2, 2)..lineTo(-7, 0)..lineTo(-2, -2)..close());
        canvas.restore();
      }
    }

    canvas.translate(0, win ? -beat.abs()*9 : -beat*2.8);
    if (thinking) {
      canvas.translate(81, 76);
      canvas.rotate(-.10 + .03 * beat);
      canvas.translate(-81, -76);
    }
    shape(_deep, Path()..moveTo(49, 101)..cubicTo(30, 108, 20, 124, 26, 130)
      ..quadraticBezierTo(33, 132, 58, 121)..close());
    shape(_leaf, Path()..moveTo(50, 100)..cubicTo(25, 100, 13, 109, 14, 115)
      ..quadraticBezierTo(25, 124, 59, 111)..close());
    shape(_deep, Path()..moveTo(53, 105)..cubicTo(44, 114, 39, 136, 46, 137)
      ..quadraticBezierTo(56, 141, 73, 117)..close());
    round(const Color(0xffdc873e), 61, 126, 19, 15, 7);
    round(const Color(0xffdc873e), 93, 126, 20, 15, 7);
    round(_gold, 64, 128, 21, 10, 5);
    round(_gold, 97, 128, 20, 10, 5);
    oval(_deep, 43, 66, 80, 70);
    oval(_leaf, 47, 52, 76, 77);
    oval(_lime, 64, 74, 54, 51);
    shape(_deep, Path()..moveTo(67, 41)..cubicTo(41, 34, 25, 20, 37, 13)
      ..cubicTo(45, 10, 55, 22, 61, 21)..cubicTo(53, 7, 59, 0, 67, 4)
      ..cubicTo(76, 9, 83, 22, 86, 33)..close());
    shape(const Color(0xff63c994), Path()..moveTo(72, 36)..cubicTo(50, 33, 41, 24, 43, 20)
      ..cubicTo(50, 16, 64, 34, 70, 29)..cubicTo(62, 15, 63, 11, 67, 12)..lineTo(83, 32)..close());
    oval(_leaf, 42, 29, 87, 61);
    oval(const Color(0xff6fcb98), 50, 27, 78, 56);
    shape(_cream, Path()..moveTo(56, 62)..cubicTo(59, 41, 74, 43, 82, 54)
      ..cubicTo(95, 41, 115, 42, 120, 63)..cubicTo(121, 82, 95, 98, 72, 86)
      ..quadraticBezierTo(54, 81, 56, 62)..close());
    final blinking = !reduced && !speaking && animation.value > .91;
    for (final x in [73.0, 105.0]) {
      if (win) {
        canvas.drawPath(Path()..moveTo(x-6, 64)..quadraticBezierTo(x, 55, x+6, 64),
          paint..color = _ink..style = PaintingStyle.stroke..strokeWidth = 3.2..strokeCap = StrokeCap.round);
        paint.style = PaintingStyle.fill;
      } else {
        oval(_ink, x-4+(thinking?2:0), 58, 8, blinking?2.5:11);
        if (!blinking) oval(Colors.white, x-2+(thinking?2:0), 59, 2.5, 3.5);
      }
    }
    oval(const Color(0xffe7a677), 62, 72, 9, 4);
    oval(const Color(0xffe7a677), 109, 72, 9, 4);
    final open = speaking ? 5 + 5 * beat.abs() : 3.0;
    oval(const Color(0xffa95432), 80, 73, 18, open);
    shape(_gold, Path()..moveTo(78, 70)..quadraticBezierTo(88, 60, 99, 70)
      ..quadraticBezierTo(100, 77, 88, 77)..quadraticBezierTo(82, 76, 78, 70)..close());
    oval(const Color(0xffffe8a0), 85, 67, 9, 3);

    canvas.save();
    canvas.translate(58, 94);
    canvas.rotate(win ? -.48 + .16 * beat : -.10 - .085 * beat);
    shape(_deep, Path()..moveTo(3, -9)..cubicTo(-8, -19, -20, -7, -16, 6)
      ..quadraticBezierTo(-12, 23, 11, 22)..quadraticBezierTo(24, 12, 16, 3)..close());
    shape(_leaf, Path()..moveTo(1, -7)..cubicTo(-8, -13, -14, -6, -12, 5)
      ..quadraticBezierTo(-8, 18, 9, 17)..lineTo(13, 11)..quadraticBezierTo(3, 13, 1, -7)..close());
    canvas.restore();
    round(_ink, 83, 102, 34, 24, 4);
    shape(const Color(0xfffaf0bb), Path()..moveTo(87, 107)..quadraticBezierTo(94, 104, 100, 108)
      ..quadraticBezierTo(107, 103, 113, 107)..lineTo(113, 120)..quadraticBezierTo(106, 119, 100, 122)
      ..quadraticBezierTo(94, 119, 87, 120)..close());
    round(const Color(0xffe7a536), 99, 107, 1.8, 13.7, 1);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TimiPainter oldDelegate) => mood != oldDelegate.mood || reduced != oldDelegate.reduced;
}
