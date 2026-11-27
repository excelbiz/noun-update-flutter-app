import 'package:flutter/material.dart';
import 'app_theme.dart';
import 'skin_theme.dart';

/// The production design. Entitlements never affect this theme.
@immutable
class GreenGlass extends ThemeExtension<GreenGlass> {
  const GreenGlass(this.top, this.bottom, this.highlight);
  final Color top, bottom, highlight;

  static GreenGlass? of(BuildContext context) =>
      Theme.of(context).extension<GreenGlass>();

  @override
  GreenGlass copyWith({Color? top, Color? bottom, Color? highlight}) =>
      GreenGlass(top ?? this.top, bottom ?? this.bottom, highlight ?? this.highlight);

  @override
  GreenGlass lerp(covariant GreenGlass? other, double t) => other == null
      ? this
      : GreenGlass(Color.lerp(top, other.top, t)!, Color.lerp(bottom, other.bottom, t)!,
          Color.lerp(highlight, other.highlight, t)!);
}

ThemeData buildGreenGlass({Brightness brightness = Brightness.light, String? fontFamily = 'NUSans'}) {
  final dark = brightness == Brightness.dark;
  final base = buildAppTheme(brightness: brightness, fontFamily: fontFamily);
  final primary = Color(dark ? 0xff67e88e : 0xff077634);
  final background = Color(dark ? 0xff031a12 : 0xfff7fcfe);
  final surface = Color(dark ? 0xff09291d : 0xfffbfffe);
  final ink = Color(dark ? 0xfff0faf3 : 0xff102820);
  final border = Color(dark ? 0xff255742 : 0xffcee5df);
  final tint = Color(dark ? 0xff194a33 : 0xffddf3e8);
  final scheme = ColorScheme.fromSeed(seedColor: primary, brightness: brightness).copyWith(
    primary: primary, onPrimary: dark ? const Color(0xff032215) : Colors.white,
    primaryContainer: tint, onPrimaryContainer: ink,
    surface: surface, surfaceContainerLow: surface,
    surfaceContainer: dark ? const Color(0xff103626) : const Color(0xffeef8f1),
    onSurface: ink, onSurfaceVariant: Color(dark ? 0xffadd1bf : 0xff3c5a4b),
    outlineVariant: border,
  );
  return base.copyWith(
    colorScheme: scheme,
    scaffoldBackgroundColor: background,
    extensions: [
      GreenGlass(background, Color(dark ? 0xff09291d : 0xffe8f6f3), tint),
      SkinTokens(skin: AppSkin.defaultNoun, background: background, surface: surface,
        primary: primary, gold: Color(dark ? 0xffffd45e : 0xff785600), ink: ink, radius: 15),
    ],
    appBarTheme: AppBarTheme(backgroundColor: background, foregroundColor: ink,
      titleTextStyle: base.textTheme.titleMedium?.copyWith(color: ink, fontWeight: FontWeight.w800, fontSize: 16),
      toolbarHeight: 47, centerTitle: true, elevation: 0, scrolledUnderElevation: 0, surfaceTintColor: Colors.transparent),
    navigationBarTheme: base.navigationBarTheme.copyWith(backgroundColor: surface,
      indicatorColor: tint, surfaceTintColor: Colors.transparent,
      labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(fontSize: 11,
        fontWeight: states.contains(WidgetState.selected) ? FontWeight.w800 : FontWeight.w600,
        color: states.contains(WidgetState.selected) ? primary : scheme.onSurfaceVariant))),
    chipTheme: base.chipTheme.copyWith(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      selectedColor: const Color(0xff008442),
      backgroundColor: scheme.surfaceContainer,
      labelStyle: base.textTheme.labelLarge?.copyWith(color: scheme.onSurface, fontSize: 12),
      secondaryLabelStyle: base.textTheme.labelLarge?.copyWith(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
    ),
    cardTheme: CardThemeData(color: surface, elevation: 0, margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15), side: BorderSide(color: border))),
    inputDecorationTheme: InputDecorationTheme(filled: true, fillColor: Color.lerp(scheme.surface, scheme.surfaceContainer, .53),
      isDense: true, contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: border)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: primary, width: 2)),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(13))),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
      backgroundColor: const Color(0xff00713d), foregroundColor: Colors.white,
      minimumSize: const Size(0, 44), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
      textStyle: base.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800))),
    dialogTheme: DialogThemeData(backgroundColor: surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22)))),
  );
}
