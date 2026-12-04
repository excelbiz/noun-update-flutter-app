import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

const greenGlassButtonGradient=LinearGradient(
  begin:Alignment.topCenter,end:Alignment.bottomCenter,
  colors:[Color(0xff119f3c),Color(0xff007133),Color(0xff004628)],
  stops:[0,.46,1],
);

ThemeData buildGreenGlass({Brightness brightness = Brightness.light, String? fontFamily = 'NUSans'}) {
  final dark = brightness == Brightness.dark;
  final base = buildAppTheme(brightness: brightness, fontFamily: fontFamily);
  final primary = Color(dark ? 0xff8de6ae : 0xff075c3b);
  final background = Color(dark ? 0xff10201a : 0xfff4f6f4);
  final surface = Color(dark ? 0xff172a21 : 0xfffcfdfc);
  final ink = Color(dark ? 0xfff0faf3 : 0xff101a15);
  final border = Color(dark ? 0xff355344 : 0xffdbe8df);
  final tint = Color(dark ? 0xff244633 : 0xffd9f2e2);
  final scheme = ColorScheme.fromSeed(seedColor: primary, brightness: brightness).copyWith(
    primary: primary, onPrimary: dark ? const Color(0xff032215) : Colors.white,
    primaryContainer: tint, onPrimaryContainer: ink,
    secondaryContainer: Color(dark ? 0xff254b35 : 0xffc6f6d5),
    surface: surface, surfaceContainerLow: surface,
    surfaceContainer: dark ? const Color(0xff203d2e) : const Color(0xffecf5ee),
    onSurface: ink, onSurfaceVariant: Color(dark ? 0xffadd1bf : 0xff3c5a4b),
    outlineVariant: border,
    error:Color(dark?0xffff9d9d:0xffad272f),
    errorContainer:Color(dark?0xff482720:0xfffbdedb),
    onErrorContainer:Color(dark?0xfffbb6b3:0xff711119),
  );
  return base.copyWith(
    colorScheme: scheme,
    scaffoldBackgroundColor: background,
    extensions: [
      GreenGlass(background, Color(dark ? 0xff14271e : 0xfff1f6f1), tint),
      SkinTokens(skin: AppSkin.defaultNoun, background: background, surface: surface,
        primary: primary, gold: Color(dark ? 0xffffd45e : 0xff785600), ink: ink, radius: 15),
    ],
    appBarTheme: AppBarTheme(backgroundColor: background, foregroundColor: ink,
      titleTextStyle: base.textTheme.titleMedium?.copyWith(color: ink, fontWeight: FontWeight.w800, fontSize: 16),
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor:Colors.transparent,
        statusBarIconBrightness:dark?Brightness.light:Brightness.dark,
        statusBarBrightness:dark?Brightness.dark:Brightness.light,
        systemNavigationBarColor:surface,
        systemNavigationBarIconBrightness:dark?Brightness.light:Brightness.dark,
      ),
      toolbarHeight: 51, centerTitle: true, elevation: 0, scrolledUnderElevation: 0, surfaceTintColor: Colors.transparent),
    navigationBarTheme: base.navigationBarTheme.copyWith(backgroundColor: surface,
      iconTheme:WidgetStateProperty.resolveWith((states)=>IconThemeData(size:22,
        color:states.contains(WidgetState.selected)?primary:scheme.onSurfaceVariant)),
      indicatorColor: tint, surfaceTintColor: Colors.transparent,
      labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(fontSize: 11,
        fontWeight: states.contains(WidgetState.selected) ? FontWeight.w800 : FontWeight.w600,
        color: states.contains(WidgetState.selected) ? primary : scheme.onSurfaceVariant))),
    chipTheme: base.chipTheme.copyWith(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      selectedColor: scheme.secondaryContainer,
      backgroundColor: scheme.surfaceContainer,
      labelStyle: base.textTheme.labelLarge?.copyWith(color: scheme.onSurface, fontSize: 12),
      secondaryLabelStyle: base.textTheme.labelLarge?.copyWith(color: primary, fontSize: 12, fontWeight: FontWeight.w700),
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
      minimumSize: const Size(0, 46), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
      textStyle: base.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800))),
    dialogTheme: DialogThemeData(backgroundColor: surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22)))),
  );
}
