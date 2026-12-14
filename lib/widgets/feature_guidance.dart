import 'package:flutter/material.dart';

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

Future<void> showFeatureGuide(
  BuildContext context,
  FeatureHelp guide, {
  VoidCallback? onOpen,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _Walkthrough(guide: guide, onOpen: onOpen),
  );
}

class _Walkthrough extends StatefulWidget {
  const _Walkthrough({required this.guide, this.onOpen});
  final FeatureHelp guide;
  final VoidCallback? onOpen;
  @override
  State<_Walkthrough> createState() => _WalkthroughState();
}

class _WalkthroughState extends State<_Walkthrough> {
  int _step = 0;

  @override
  Widget build(BuildContext context) {
    final guide = widget.guide;
    final step = guide.steps[_step];
    final last = _step == guide.steps.length - 1;
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(guide.title, style: theme.textTheme.headlineSmall),
            const SizedBox(height: 8),
            Text(guide.purpose, style: theme.textTheme.bodyLarge),
            const SizedBox(height: 18),
            Text(
              'Step ${_step + 1} of ${guide.steps.length}',
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 6),
            Semantics(
              liveRegion: true,
              child: Text(
                step,
                style: theme.textTheme.bodyLarge?.copyWith(height: 1.45),
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 6,
              children: [
                if (_step > 0)
                  TextButton(
                    onPressed: () => setState(() => _step--),
                    child: const Text('Previous step'),
                  ),
                if (!last)
                  FilledButton(
                    onPressed: () => setState(() => _step++),
                    child: const Text('Next step'),
                  )
                else
                  FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Done'),
                  ),
                if (widget.onOpen != null)
                  OutlinedButton(
                    onPressed: () {
                      Navigator.pop(context);
                      widget.onOpen!();
                    },
                    child: const Text('Open this tool'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class GuidedBody extends StatelessWidget {
  const GuidedBody({super.key, required this.guide, required this.child});
  final FeatureHelp? guide;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final help = guide;
    if (help == null) return child;
    return ListenableBuilder(
      listenable: Appearance.instance,
      child: child,
      builder: (context, content) {
        if (!Appearance.instance.guidedHelp ||
            MediaQuery.viewInsetsOf(context).bottom > 0)
          return content!;
        return Column(
          children: [
            Material(
              color: Theme.of(context).colorScheme.secondaryContainer,
              child: InkWell(
                onTap: () => showFeatureGuide(context, help),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          help.purpose,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Icon(Icons.chevron_right),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(child: content!),
          ],
        );
      },
    );
  }
}
