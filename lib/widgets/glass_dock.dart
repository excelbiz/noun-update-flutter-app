import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/appearance.dart';

enum GlassDockTab {
  home('Home', CupertinoIcons.house),
  study('Study', CupertinoIcons.book),
  updates('Updates', Icons.newspaper_outlined),
  connect('Connect', Icons.forum_outlined),
  account('Profile', CupertinoIcons.person);

  const GlassDockTab(this.label, this.icon);
  final String label;
  final IconData icon;
}

class GlassDock extends StatelessWidget {
  const GlassDock({
    super.key,
    required this.selected,
    required this.onSelected,
    this.translucent = false,
  });

  final GlassDockTab? selected;
  final ValueChanged<GlassDockTab> onSelected;
  final bool translucent;

  static double _height(BuildContext context) =>
      59 + (MediaQuery.textScalerOf(context).scale(10.5) - 10.5).clamp(0, 24);

  static double scrollInset(BuildContext context) =>
      _height(context) + 11 + MediaQuery.viewPaddingOf(context).bottom;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    final radius = BorderRadius.circular(24);
    final fill = colors.surface.withValues(alpha: translucent ? .80 : 1);
    final motion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 210);
    final index = selected?.index ?? 0;
    final dock = SizedBox(
      height: _height(context),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: fill,
          borderRadius: radius,
          border: Border.all(
            color: colors.outlineVariant.withValues(alpha: .7),
          ),
        ),
        child: Material(
          color: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
            child: Stack(
              fit: StackFit.expand,
              children: [
                AnimatedAlign(
                  duration: motion,
                  curve: Curves.easeOutCubic,
                  alignment: AlignmentDirectional(
                    -1 + (2 * index / (GlassDockTab.values.length - 1)),
                    0,
                  ),
                  child: FractionallySizedBox(
                    widthFactor: 1 / GlassDockTab.values.length,
                    heightFactor: 1,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: AnimatedContainer(
                        duration: motion,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          color: selected == null
                              ? colors.secondaryContainer.withValues(alpha: 0)
                              : colors.secondaryContainer,
                        ),
                      ),
                    ),
                  ),
                ),
                Row(
                  children: [
                    for (final tab in GlassDockTab.values)
                      Expanded(
                        child: _DockItem(
                          tab: tab,
                          selected: selected == tab,
                          onTap: () {
                            if (selected != tab) {
                              if (Appearance.instance.hapticFeedback && !Appearance.instance.performanceMode) unawaited(HapticFeedback.selectionClick());
                            }
                            onSelected(tab);
                          },
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(12, 4, 12, 5),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 606),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              boxShadow: [
                BoxShadow(
                  color: dark
                      ? const Color(0x55000301)
                      : const Color(0x140d2c1d),
                  blurRadius: 9,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: translucent
                ? ClipRRect(
                    borderRadius: radius,
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                      child: dock,
                    ),
                  )
                : dock,
          ),
        ),
      ),
    );
  }
}

class _DockItem extends StatelessWidget {
  const _DockItem({
    required this.tab,
    required this.selected,
    required this.onTap,
  });

  final GlassDockTab tab;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final ink = selected ? colors.primary : colors.onSurfaceVariant;
    final radius = BorderRadius.circular(16);
    return Semantics(
      button: true,
      selected: selected,
      label: tab.label,
      onTap: onTap,
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedScale(
                  scale: selected ? 1.06 : 1,
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 150),
                  curve: Curves.easeOutCubic,
                  child: Icon(tab.icon, size: 22, color: ink),
                ),
                const SizedBox(height: 3),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1),
                  child: Text(
                    tab.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: ink,
                      fontSize: 10.5,
                      height: 1.08,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
