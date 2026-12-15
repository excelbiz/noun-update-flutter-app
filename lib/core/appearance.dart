import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api_client.dart';
import 'notification_service.dart';
import 'personal_style.dart';

class AppearanceSyncException implements Exception {
  const AppearanceSyncException();
}

class Appearance extends ChangeNotifier {
  static final instance = Appearance();
  static const storageKey = 'nu-appearance-v1';
  static const fonts = {'Modern sans': 'NUSans', 'Classic serif': 'NUReading', 'Device font': ''};
  static const accents = {'Emerald': Color(0xff006341), 'Ocean': Color(0xff245caa), 'Plum': Color(0xff784080), 'Terracotta': Color(0xff99502e)};
  ThemeMode mode = ThemeMode.system;
  bool automatic = true;
  static const textSizes = {'Small': 0.9, 'Default': 1.0, 'Large': 1.15, 'Extra Large': 1.3};
  String textSize = 'Default';
  double get textScale => textSizes[textSize]!;
  bool scheduled = false;
  int darkStart = 19 * 60, darkEnd = 7 * 60;
  GlassStyle? glassStyle;
  ScholarStyle? scholarStyle;
  bool reducedMotion = false;
  bool hapticFeedback = true;
  bool performanceMode = false;
  int _revision = 0;
  Future<void> _remoteWrites = Future.value();

  DisplayPreference get displayPreference => scheduled ? DisplayPreference.scheduled
      : automatic ? DisplayPreference.automatic
      : DisplayPreference.values.byName(mode.name);

  ThemeMode effectiveMode(DateTime localTime) {
    if (!automatic && !scheduled) return mode;
    final minute = localTime.hour * 60 + localTime.minute;
    final start = scheduled ? darkStart : 19 * 60;
    final end = scheduled ? darkEnd : 7 * 60;
    final dark = start < end ? minute >= start && minute < end : minute >= start || minute < end;
    return dark ? ThemeMode.dark : ThemeMode.light;
  }

  static int _minute(Object? value, int fallback) =>
      value is int && value >= 0 && value < 1440 ? value : fallback;
  String font = 'Modern sans', accent = 'Emerald';
  bool dataSaver = false;
  // Part of the device's display setup. Old account APIs can continue syncing
  // school and appearance settings without resetting this local choice.
  bool transparentDock = false;
  bool guidedHelp = true;
  bool accountSyncPending = false;
  String? get family => fonts[font]!.isEmpty ? null : fonts[font];
  Color get colour => accents[accent]!;

  Map<String,dynamic> get accountSettings => {
    'automatic': automatic,
    'mode': mode.name,
    'text_size': textSize,
    'font': font,
    'accent': accent,
    'data_saver': dataSaver,
    'scheduled': scheduled,
    'dark_start': darkStart,
    'dark_end': darkEnd,
    'glass_style': glassStyle?.name,
    'scholar_style': scholarStyle?.name,
  };

  Future<void> load() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(storageKey);
      final value = raw == null ? <String,dynamic>{} : jsonDecode(raw) as Map;
      mode = ThemeMode.values.firstWhere((m) => m.name == value['mode'], orElse: () => ThemeMode.system);
      automatic = value['automatic'] is bool ? value['automatic'] as bool : !value.containsKey('mode');
      textSize = textSizes.containsKey(value['textSize']) ? value['textSize'] as String : 'Default';
      font = fonts.containsKey(value['font']) ? value['font'] as String : 'Modern sans';
      accent = accents.containsKey(value['accent']) ? value['accent'] as String : 'Emerald';
      dataSaver = value['dataSaver'] == true;
      transparentDock = value['transparentDock'] == true;
      guidedHelp = value['featureIntroductions'] != false;
      scheduled = value['scheduled'] == true;
      darkStart = _minute(value['darkStart'], 19 * 60);
      darkEnd = _minute(value['darkEnd'], 7 * 60);
      if (darkStart == darkEnd) {darkStart = 19 * 60; darkEnd = 7 * 60;}
      glassStyle = GlassStyle.values.where((style) => style.name == value['glassStyle']).firstOrNull;
      scholarStyle = ScholarStyle.values.where((style) => style.name == value['scholarStyle']).firstOrNull;
      reducedMotion = value['reducedMotion'] == true;
      hapticFeedback = value['hapticFeedback'] != false;
      performanceMode = value['performanceMode'] == true;
      accountSyncPending = value['accountSyncPending'] == true;
    } catch (_) {
      scheduled=false;darkStart=19*60;darkEnd=7*60;glassStyle=null;scholarStyle=null;
      reducedMotion=false;hapticFeedback=true;performanceMode=false;
      mode=ThemeMode.system; automatic=true; textSize='Default'; font='Modern sans'; accent='Emerald'; dataSaver=false; transparentDock=false; guidedHelp=true; accountSyncPending=false; }
    notifyListeners();
  }

  Future<void> _persist() async {
    final ok=await (await SharedPreferences.getInstance()).setString(storageKey,jsonEncode({
      'automatic':automatic,'textSize':textSize,'mode':mode.name,'font':font,'accent':accent,
      'dataSaver':dataSaver,'transparentDock':transparentDock,'featureIntroductions':guidedHelp,'accountSyncPending':accountSyncPending,
      'scheduled':scheduled,'darkStart':darkStart,'darkEnd':darkEnd,
      'glassStyle':glassStyle?.name,'scholarStyle':scholarStyle?.name,
      'reducedMotion':reducedMotion,'hapticFeedback':hapticFeedback,'performanceMode':performanceMode,
    }));
    if(!ok)throw StateError('Your preference could not be saved. Please try again.');
  }

  Future<void> setTransparentDock(bool enabled) async {
    final previous = transparentDock;
    transparentDock = enabled;
    notifyListeners();
    try {
      await _persist();
    } catch (_) {
      transparentDock = previous;
      notifyListeners();
      rethrow;
    }
  }

  Future<void> setGuidedHelp(bool enabled) async {
    final previous = guidedHelp;
    guidedHelp = enabled;
    notifyListeners();
    try {
      await _persist();
    } catch (_) {
      guidedHelp = previous;
      notifyListeners();
      rethrow;
    }
  }

  Future<void> setDeviceEffects({bool? reduced, bool? haptics, bool? performance}) async {
    final previous = (reducedMotion, hapticFeedback, performanceMode);
    reducedMotion = reduced ?? reducedMotion;
    hapticFeedback = haptics ?? hapticFeedback;
    performanceMode = performance ?? performanceMode;
    notifyListeners();
    try {
      await _persist();
    } catch (_) {
      reducedMotion = previous.$1;
      hapticFeedback = previous.$2;
      performanceMode = previous.$3;
      notifyListeners();
      rethrow;
    }
  }

  Future<void> _queue(Future<void> Function() action) {
    final next = _remoteWrites.then((_) => action());
    _remoteWrites = next.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return next;
  }

  Future<void> sync(ApiClient api, {Map<String, dynamic>? bootstrap}) {
    final generation = api.sessionGeneration;
    return _queue(() async {
      if (!await api.hasSession() || generation != api.sessionGeneration) return;
      final revision = _revision;
      final data = bootstrap ?? Map<String,dynamic>.from((await api.getJson('/profile/settings'))['data'] as Map);
      if (revision != _revision || generation != api.sessionGeneration) return;
      if (data['exists'] != true || accountSyncPending) {
        await _upload(api, generation, revision);
      } else {
        await _receive(Map<String,dynamic>.from(data['settings'] as Map), revision);
      }
    });
  }

  Future<void> _upload(ApiClient api, int generation, int revision) async {
    if (revision != _revision || generation != api.sessionGeneration) return;
    final saved = await api.postJson('/profile/settings', {'settings':accountSettings});
    if (generation != api.sessionGeneration) return;
    final data = Map<String,dynamic>.from(saved['data'] as Map);
    await _receive(Map<String,dynamic>.from(data['settings'] as Map), revision);
  }

  Future<void> _receive(Map<String,dynamic> value, int revision) async {
    if (revision != _revision) return;
    mode = ThemeMode.values.firstWhere((m) => m.name == value['mode'], orElse: () => ThemeMode.system);
    automatic = value['automatic'] is bool ? value['automatic'] as bool : true;
    textSize = textSizes.containsKey(value['text_size']) ? value['text_size'] as String : 'Default';
    font = fonts.containsKey(value['font']) ? value['font'] as String : 'Modern sans';
    accent = accents.containsKey(value['accent']) ? value['accent'] as String : 'Emerald';
    dataSaver = value['data_saver'] == true;
    if (value.containsKey('scheduled')) {
      scheduled = value['scheduled'] == true;
      darkStart = _minute(value['dark_start'], 19 * 60);
      darkEnd = _minute(value['dark_end'], 7 * 60);
      if (darkStart == darkEnd) {darkStart = 19 * 60; darkEnd = 7 * 60;}
    }
    if (value.containsKey('glass_style')) {
      glassStyle = GlassStyle.values.where((style) => style.name == value['glass_style']).firstOrNull;
    }
    if (value.containsKey('scholar_style')) {
      scholarStyle = ScholarStyle.values.where((style) => style.name == value['scholar_style']).firstOrNull;
    }
    // An older API can still save the previous display settings.
    accountSyncPending = false;
    await _persist();
    notifyListeners();
    try { await NotificationService.applyPreferences(value); } catch (_) {}
  }

  Future<void> change({ThemeMode? mode, String? font, String? accent, bool? automatic,
    String? textSize, bool? dataSaver, DisplayPreference? display, int? startMinute, int? endMinute,
    GlassStyle? style, ScholarStyle? profileStyle, ApiClient? api}) async {
    final nextTextSize = textSize ?? this.textSize;
    final nextFont = font ?? this.font;
    final nextAccent = accent ?? this.accent;
    final start = startMinute ?? darkStart, end = endMinute ?? darkEnd;
    if (!textSizes.containsKey(nextTextSize) || !fonts.containsKey(nextFont) ||
        !accents.containsKey(nextAccent) || _minute(start, -1) < 0 ||
        _minute(end, -1) < 0 || start == end) {
      throw ArgumentError('Choose valid appearance settings.');
    }
    if (display != null) {
      scheduled = display == DisplayPreference.scheduled;
      this.automatic = display == DisplayPreference.automatic;
      this.mode = switch (display) {
        DisplayPreference.light => ThemeMode.light,
        DisplayPreference.dark => ThemeMode.dark,
        _ => ThemeMode.system,
      };
    } else if (mode != null || automatic != null) {
      scheduled = false;
      this.automatic = automatic ?? false;
      this.mode = mode ?? this.mode;
    }
    darkStart = start;
    darkEnd = end;
    this.textSize = nextTextSize;
    this.font = nextFont;
    this.accent = nextAccent;
    this.dataSaver = dataSaver ?? this.dataSaver;
    glassStyle = style ?? glassStyle;
    scholarStyle = profileStyle ?? scholarStyle;
    final revision = ++_revision;
    final generation = api?.sessionGeneration;
    final signedIn = api != null && await api.hasSession() && generation == api.sessionGeneration;
    if (revision != _revision) return;
    accountSyncPending = signedIn;
    await _persist();
    notifyListeners();
    if (signedIn) {
      try { await _queue(() => _upload(api, generation!, revision)); }
      catch (_) {
        // The on-device selection is already saved for use offline.
        if (revision == _revision) notifyListeners();
        throw const AppearanceSyncException();
      }
    }
  }
}
