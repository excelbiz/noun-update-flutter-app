import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'study_sprint_ui.dart';

/// Dara waves in the notebook and responds to saved answers with a dance or a sympathetic nod.
class StudyReviewTurtle extends StatefulWidget {
  const StudyReviewTurtle({super.key, this.size = 104, this.celebrating = false, this.disappointed = false})
    : assert(!celebrating || !disappointed);

  final double size;
  final bool celebrating, disappointed;

  @override
  State<StudyReviewTurtle> createState() => _StudyReviewTurtleState();
}

class _StudyReviewTurtleState extends State<StudyReviewTurtle> with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(vsync: this);
  bool? _reducedMotion;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateMotion();
  }

  @override
  void didUpdateWidget(StudyReviewTurtle oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updateMotion(restart: widget.celebrating != oldWidget.celebrating || widget.disappointed != oldWidget.disappointed);
  }

  void _updateMotion({bool restart = false}) {
    final reducedMotion = sprintReducedMotion(context);
    if (_reducedMotion == reducedMotion && !restart) return;
    _reducedMotion = reducedMotion;
    if (reducedMotion) {
      _motion.value = 1;
    } else {
      _motion.duration = Duration(milliseconds: widget.celebrating ? 1540 : widget.disappointed ? 1240 : 820);
      _motion.forward(from: 0);
    }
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
        size: Size.square(widget.size),
        painter: _DaraPainter(_motion, celebrating: widget.celebrating, disappointed: widget.disappointed),
      ),
    ),
  );
}

class _DaraPainter extends CustomPainter {
  _DaraPainter(this.motion, {required this.celebrating, required this.disappointed}) : super(repaint: motion);

  final Animation<double> motion;
  final bool celebrating, disappointed;

  static const _ink = Color(0xff184b39);
  static const _leaf = Color(0xff5fb98c);
  static const _mint = Color(0xffb3e7af);
  static const _shell = Color(0xffa46422);
  static const _gold = Color(0xffffc655);
  static const _cream = Color(0xffffefb8);

  @override
  void paint(Canvas canvas, Size size) {
    final brush = Paint();
    void oval(Color color, double x, double y, double width, double height) =>
        canvas.drawOval(Rect.fromLTWH(x, y, width, height), brush..color = color);
    void shape(Color color, Path path) => canvas.drawPath(path, brush..color = color);
    void line(Color color, double width, Path path) {
      canvas.drawPath(path, brush..color = color..style = PaintingStyle.stroke
        ..strokeWidth = width..strokeCap = StrokeCap.round);
      brush.style = PaintingStyle.fill;
    }

    final phase = motion.value;
    final lift = math.sin(phase * math.pi);
    final wave = lift * math.sin(phase * math.pi * 4);
    final dance = lift * math.sin((phase * 6 - .32) * math.pi);
    final lookUp = Curves.easeInOut.transform(((phase - .38) / .57).clamp(0.0, 1.0).toDouble());
    final duck = disappointed ? .55 + (1 - lookUp) * lift * .65 : 0.0;
    canvas.save();
    canvas.scale(size.width / 144, size.height / 144);
    oval(const Color(0x3576cda5), 11, 13, 122, 117);
    oval(const Color(0x263a3927), 19, 115, 110, 8);
    canvas.translate(celebrating ? dance * 7 : 0, celebrating ? -dance.abs() * 14 : duck * 3 - lift * 3);
    if (celebrating || disappointed) {
      canvas.translate(73, 97);
      canvas.rotate(celebrating ? dance * -.14 : .07 * duck);
      canvas.translate(-73, -97);
    }

    // The tail, belly and feet sit beneath the shell.
    shape(_leaf, Path()..moveTo(31, 96)..quadraticBezierTo(18, 99, 8, 88)
      ..quadraticBezierTo(7, 104, 31, 105)..close());
    oval(_ink, 27, 85, 92, 27);
    oval(_leaf, 32, 86, 83, 21);
    final step = celebrating ? dance * 7 : 0.0;
    oval(_ink, 24, 99 + step, 31, 18);
    oval(_leaf, 27, 99 + step, 26, 14);
    oval(_ink, 70, 102 - step, 30, 17);
    oval(_mint, 73, 102 - step, 25, 12);
    if (celebrating) oval(_mint, 21, 78 - step, 20, 10);

    shape(_shell, Path()..moveTo(15, 97)..cubicTo(15, 69, 32, 47, 57, 47)
      ..cubicTo(83, 46, 101, 65, 103, 92)..quadraticBezierTo(72, 110, 15, 97)..close());
    shape(_gold, Path()..moveTo(20, 92)..cubicTo(22, 68, 36, 51, 58, 51)
      ..cubicTo(79, 51, 94, 66, 97, 89)..quadraticBezierTo(65, 101, 20, 92)..close());
    shape(const Color(0xffe39a37), Path()..moveTo(34, 71)..lineTo(51, 61)
      ..lineTo(71, 66)..lineTo(77, 81)..lineTo(61, 94)..lineTo(40, 88)..close());
    shape(_cream, Path()..moveTo(43, 72)..lineTo(53, 66)..lineTo(67, 70)
      ..lineTo(71, 79)..lineTo(59, 88)..lineTo(46, 84)..close());
    shape(_ink, Path()..moveTo(51, 81)..quadraticBezierTo(53, 71, 65, 73)
      ..quadraticBezierTo(62, 82, 51, 81)..close());

    // Dara peeks out of the shell as the encouragement appears.
    canvas.save();
    canvas.translate(107 - duck * 8, 80 + duck * 9);
    canvas.rotate(celebrating ? -.15 * lift + .10 * dance : disappointed ? .18 * duck : .06 * wave);
    canvas.translate(-107, -80);
    oval(_ink, 83, 40, 53, 57);
    oval(_leaf, 86, 42, 48, 51);
    oval(_mint, 92, 47, 41, 40);
    final blinking = phase > .70 && phase < .81;
    for (final x in [105.0, 123.0]) {
      if (celebrating) {
        line(_ink, 2.7, Path()..moveTo(x - 4, 67)..quadraticBezierTo(x, 60, x + 4, 67));
      } else {
        final eyeY = 62 + duck * 2;
        oval(_ink, x - 3, eyeY, 6, blinking ? 2.5 : disappointed ? 7.5 : 9);
        if (!blinking) oval(Colors.white, x - 1.8, eyeY + 1, 2, 2.6);
        if (disappointed) {
          final slope = x < 110 ? -1 : 1;
          line(_ink, 2, Path()..moveTo(x - 4, 60 - slope * 2)..quadraticBezierTo(x, 58, x + 4, 60 + slope * 2));
        }
      }
    }
    oval(const Color(0xffe99c72), 98, 73, 8, 3.5);
    oval(const Color(0xffe99c72), 124, 73, 7, 3.5);
    if (disappointed) {
      line(_ink, 2.2, Path()..moveTo(108, 80)..quadraticBezierTo(114, 73, 120, 80));
    } else if (celebrating) {
      shape(_ink, Path()..moveTo(106, 74)..quadraticBezierTo(114, 79, 123, 72)
        ..quadraticBezierTo(119, 89 + dance.abs() * 3, 110, 84)..close());
      oval(const Color(0xffe99c72), 110, 80, 8, 4.5);
    } else {
      shape(_ink, Path()..moveTo(108, 75)..quadraticBezierTo(114, 77, 120, 74)
        ..quadraticBezierTo(116, 84, 109, 79)..close());
    }
    canvas.restore();

    canvas.save();
    canvas.translate(93, 99 - (celebrating ? 7 * lift : 0));
    canvas.rotate(celebrating ? -.54 - dance * .7 : -lift * .65 + wave * .24 + duck * .32);
    oval(_ink, -6, -5, 29, 18);
    oval(_leaf, -5, -4, 26, 14);
    canvas.restore();

    if (celebrating) {
      for (final center in [const Offset(31, 35), const Offset(72, 26), const Offset(124, 27)]) {
        final y = center.dy - lift * 3;
        shape(_gold, Path()..moveTo(center.dx, y - 7)..lineTo(center.dx + 2, y - 2)
          ..lineTo(center.dx + 7, y)..lineTo(center.dx + 2, y + 2)..lineTo(center.dx, y + 7)
          ..lineTo(center.dx - 2, y + 2)..lineTo(center.dx - 7, y)..lineTo(center.dx - 2, y - 2)..close());
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DaraPainter oldDelegate) => celebrating != oldDelegate.celebrating ||
      disappointed != oldDelegate.disappointed;
}
