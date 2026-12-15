import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/appearance.dart';
import '../core/feature_help.dart';

class FeatureHelpScope extends InheritedWidget {
  const FeatureHelpScope({
    super.key,
    required this.guide,
    required super.child,
  });
  final FeatureHelp guide;

  static FeatureHelp? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FeatureHelpScope>()?.guide;

  @override
  bool updateShouldNotify(FeatureHelpScope oldWidget) =>
      oldWidget.guide != guide;
}

const _seenPrefix = 'nu-feature-introduction-v1.';

Future<void> resetFeatureIntroductions() async {
  final preferences = await SharedPreferences.getInstance();
  for (final key in preferences.getKeys().where((key) => key.startsWith(_seenPrefix))) {
    if (!await preferences.remove(key)) throw StateError('Could not reset the introductions.');
  }
}
bool _introductionOpen = false;

Future<bool> showFeatureIntroduction(BuildContext context, FeatureHelp guide) async {
  if (!Appearance.instance.guidedHelp) return true;
  if (_introductionOpen) return false;
  _introductionOpen = true;
  try {
    final prefs = await SharedPreferences.getInstance();
    if (!context.mounted) return false;
    if (prefs.getBool('$_seenPrefix${guide.id}') == true) return true;
    final result = await _showWalkthrough(context, guide, introduction: true);
    if (result == null) return false;
    await _markSeen(guide);
    return context.mounted;
  } finally {
    _introductionOpen = false;
  }
}

Future<void> _markSeen(FeatureHelp guide) async {
  try {
    await (await SharedPreferences.getInstance()).setBool('$_seenPrefix${guide.id}', true);
  } catch (_) {
    // A storage failure must not prevent the student from opening a feature.
  }
}

Future<void> showFeatureGuide(
  BuildContext context,
  FeatureHelp guide, {
  VoidCallback? onOpen,
}) async {
  final result = await _showWalkthrough(context, guide, allowOpen: onOpen != null);
  if (result == null) return;
  await _markSeen(guide);
  if (context.mounted && result == _GuideResult.open) onOpen?.call();
}

enum _GuideResult { done, open }

Future<_GuideResult?> _showWalkthrough(
  BuildContext context,
  FeatureHelp guide, {
  bool introduction = false,
  bool allowOpen = false,
}) {
  return showModalBottomSheet<_GuideResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : const AnimationStyle(duration: Duration(milliseconds: 320)),
    builder: (_) => _Walkthrough(guide: guide, introduction: introduction, allowOpen: allowOpen),
  );
}

class _Walkthrough extends StatefulWidget {
  const _Walkthrough({required this.guide, required this.introduction, required this.allowOpen});
  final FeatureHelp guide;
  final bool introduction, allowOpen;

  @override
  State<_Walkthrough> createState() => _WalkthroughState();
}

class _WalkthroughState extends State<_Walkthrough> {
  int _step = 0;

  @override
  Widget build(BuildContext context) {
    final guide = widget.guide;
    final last = _step == guide.steps.length - 1;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final icon = switch (guide.id) {
      'courses' || 'my-courses' || 'saved-items' => Icons.menu_book_rounded,
      'exam-summary' || 'course-summary' => Icons.description_outlined,
      'pop-practice' || 'mock' || 'past-questions' || 'premium-papers' => Icons.fact_check_outlined,
      'community' || 'community-chat' || 'community-updates' => Icons.forum_outlined,
      'calendar' || 'personalized-timetable' || 'reminders' => Icons.calendar_month_outlined,
      'wallet' => Icons.account_balance_wallet_outlined,
      'news' || 'statuses' => Icons.newspaper_rounded,
      'settings' => Icons.tune_rounded,
      _ => Icons.school_outlined,
    };
    final instructions = Column(
      key: ValueKey(_step),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Step ${_step + 1} of ${guide.steps.length}', style: theme.textTheme.labelLarge?.copyWith(color: colors.primary)),
        const SizedBox(height: 6),
        Semantics(
          liveRegion: true,
          child: Text(guide.steps[_step], style: theme.textTheme.bodyLarge?.copyWith(height: 1.45)),
        ),
      ],
    );
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 22),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: reduced ? 1 : .8, end: 1),
                    duration: reduced ? Duration.zero : const Duration(milliseconds: 430),
                    curve: Curves.easeOutCubic,
                    builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
                    child: Container(
                      width: 64, height: 64,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(21),
                        gradient: LinearGradient(colors: [colors.primaryContainer, colors.tertiaryContainer]),
                      ),
                      child: Icon(icon, size: 34, color: colors.onPrimaryContainer),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Semantics(header: true, child: Text(guide.title, style: theme.textTheme.headlineSmall)),
                const SizedBox(height: 8),
                Text(guide.purpose, style: theme.textTheme.bodyLarge),
                const SizedBox(height: 16),
                DecoratedBox(
                  decoration: BoxDecoration(color: colors.surfaceContainer, borderRadius: BorderRadius.circular(16)),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: reduced
                        ? instructions
                        : AnimatedSwitcher(
                            duration: const Duration(milliseconds: 200),
                            layoutBuilder: (child, previous) => Stack(
                              alignment: AlignmentDirectional.topStart,
                              children: [...previous, if (child != null) child],
                            ),
                            child: instructions,
                          ),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    if (_step > 0) TextButton(onPressed: () => setState(() => _step--), child: const Text('Previous step')),
                    if (!last) TextButton(onPressed: () => setState(() => _step++), child: const Text('Next step')),
                    if (last && !widget.introduction)
                      TextButton(onPressed: () => Navigator.pop(context, _GuideResult.done), child: const Text('Done')),
                  ],
                ),
                if (widget.introduction || widget.allowOpen) ...[
                  const SizedBox(height: 4),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, _GuideResult.open),
                    child: const Text('Open this tool'),
                  ),
                ],
                if (widget.introduction)
                  TextButton(
                    onPressed: () => Navigator.pop(context, _GuideResult.done),
                    child: const Text('Skip introduction'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
