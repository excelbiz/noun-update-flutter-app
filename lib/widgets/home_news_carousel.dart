import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/green_glass.dart';
import '../core/published_updates.dart';
import 'published_story.dart';

const homeMastheadColor = Color(0xff06432a);

/// The Home masthead and the featured stories share one continuous silhouette.
/// The post photo extends behind the gold edge, with readable glass over its left side.
class HomeNewsCarousel extends StatefulWidget {
  const HomeNewsCarousel({
    super.key,
    required this.greeting,
    required this.firstName,
    required this.subtitle,
    required this.posts,
    required this.onRead,
    required this.onAll,
    required this.empty,
  });

  final String greeting, subtitle;
  final String? firstName;
  final List<PublishedPost> posts;
  final ValueChanged<PublishedPost> onRead;
  final VoidCallback onAll;
  final Widget empty;

  @override
  State<HomeNewsCarousel> createState() => _HomeNewsCarouselState();
}

class _HomeNewsCarouselState extends State<HomeNewsCarousel> {
  final _pages = PageController(keepPage: false);
  int _index = 0;

  @override
  void didUpdateWidget(HomeNewsCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_index == 0) return;
    final oldKey =
        _index < oldWidget.posts.length ? oldWidget.posts[_index].key : null;
    final nextIndex = widget.posts.indexWhere((post) => post.key == oldKey);
    final next = math.max(0, nextIndex);
    if (next == _index) return;
    _index = next;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pages.hasClients && _index == next)
        _pages.jumpToPage(next);
    });
  }

  void _show(int index) {
    if (!_pages.hasClients || index < 0 || index >= widget.posts.length) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(index);
    } else {
      _pages.animateToPage(index,
          duration: const Duration(milliseconds: 270),
          curve: Curves.easeOutCubic);
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Widget _controls(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final count = widget.posts.length;
    final motion = !MediaQuery.disableAnimationsOf(context);
    return Row(
      children: [
        const SizedBox(width: 54),
        Expanded(
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (count > 1)
              _stepIcon('Previous update', Icons.chevron_left_rounded,
                  _index > 0 ? () => _show(_index - 1) : null),
            for (var page = 0; page < count; page++)
              Semantics(
                selected: page == _index,
                child: Tooltip(
                  message: 'Update ${page + 1} of $count',
                  child: InkResponse(
                    onTap: () => _show(page),
                    radius: 21,
                    child: SizedBox(
                      width: 40,
                      height: 44,
                      child: Center(
                        child: AnimatedContainer(
                          duration: motion
                              ? const Duration(milliseconds: 180)
                              : Duration.zero,
                          curve: Curves.easeOut,
                          width: page == _index ? 22 : 9,
                          height: 8,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            color:
                                page == _index ? null : scheme.outlineVariant,
                            gradient: page != _index
                                ? null
                                : scheme.brightness == Brightness.dark
                                    ? const LinearGradient(colors: [
                                        Color(0xff48d586),
                                        Color(0xff23895c)
                                      ])
                                    : greenGlassButtonGradient,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (count > 1)
              _stepIcon('Next update', Icons.chevron_right_rounded,
                  _index + 1 < count ? () => _show(_index + 1) : null),
          ]),
        ),
        SizedBox(
          width: 54,
          child: IconButton(
            tooltip: 'See all updates',
            onPressed: widget.onAll,
            color: scheme.primary,
            icon: const Icon(Icons.view_agenda_outlined, size: 18),
          ),
        ),
      ],
    );
  }

  Widget _stepIcon(String label, IconData icon, VoidCallback? onPressed) =>
      IconButton(
        tooltip: label,
        onPressed: onPressed,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        style: IconButton.styleFrom(
          minimumSize: const Size(44, 44),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        icon: Icon(icon, size: 19),
      );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          final theme = Theme.of(context);
          final scheme = theme.colorScheme;
          final dark = scheme.brightness == Brightness.dark;
          final width = box.maxWidth;
          final textScaler = MediaQuery.textScalerOf(context);
          const inset = 13.0;
          const textInset = 14.0;
          final mastCopyWidth = width * .68 - 16;
          final subtitleWidth = width * .55;
          final cardWidth = width - inset * 2;
          final largeText = textScaler.scale(16) / 16;
          final textWidth = (cardWidth - 2 * textInset) *
              (largeText > 1.8
                  ? .94
                  : largeText > 1.2
                      ? .76
                      : width < 350
                          ? .66
                          : .61);
          final mastTitle = theme.textTheme.headlineSmall!.copyWith(
            color: const Color(0xfff7fffa),
            fontWeight: FontWeight.w800,
            fontSize: width < 350 ? 22 : 25,
            height: 1.06,
            letterSpacing: -.35,
          );
          final mastSubtitle = theme.textTheme.bodySmall!.copyWith(
            color: const Color(0xffe3f6e9),
            fontSize: 12.5,
            height: 1.25,
            fontWeight: FontWeight.w600,
          );
          final storyTitle = theme.textTheme.titleLarge!.copyWith(
            color: dark ? const Color(0xfff2fbf4) : const Color(0xff101a1b),
            fontWeight: FontWeight.w800,
            fontSize: width < 350 ? 19 : 21,
            height: 1.07,
            letterSpacing: -.3,
          );
          final excerpt = theme.textTheme.bodySmall!.copyWith(
            color: dark ? const Color(0xffcee8d9) : const Color(0xff243a35),
            fontSize: 13,
            fontWeight: FontWeight.w600,
            height: 1.23,
          );
          final pillStyle = theme.textTheme.labelMedium!.copyWith(
            color: Colors.white,
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            height: 1.14,
          );
          double measure(
              String text, TextStyle style, double maxWidth, int maxLines) {
            final layout = TextPainter(
              text: TextSpan(text: text, style: style),
              textDirection: Directionality.of(context),
              textScaler: textScaler,
              maxLines: maxLines,
              ellipsis: '…',
            )..layout(maxWidth: maxWidth);
            final height = layout.height;
            layout.dispose();
            return height;
          }

          final name = widget.firstName;
          final salutation =
              name == null ? widget.greeting : '${widget.greeting},';
          final mastHeight = math.max(
              112.0,
              13 +
                  measure(salutation, mastTitle, mastCopyWidth, 2) +
                  (name == null
                      ? 0
                      : math.max(22,
                          measure(name, mastTitle, mastCopyWidth - 29, 1))) +
                  6 +
                  measure(widget.subtitle, mastSubtitle, subtitleWidth, 2) +
                  30);
          final chipHeight = math.max(
              25.0, measure('Latest Update', pillStyle, textWidth - 35, 1) + 8);
          final actionHeight = math.max(
              44.0, measure('Read Details', pillStyle, textWidth - 44, 1) + 16);
          var cardHeight =
              widget.posts.isEmpty ? math.max(100.0, 80 * largeText) : 161.0;
          for (final post in widget.posts) {
            final titleHeight = measure(post.title, storyTitle, textWidth, 3);
            final excerptHeight = post.excerpt.isEmpty
                ? 0
                : 5 + measure(post.excerpt, excerpt, textWidth, 2);
            // Match the fixed padding and gaps in _EditorialSlide. Keep the stage
            // height stable on swipe, even when live headlines have different lengths.
            cardHeight = math.max(
                cardHeight,
                12 +
                    chipHeight +
                    8 +
                    titleHeight +
                    excerptHeight +
                    5 +
                    actionHeight +
                    12);
          }
          final stage = SizedBox(
            height: mastHeight + cardHeight,
            child: Stack(
              children: [
                if (widget.posts.isEmpty)
                  Positioned(
                    top: mastHeight,
                    left: inset,
                    right: inset,
                    bottom: 0,
                    child: Align(
                        alignment: Alignment.topCenter, child: widget.empty),
                  )
                else
                  Positioned.fill(
                    child: PageView.builder(
                      controller: _pages,
                      allowImplicitScrolling: true,
                      itemCount: widget.posts.length,
                      onPageChanged: (index) => setState(() => _index = index),
                      itemBuilder: (context, index) => _EditorialSlide(
                        post: widget.posts[index],
                        mastHeight: mastHeight,
                        width: cardWidth,
                        textWidth: textWidth,
                        inset: inset,
                        textInset: textInset,
                        titleStyle: storyTitle,
                        excerptStyle: excerpt,
                        pillStyle: pillStyle,
                        chipHeight: chipHeight,
                        actionHeight: actionHeight,
                        first: index == 0,
                        onRead: () => widget.onRead(widget.posts[index]),
                      ),
                    ),
                  ),
                Positioned(
                  left: 0,
                  top: 0,
                  right: 0,
                  height: mastHeight,
                  child: const IgnorePointer(
                      child: CustomPaint(painter: _GoldMasthead())),
                ),
                Positioned(
                  left: 22,
                  top: 13,
                  width: mastCopyWidth,
                  child: IgnorePointer(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(salutation,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: mastTitle),
                          if (name != null)
                            Row(
                              children: [
                                Flexible(
                                    child: Text(name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: mastTitle)),
                                const SizedBox(width: 7),
                                const Icon(Icons.waving_hand_rounded,
                                    size: 22, color: Color(0xffffcd52)),
                              ],
                            ),
                          const SizedBox(height: 6),
                          SizedBox(
                              width: subtitleWidth,
                              child: Text(widget.subtitle,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: mastSubtitle)),
                        ]),
                  ),
                ),
              ],
            ),
          );
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [stage, _controls(context)],
          );
        },
      );
}

class _EditorialSlide extends StatelessWidget {
  const _EditorialSlide({
    required this.post,
    required this.mastHeight,
    required this.width,
    required this.textWidth,
    required this.inset,
    required this.textInset,
    required this.titleStyle,
    required this.excerptStyle,
    required this.pillStyle,
    required this.chipHeight,
    required this.actionHeight,
    required this.first,
    required this.onRead,
  });

  final PublishedPost post;
  final double mastHeight,
      width,
      textWidth,
      inset,
      textInset,
      chipHeight,
      actionHeight;
  final TextStyle titleStyle, excerptStyle, pillStyle;
  final bool first;
  final VoidCallback onRead;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final url = publishedImageUrl(post.data['image_url']);
    final whiteGlass = dark ? const Color(0xff08271e) : const Color(0xffeff8fa);
    final mint = dark ? const Color(0xff103d2b) : const Color(0xffd8eee5);
    final edge = dark ? const Color(0x8f8db6a1) : const Color(0xd9ffffff);
    final radius = BorderRadius.circular(23);
    final copyEnd = (textWidth + textInset) / width;
    return Stack(children: [
      if (url != null)
        Positioned(
          top: mastHeight * .21,
          left: 0,
          right: 0,
          bottom: 0,
          child: ClipRRect(
            borderRadius: const BorderRadius.only(
                bottomLeft: Radius.circular(25),
                bottomRight: Radius.circular(25)),
            child: Stack(
              fit: StackFit.expand,
              children: [
                DecoratedBox(
                    decoration: BoxDecoration(
                        gradient: LinearGradient(
                            colors: [mint, whiteGlass],
                            begin: Alignment.bottomLeft,
                            end: Alignment.topRight))),
                Align(
                  alignment: Alignment.centerRight,
                  child: FractionallySizedBox(
                    widthFactor: .78,
                    heightFactor: 1,
                    child: StoryArtwork(
                      url: url,
                      cacheWidth: math.min(
                          1000,
                          math.max(
                              680,
                              (width * MediaQuery.devicePixelRatioOf(context))
                                  .round())),
                      showFallbackIcon: false,
                    ),
                  ),
                ),
                IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [mint, mint, mint.withValues(alpha: 0)],
                        stops: const [0, .23, .48],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      Positioned(
        top: mastHeight,
        left: inset,
        right: inset,
        bottom: 0,
        child: ClipRRect(
          borderRadius: radius,
          child: Stack(fit: StackFit.expand, children: [
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    whiteGlass,
                    whiteGlass.withValues(alpha: .96),
                    whiteGlass.withValues(alpha: .88),
                    whiteGlass.withValues(alpha: url == null ? 1 : .02),
                  ],
                  stops: [0, .36, copyEnd, 1],
                ),
              ),
            ),
            if (url == null)
              Align(
                alignment: const Alignment(.91, .25),
                child: Icon(Icons.article_outlined, size: 55, color: mint),
              ),
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              height: 28,
              child: IgnorePointer(
                  child: CustomPaint(painter: _GlassCurl(dark: dark))),
            ),
            IgnorePointer(
                child: DecoratedBox(
              decoration: BoxDecoration(
                  borderRadius: radius, border: Border.all(color: edge)),
            )),
            Positioned(
              top: 12,
              bottom: 10,
              left: textInset,
              width: textWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _GreenPill(
                    label: first ? 'Latest Update' : post.source.storyLabel,
                    icon: Icons.campaign_rounded,
                    leading: true,
                    minHeight: chipHeight,
                    style: pillStyle,
                  ),
                  const SizedBox(height: 8),
                  Semantics(
                    header: true,
                    child: Text(post.title,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: titleStyle),
                  ),
                  if (post.excerpt.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Text(post.excerpt,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: excerptStyle),
                  ],
                  const SizedBox(height: 5),
                  _GreenPill(
                    label: 'Read Details',
                    icon: Icons.arrow_forward_rounded,
                    minHeight: actionHeight,
                    style: pillStyle,
                    onTap: onRead,
                  ),
                ],
              ),
            ),
          ]),
        ),
      ),
    ]);
  }
}

class _GreenPill extends StatelessWidget {
  const _GreenPill({
    required this.label,
    required this.icon,
    required this.minHeight,
    required this.style,
    this.leading = false,
    this.onTap,
  });
  final String label;
  final IconData icon;
  final double minHeight;
  final TextStyle style;
  final bool leading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final glyph = Icon(icon, size: 15, color: const Color(0xfff0ffe9));
    final shape = BorderRadius.circular(30);
    final content = Ink(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: shape,
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xff218f39), Color(0xff086b29), Color(0xff064222)],
          stops: [0, .47, 1],
        ),
        border: Border.all(color: const Color(0x5ad3ffe2), width: .8),
        boxShadow: const [
          BoxShadow(
              color: Color(0x30034227), blurRadius: 5, offset: Offset(0, 2)),
        ],
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (leading) ...[glyph, const SizedBox(width: 5)],
        Flexible(
            child: Text(label,
                style: style, maxLines: 1, overflow: TextOverflow.ellipsis)),
        if (!leading) ...[const SizedBox(width: 5), glyph],
      ]),
    );
    return Material(
      type: MaterialType.transparency,
      child: onTap == null
          ? ConstrainedBox(
              constraints: BoxConstraints(minHeight: minHeight), child: content)
          : InkWell(
              onTap: onTap,
              borderRadius: shape,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: minHeight),
                child: Align(
                  widthFactor: 1,
                  heightFactor: 1,
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: content,
                  ),
                ),
              ),
            ),
    );
  }
}

class _GoldMasthead extends CustomPainter {
  const _GoldMasthead();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final rect = Offset.zero & size;
    void topEdge(Path p) {
      p.cubicTo(.11 * w, .625 * h, .26 * w, .772 * h, .415 * w, .803 * h);
      p.cubicTo(.587 * w, .856 * h, .665 * w, .691 * h, .754 * w, .482 * h);
      p.cubicTo(.838 * w, .274 * h, .92 * w, .193 * h, w, .27 * h);
    }

    final green = Path()..moveTo(0, .887 * h);
    topEdge(green);
    green
      ..lineTo(w, 0)
      ..lineTo(0, 0)
      ..close();
    canvas.drawPath(
        green,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [homeMastheadColor, Color(0xff06492e), Color(0xff13704a)],
            stops: [0, .52, 1],
          ).createShader(rect));
    canvas.drawPath(
        green,
        Paint()
          ..shader = const RadialGradient(
            center: Alignment(-.72, .64),
            radius: .88,
            colors: [Color(0x591bb780), Color(0x001bb780)],
          ).createShader(rect));

    final gold = Path()..moveTo(0, .887 * h);
    topEdge(gold);
    gold
      ..lineTo(w, .451 * h)
      ..cubicTo(.92 * w, .368 * h, .837 * w, .44 * h, .757 * w, .587 * h)
      ..cubicTo(.662 * w, .747 * h, .574 * w, .915 * h, .412 * w, .866 * h)
      ..cubicTo(.258 * w, .819 * h, .10 * w, .724 * h, 0, .999 * h)
      ..close();
    canvas.drawPath(
        gold,
        Paint()
          ..shader = const LinearGradient(
            colors: [
              Color(0xffc89531),
              Color(0xfff9de80),
              Color(0xff986727),
              Color(0xffdeae3a),
              Color(0xffffe690),
              Color(0xffc69738)
            ],
            stops: [0, .135, .405, .69, .885, 1],
          ).createShader(rect));
    final upperGlint = Path()..moveTo(0, .887 * h);
    topEdge(upperGlint);
    canvas.drawPath(
        upperGlint,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.25
          ..shader = const LinearGradient(
            colors: [
              Color(0xffe4c173),
              Color(0xc2fff7cc),
              Color(0x4efaf5c7),
              Color(0xe3fffcdb),
              Color(0xb1e6c476)
            ],
            stops: [0, .15, .46, .86, 1],
          ).createShader(rect));
  }

  @override
  bool shouldRepaint(covariant _GoldMasthead oldDelegate) => false;
}

class _GlassCurl extends CustomPainter {
  const _GlassCurl({required this.dark});
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final veil = Path()
      ..moveTo(0, h * .83)
      ..cubicTo(w * .24, h * 1.13, w * .37, h * .16, w * .61, h * .53)
      ..cubicTo(w * .76, h * .86, w * .88, h * .97, w, h * .82)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
        veil,
        Paint()
          ..shader = LinearGradient(
            colors: dark
                ? const [Color(0x9c174833), Color(0x190a3827)]
                : const [Color(0xb9ffffff), Color(0x46f7fffb)],
          ).createShader(Offset.zero & size));
  }

  @override
  bool shouldRepaint(covariant _GlassCurl oldDelegate) =>
      oldDelegate.dark != dark;
}
