import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show OrdinalSortKey;
import 'package:flutter/services.dart';

import '../core/green_glass.dart';

enum GlassDockTab {
  home('Home', Icons.home_outlined),
  courses('Courses', Icons.menu_book_outlined),
  study('Study', Icons.school_rounded),
  timetable('Timetable', Icons.calendar_month_outlined),
  account('Account', Icons.person_outline_rounded);

  const GlassDockTab(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// A floating dock that takes its surface and ink from the current page.
class GlassDock extends StatelessWidget {
  const GlassDock(
      {required this.selected,
      required this.onSelected,
      this.translucent = false,
      super.key});

  final GlassDockTab? selected;
  final ValueChanged<GlassDockTab> onSelected;
  final bool translucent;

  static const _deckTop = 21.0;
  static const _studyWidth = 74.0;

  static double _height(BuildContext context) =>
      83.0 +
      math.max(0.0, MediaQuery.textScalerOf(context).scale(10) * 1.12 - 11.2);

  static double scrollInset(BuildContext context) =>
      _height(context) +
      math.max(6.0, MediaQuery.viewPaddingOf(context).bottom);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final motion = !MediaQuery.disableAnimationsOf(context);
    final labelStyle = theme.textTheme.labelSmall!.copyWith(
      fontSize: 10,
      height: 1.12,
      fontWeight: FontWeight.w700,
      letterSpacing: 0,
    );
    final backdrop =
        GreenGlass.of(context)?.bottom ?? theme.colorScheme.surface;

    Widget item(GlassDockTab tab) => FocusTraversalOrder(
          order: NumericFocusOrder(tab.index.toDouble()),
          child: _DockItem(
            tab: tab,
            selected: tab == selected,
            motion: motion,
            labelStyle: labelStyle,
            onTap: () {
              if (tab != selected) unawaited(HapticFeedback.selectionClick());
              onSelected(tab);
            },
          ),
        );

    Widget sideItem(GlassDockTab tab) => Expanded(
          child: Padding(
              padding: const EdgeInsets.only(top: _deckTop), child: item(tab)),
        );

    final dock = SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(10, 0, 10, 6),
      child: SizedBox(
        height: _height(context),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (translucent)
              IgnorePointer(
                  child: ClipPath(
                clipper: const _DockClipper(),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 11, sigmaY: 11),
                  child: const SizedBox.expand(),
                ),
              )),
            IgnorePointer(
                child: CustomPaint(
                    painter: _DockPainter(
              top: Color.lerp(
                      scheme.surface,
                      dark ? scheme.primaryContainer : Colors.white,
                      dark ? .30 : .60)!
                  .withValues(alpha: translucent ? .83 : 1),
              bottom: Color.lerp(backdrop, scheme.surface, dark ? .18 : .39)!
                  .withValues(alpha: translucent ? .89 : 1),
              lightEdge: dark ? const Color(0xff397055) : Colors.white,
              darkEdge: scheme.outlineVariant,
              shadow: dark ? const Color(0x90121e17) : const Color(0x50364f44),
            ))),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9),
              child: FocusTraversalGroup(
                policy: OrderedTraversalPolicy(),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    sideItem(GlassDockTab.home),
                    sideItem(GlassDockTab.courses),
                    SizedBox(
                        width: _studyWidth, child: item(GlassDockTab.study)),
                    sideItem(GlassDockTab.timetable),
                    sideItem(GlassDockTab.account),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return translucent ? dock : ColoredBox(color: backdrop, child: dock);
  }
}

class _DockItem extends StatefulWidget {
  const _DockItem({
    required this.tab,
    required this.selected,
    required this.motion,
    required this.labelStyle,
    required this.onTap,
  });

  final GlassDockTab tab;
  final bool selected;
  final bool motion;
  final TextStyle labelStyle;
  final VoidCallback onTap;

  @override
  State<_DockItem> createState() => _DockItemState();
}

class _DockItemState extends State<_DockItem> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final hero = widget.tab == GlassDockTab.study;
    final active = widget.selected;
    final scheme = Theme.of(context).colorScheme;
    final ink = active ? scheme.primary : scheme.onSurfaceVariant;
    final duration =
        widget.motion ? const Duration(milliseconds: 180) : Duration.zero;
    final scale = widget.motion && _pressed ? (hero ? .9 : .93) : 1.0;
    final lift = widget.motion && active && !_pressed ? -.10 : 0.0;
    final icon = Icon(
      widget.tab.icon,
      size: hero ? 25 : 21,
      color: hero ? const Color(0xfff7fffa) : ink,
    );

    return Semantics(
      container: true,
      label: widget.tab.label,
      button: true,
      selected: active,
      sortKey: OrdinalSortKey(widget.tab.index.toDouble()),
      onTap: widget.onTap,
      child: ExcludeSemantics(
        child: Tooltip(
          message: widget.tab.label,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(25),
              enableFeedback: false,
              splashFactory: widget.motion ? null : NoSplash.splashFactory,
              highlightColor: widget.motion
                  ? scheme.primary.withValues(alpha: .07)
                  : Colors.transparent,
              focusColor: scheme.primary.withValues(alpha: .14),
              splashColor: scheme.primary.withValues(alpha: .12),
              onTap: widget.onTap,
              onHighlightChanged: (value) {
                if (_pressed != value) setState(() => _pressed = value);
              },
              child: Column(
                mainAxisAlignment:
                    hero ? MainAxisAlignment.end : MainAxisAlignment.center,
                children: [
                  AnimatedSlide(
                    offset: Offset(0, hero ? 0 : lift),
                    duration: duration,
                    curve: Curves.easeOutCubic,
                    child: AnimatedScale(
                      scale: scale,
                      duration: duration,
                      curve: _pressed ? Curves.easeOut : Curves.easeOutBack,
                      child: hero
                          ? AnimatedContainer(
                              duration: duration,
                              width: 53,
                              height: 53,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: active
                                      ? const [
                                          Color(0xff58b98a),
                                          Color(0xff067049),
                                          Color(0xff064b37)
                                        ]
                                      : const [
                                          Color(0xff4da77e),
                                          Color(0xff197657),
                                          Color(0xff104a38)
                                        ],
                                  stops: const [0, .57, 1],
                                ),
                                border: Border.all(
                                  color: active
                                      ? const Color(0xffb0f5cd)
                                      : const Color(0x82c7f8df),
                                  width: active ? 1.5 : 1,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: active
                                        ? const Color(0x8834ae79)
                                        : const Color(0x5525674b),
                                    blurRadius: active ? 13 : 9,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: Center(child: icon),
                            )
                          : AnimatedContainer(
                              duration: duration,
                              curve: Curves.easeOutCubic,
                              width: 42,
                              height: 27,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(20),
                                color: active
                                    ? scheme.primaryContainer
                                    : Colors.transparent,
                              ),
                              child: Center(child: icon),
                            ),
                    ),
                  ),
                  SizedBox(height: hero ? 5 : 3),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: AnimatedDefaultTextStyle(
                      duration: duration,
                      style: widget.labelStyle.copyWith(color: ink),
                      child: Text(
                        widget.tab.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  AnimatedContainer(
                    duration: duration,
                    curve: Curves.easeOutCubic,
                    width: active ? 11 : 0,
                    height: 2,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(2),
                      color: scheme.primary,
                    ),
                  ),
                  if (hero) const SizedBox(height: 3),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DockPainter extends CustomPainter {
  const _DockPainter(
      {required this.top,
      required this.bottom,
      required this.lightEdge,
      required this.darkEdge,
      required this.shadow});
  final Color top, bottom, lightEdge, darkEdge, shadow;

  @override
  void paint(Canvas canvas, Size size) {
    final deck = _dockPath(size);
    canvas.drawShadow(deck, shadow, 5, false);
    final bounds = deck.getBounds();
    canvas.drawPath(
      deck,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [this.top, this.bottom],
        ).createShader(bounds),
    );
    canvas.drawPath(
      deck,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [lightEdge, darkEdge],
        ).createShader(bounds)
        ..style = PaintingStyle.stroke
        ..strokeWidth = .9,
    );
  }

  @override
  bool shouldRepaint(covariant _DockPainter oldDelegate) =>
      oldDelegate.top != top ||
      oldDelegate.bottom != bottom ||
      oldDelegate.lightEdge != lightEdge ||
      oldDelegate.darkEdge != darkEdge ||
      oldDelegate.shadow != shadow;
}

class _DockClipper extends CustomClipper<Path> {
  const _DockClipper();
  @override
  Path getClip(Size size) => _dockPath(size);
  @override
  bool shouldReclip(_DockClipper oldClipper) => false;
}

Path _dockPath(Size size) {
  const top = GlassDock._deckTop, radius = 28.0, left = .5;
  final middle = size.width / 2,
      bottom = size.height - 1,
      right = size.width - .5;
  return Path()
    ..moveTo(left + radius, top)
    ..lineTo(middle - 53, top)
    ..cubicTo(middle - 36, top, middle - 36, top + 17, middle - 30, top + 25)
    ..cubicTo(
        middle - 15, top + 46, middle + 15, top + 46, middle + 30, top + 25)
    ..cubicTo(middle + 36, top + 17, middle + 36, top, middle + 53, top)
    ..lineTo(right - radius, top)
    ..quadraticBezierTo(right, top, right, top + radius)
    ..lineTo(right, bottom - radius)
    ..quadraticBezierTo(right, bottom, right - radius, bottom)
    ..lineTo(left + radius, bottom)
    ..quadraticBezierTo(left, bottom, left, bottom - radius)
    ..lineTo(left, top + radius)
    ..quadraticBezierTo(left, top, left + radius, top)
    ..close();
}
