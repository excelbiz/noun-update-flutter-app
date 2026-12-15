import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'content_links.dart';

import 'api_client.dart';
import 'app_config.dart';

enum SupportCategory {
  general('General enquiries'),
  technical('Report a technical problem'),
  wallet('Payment and wallet'),
  materials('Course materials'),
  summaries('Purchased summaries'),
  papers('Premium Past Questions'),
  mock('Mock examination'),
  tma('TMA support'),
  account('Account and login'),
  suggestions('Feature suggestions');

  const SupportCategory(this.label);
  final String label;

  static SupportCategory forPage(String page) {
    final label = page.toLowerCase();
    if (label.contains('wallet') || label.contains('transaction') || label.contains('payment')) return wallet;
    if (label.contains('premium past question') || label.contains('premium paper')) return papers;
    if (label.contains('summar') || label.contains('bookshelf')) return summaries;
    if (label.contains('course material')) return materials;
    if (label.contains('mock') || label.contains('exam practice')) return mock;
    if (label.contains('tma')) return tma;
    if (label.contains('account') || label.contains('sign in') || label.contains('password')) return account;
    return general;
  }
}

@immutable
class SupportContext {
  const SupportContext({required this.category, this.origin, this.course, this.transaction, this.diagnostic});
  final SupportCategory category;
  final String? origin, course, transaction, diagnostic;
}

class SupportIdentity extends InheritedTheme {
  const SupportIdentity({super.key, required this.api, this.name, this.programme, this.level, required super.child});
  final ApiClient api;
  final String? name, programme, level;

  static SupportIdentity? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<SupportIdentity>();
  @override
  bool updateShouldNotify(SupportIdentity oldWidget) =>
      api != oldWidget.api || name != oldWidget.name || programme != oldWidget.programme || level != oldWidget.level;
  @override
  Widget wrap(BuildContext context, Widget child) =>
      SupportIdentity(api: api, name: name, programme: programme, level: level, child: child);
}

class SupportConfiguration {
  const SupportConfiguration({this.number = AppConfig.supportWhatsAppNumber, this.hours, this.reply});
  final String number;
  final String? hours, reply;
  static const _cache = 'nu-support-contact-v1';

  static Future<SupportConfiguration> load(ApiClient api) async {
    SharedPreferences? preferences;
    try { preferences = await SharedPreferences.getInstance(); } catch (_) {}
    SupportConfiguration cached() => SupportConfiguration(
      number: _phone(preferences?.getString('$_cache.number')),
      hours: cleanField(preferences?.getString('$_cache.hours'), 120),
      reply: cleanField(preferences?.getString('$_cache.reply'), 120),
    );
    final stamp = preferences?.getInt('$_cache.time') ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (stamp <= now && now - stamp < const Duration(hours: 1).inMilliseconds) return cached();
    try {
      final data = (await api.getJson('/app/support/config').timeout(const Duration(seconds: 4)))['data'] as Map;
      final contact = SupportConfiguration(
        number: _phone(data['whatsapp_number']),
        hours: cleanField(data['support_hours'], 120),
        reply: cleanField(data['response_time'], 120),
      );
      await preferences?.setString('$_cache.number', contact.number);
      await preferences?.setString('$_cache.hours', contact.hours ?? '');
      await preferences?.setString('$_cache.reply', contact.reply ?? '');
      await preferences?.setInt('$_cache.time', now);
      return contact;
    } catch (_) {
      return cached();
    }
  }

  static String _phone(Object? text) =>
      text is String && RegExp(r'^[1-9][0-9]{7,14}$').hasMatch(text) ? text : AppConfig.supportWhatsAppNumber;

  Uri urlFor(String reviewedMessage) => Uri.https('wa.me', '/$number', {'text':reviewedMessage});

  Future<bool> openWhatsApp(String reviewedMessage) =>
      openContentLink(urlFor(reviewedMessage),allowBrowserFallback:true);
}

class SupportDraft {
  SupportDraft({required this.context, this.name, this.programme, this.level,
      required this.version, required this.platform, String? reference})
      : reference = reference ?? _reference();

  static const source = 'NOUN UPDATE APP SUPPORT';
  final SupportContext context;
  final String? name, programme, level;
  final String version, platform, reference;

  static String _reference() {
    final random = Random.secure();
    final suffix = List.generate(8, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    return 'NU-APP-${suffix.toUpperCase()}';
  }

  static Future<String> installedVersion() async {
    try {
      final value = await const MethodChannel('nounupdate/app_info').invokeMethod<String>('version');
      if (value != null && RegExp(r'^\d{1,3}\.\d{1,3}\.\d{1,3}$').hasMatch(value)) return value;
    } on PlatformException {
      // The build version is available even when a native bridge cannot respond.
    } on MissingPluginException {
      // Widget previews and platforms without this channel use the build version.
    }
    return AppConfig.version;
  }

  static String get platformName => kIsWeb ? 'Web' : switch(defaultTargetPlatform) {
    TargetPlatform.android => 'Android',
    TargetPlatform.iOS => 'iOS',
    _ => 'Desktop',
  };

  String compose(String issue, {bool includeProfile = true, bool includeDiagnostics = false}) {
    final studentName = cleanField(name), studentProgramme = cleanField(programme), studentLevel = cleanField(level);
    final code = context.course?.trim().toUpperCase();
    final course = code != null && RegExp(r'^[A-Z]{2,5}[0-9]{3}$').hasMatch(code) ? code : null;
    final ref = context.transaction?.trim();
    final transaction = ref != null && RegExp(r'^[a-zA-Z0-9_-]{3,100}$').hasMatch(ref) ? ref : null;
    final diagnostic = context.diagnostic;
    return [
      'Hello NOUN Update Support,',
      '',
      'I am contacting you directly from the NOUN Update Mobile App.',
      '',
      source,
      'Support Reference: $reference',
      if (includeProfile && studentName != null) 'Name: $studentName',
      if (includeProfile && studentProgramme != null) 'Programme: $studentProgramme',
      if (includeProfile && studentLevel != null) 'Level: $studentLevel',
      'Support Category: ${context.category.label}',
      if (course != null) 'Course: $course',
      if (transaction != null) 'Transaction Reference: $transaction',
      'App Version: $version',
      'Platform: $platform',
      if (includeDiagnostics && diagnostic != null && RegExp(r'^[A-Z][A-Z0-9_]{2,35}$').hasMatch(diagnostic))
        'Diagnostic Reference: $diagnostic',
      '',
      'Issue Description:',
      redactSupportText(issue).trim(),
      '',
      'Kindly assist me with this issue. Thank you.',
    ].join('\n');
  }

  String reviewed(String text) {
    final clean = redactSupportText(text).trim();
    final markers = [
      if (!clean.split('\n').contains(source)) source,
      if (!clean.split('\n').contains('Support Reference: $reference')) 'Support Reference: $reference',
      if (!clean.split('\n').contains('App Version: $version')) 'App Version: $version',
    ];
    return [...markers, if (markers.isNotEmpty) '', clean].join('\n');
  }

  Future<void> recordInitiated(ApiClient api) async {
    try {
      if (!await api.hasSession()) return;
      await api.postJson('/app/support/initiate', {
        'reference':reference,
        'category':context.category.name,
        'screen':context.origin ?? context.category.name,
        'version':version,
      });
    } catch (_) {
      // Staff can still match the reference in a WhatsApp message.
    }
  }
}

String? cleanField(Object? value, [int limit = 100]) {
  if (value is! String) return null;
  final safe = value.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ').trim();
  if (safe.isEmpty || safe.length > limit || const {'null','undefined','n/a','unknown'}.contains(safe.toLowerCase())) return null;
  if (safe.contains('@') || safe.contains('://') || RegExp(r'\b[0-9]{8,}\b').hasMatch(safe)) return null;
  return safe;
}

String redactSupportText(String value) => value
    .replaceAll(RegExp(r'^\s*(?:password|passcode|protected document password|pdf password|otp|one.time code|api key|authorization|access token|refresh token|card number|cvv|pin)\s*[:=].*$', caseSensitive:false, multiLine:true), '')
    .replaceAll(RegExp(r'\bBearer\s+[a-z0-9._~+/=-]+', caseSensitive:false), '[redacted]')
    .replaceAll(RegExp(r'\b(?:\d[ -]?){13,19}\b'), '[redacted]');
