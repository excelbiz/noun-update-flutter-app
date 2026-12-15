import 'dart:async';
import 'package:flutter/material.dart';
import '../core/green_glass.dart';
import '../core/appearance.dart';
import '../core/personal_style.dart';
import '../core/premium_service.dart';
import '../screens/live_portal.dart';
import '../screens/glass_welcome.dart';

class NounUpdateApp extends StatefulWidget {
  const NounUpdateApp({super.key, this.home});
  final Widget? home;
  @override
  State<NounUpdateApp> createState() => _NounUpdateAppState();
}

class _NounUpdateAppState extends State<NounUpdateApp> with WidgetsBindingObserver {
  Timer? _timer;
  ThemeMode get _mode => Appearance.instance.effectiveMode(DateTime.now());
  late ThemeMode _lastMode;
  @override
  void initState() {
    super.initState();
    _lastMode = _mode;
    WidgetsBinding.instance.addObserver(this);
    _schedule();
  }
  void _schedule() {
    _timer?.cancel();
    final now = DateTime.now();
    // Re-evaluate at the next local minute, including clock/timezone changes.
    _timer = Timer(Duration(milliseconds: 60000 - now.second * 1000 - now.millisecond), () {
      if (!mounted) return;
      _refresh();
      _schedule();
    });
  }
  void _refresh() {
    if (_lastMode != _mode) setState(() => _lastMode = _mode);
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refresh();
      _schedule();
    } else {
      _timer?.cancel();
    }
  }
  @override
  void didChangeAccessibilityFeatures() {
    setState(() {});
  }
  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([Appearance.instance, PremiumService.instance]),
    builder: (context, _) {
      final a = Appearance.instance;
      _lastMode = _mode;
      final style = a.glassStyle ?? GlassStyle.fromLegacy(PremiumService.instance.effectiveSkin);
      final reduced = a.reducedMotion || a.performanceMode ||
          WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations;
      return MaterialApp(
        title: 'NOUN Update', debugShowCheckedModeBanner: false,
        theme: buildGreenGlass(fontFamily: a.family, style: style),
        darkTheme: buildGreenGlass(brightness: Brightness.dark, fontFamily: a.family, style: style),
        themeMode: _mode,
        themeAnimationDuration: reduced ? Duration.zero : const Duration(milliseconds: 210),
        builder: (context, child) {
          final media = MediaQuery.of(context);
          return MediaQuery(
            data: media.copyWith(textScaler: _PreferredTextScaler(media.textScaler, a.textScale),
              disableAnimations: media.disableAnimations || reduced),
            child: child!,
          );
        },
        home: widget.home ?? const GlassWelcomeGate(autoLaunch:true,home:LivePortal(inviteOnOpen:true)),
      );
    },
  );
}

// Preserve OS accessibility scaling, including nonlinear scaling.
class _PreferredTextScaler extends TextScaler {
  const _PreferredTextScaler(this.system, this.factor);
  final TextScaler system;
  final double factor;
  @override
  double scale(double fontSize) => system.scale(fontSize) * factor;
  @override
  double get textScaleFactor => system.scale(14) / 14 * factor;
}

