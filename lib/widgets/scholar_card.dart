import 'package:flutter/material.dart';

import '../core/green_glass.dart';
import '../core/personal_style.dart';

class ScholarCard extends StatelessWidget {
  const ScholarCard({super.key, required this.name, required this.style,
    this.details = const [], this.photo, this.onEdit, this.caption});

  final String name;
  final ScholarStyle style;
  final List<String> details;
  final Widget? photo;
  final VoidCallback? onEdit;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = GreenGlass.of(context);
    final classic = style == ScholarStyle.classic;
    final frame = classic && glass != null ? glass.jewel : Color(style.frame);
    final start = classic ? glass?.bannerStart ?? Color(style.start) : Color(style.start);
    final end = classic ? glass?.bannerEnd ?? Color(style.end) : Color(style.end);
    final radius = BorderRadius.circular(20);
    final animate = !MediaQuery.disableAnimationsOf(context);
    final initials = name.trim().split(RegExp(r'\s+')).where((word) => word.isNotEmpty)
        .take(2).map((word) => String.fromCharCode(word.runes.first).toUpperCase()).join();
    return AnimatedContainer(
      duration: animate ? const Duration(milliseconds: 210) : Duration.zero,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [start, end]),
      ),
      child: Stack(
        children: [
          PositionedDirectional(
            end: -10, top: -18,
            child: ExcludeSemantics(child: Icon(style.icon, size: 128, color: frame.withValues(alpha: .12))),
          ),
          Padding(
            padding: const EdgeInsets.all(15),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              DecoratedBox(
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: frame, width: 2.5)),
                child: Padding(
                  padding: const EdgeInsets.all(3.5),
                  child: photo ?? CircleAvatar(radius: 25, backgroundColor: end,
                    foregroundColor: Colors.white, child: Text(initials, style: const TextStyle(fontWeight: FontWeight.w800))),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, style: theme.textTheme.titleLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
                  for (final line in details.where((line) => line.trim().isNotEmpty))
                    Padding(padding: const EdgeInsets.only(top: 3), child: Text(line,
                        style: theme.textTheme.bodyMedium?.copyWith(color: Colors.white.withValues(alpha: .91)))),
                  if (caption != null)
                    Padding(padding: const EdgeInsets.only(top: 8), child: Text(caption!,
                        style: theme.textTheme.labelLarge?.copyWith(color: frame, fontWeight: FontWeight.w700))),
                ]),
              ),
              if (onEdit != null)
                IconButton(tooltip: 'Edit profile', color: Colors.white, icon: const Icon(Icons.edit_outlined), onPressed: onEdit),
            ]),
          ),
        ],
      ),
    );
  }
}
