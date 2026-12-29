import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:onesignal_flutter/onesignal_flutter.dart';

import 'app_config.dart';
import 'notification_destination.dart';

class NotificationService {
  const NotificationService._();
  static const _device = MethodChannel('nounupdate/device_notifications');
  static bool get pushAvailable => _onlineConfigured;
  static bool _onlineConfigured = false;
  static bool _fetching = false;
  static Future<String?> Function()? _fetchAppId;
  static Map<String, dynamic> _preferences = {};
  static String? _student;
  static final _appId = RegExp(r'^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$', caseSensitive: false);
  static bool get deviceAvailable => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static bool get canRequestPermission => deviceAvailable || pushAvailable;
  static final inboxUpdates = ValueNotifier<int>(0);
  static final inboxOpens = ValueNotifier<int>(0);
  static NotificationDestination? _pendingDestination;

  static NotificationDestination? takeDestination() {
    final destination = _pendingDestination;
    _pendingDestination = null;
    return destination;
  }

  static void initialise({Future<String?> Function()? fetchAppId}) {
    if (deviceAvailable) {
      _device.setMethodCallHandler((call) async {
        if (call.method == 'openReminder') _handleReminder();
      });
      unawaited(_consumeReminder());
    }
    if (_appId.hasMatch(AppConfig.oneSignalAppId)) {
      _initialisePush(AppConfig.oneSignalAppId);
    } else {
      _fetchAppId = fetchAppId;
      unawaited(retryPushConfiguration());
    }
  }

  static Future<void> retryPushConfiguration() async {
    final fetch = _fetchAppId;
    if (_onlineConfigured || _fetching || fetch == null || kIsWeb) return;
    _fetching = true;
    try {
      final id = await fetch();
      if (id != null && _appId.hasMatch(id)) _initialisePush(id);
    } catch (_) {
      // Retry when the app returns to the foreground or reconnects.
    } finally {
      _fetching = false;
    }
  }

  static Future<void> _offerInitialPermission() async {
    if (!deviceAvailable || !pushAvailable ||
        _preferences['notifications_enabled'] == false ||
        OneSignal.Notifications.permission) return;
    final prefs = await SharedPreferences.getInstance();
    const key = 'nu-push-permission-offered-v1';
    if (prefs.getBool(key) == true) return;
    await prefs.setBool(key, true);
    final granted = await OneSignal.Notifications.requestPermission(false);
    if (granted) await applyPreferences(_preferences);
  }

  static void _initialisePush(String id) {
    if (_onlineConfigured || kIsWeb) return;
    OneSignal.initialize(id);
    _onlineConfigured = true;
    OneSignal.Notifications.addForegroundWillDisplayListener((event) {
      final notice = event.notification;
      if (NotificationDestination.parse(
            notice.additionalData,
            title: notice.title,
            body: notice.body,
          ) ==
          null) {
        event.preventDefault();
        return;
      }
      inboxUpdates.value++;
    });
    OneSignal.Notifications.addClickListener((event) {
      final notice = event.notification;
      final destination = NotificationDestination.parse(
        notice.additionalData,
        title: notice.title,
        body: notice.body,
      );
      if (destination == null) return;
      _pendingDestination = destination;
      inboxOpens.value++;
    });
    unawaited(_applyPushIdentity().then((_) async {
      await Future<void>.delayed(const Duration(seconds: 3));
      await _offerInitialPermission();
    }).catchError((Object _) {}));
  }

  static Future<void> _applyPushIdentity() async {
    final student = _student;
    if (student != null) await OneSignal.login(student);
    await applyPreferences(_preferences);
  }

  static void _handleReminder() {
    _pendingDestination = const NotificationDestination(NotificationPage.reminders);
    inboxOpens.value++;
  }

  static Future<void> _consumeReminder() async {
    try {
      if (await _device.invokeMethod<bool>('consumeReminder') == true) _handleReminder();
    } on PlatformException {
      // The Android host may still be starting.
    } on MissingPluginException {
      // Some test and development hosts do not include the Android bridge.
    }
  }

  static Future<bool> requestPermission() async {
    try {
      // OneSignal owns its permission prompt when a push project is configured.
      if (pushAvailable) return await OneSignal.Notifications.requestPermission(true);
      if (deviceAvailable) return await _device.invokeMethod<bool>('request') == true;
    } catch (_) {}
    return false;
  }

  static Future<bool> testDevice() async {
    if (!deviceAvailable || !await requestPermission()) return false;
    try { return await _device.invokeMethod<bool>('test') == true; }
    catch (_) { return false; }
  }

  static Future<void> activateReminders(String scope) async {
    if (!deviceAvailable) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final rows = jsonDecode(prefs.getString('nu-personal-reminders-v1-$scope') ?? '[]');
      final prefsJson = jsonDecode(prefs.getString('nu-notification-preferences-$scope') ?? '{}');
      final enabled = prefsJson is! Map || prefsJson['notifications_enabled'] != false;
      final items = <Map<String, Object>>[];
      if (rows is List) {
        for (final row in rows.whereType<Map>()) {
          final due = DateTime.tryParse('${row['due_at'] ?? ''}');
          if (due == null || !due.isAfter(DateTime.now()) ||
              row['done'] == true || row['id'] is! String || row['title'] is! String) continue;
          items.add({'id': row['id'] as String, 'title': row['title'] as String, 'due': due.millisecondsSinceEpoch});
        }
      }
      await _device.invokeMethod<void>('setEnabled', enabled);
      await _device.invokeMethod<void>('schedule', items);
    } catch (_) {
      // The saved reminder remains in the app.
    }
  }

  static Future<void> loginStudent(String studentId) async {
    _student = studentId;
    if (pushAvailable) await OneSignal.login(studentId);
  }

  static Future<void> applyPreferences(Map<String, dynamic> preferences) async {
    _preferences = Map.of(preferences);
    if (deviceAvailable) {
      try { await _device.invokeMethod<void>('setEnabled', preferences['notifications_enabled'] != false); }
      catch (_) {}
    }
    if (!pushAvailable) return;
    String flag(String key, {bool fallback = true}) =>
        (preferences[key] is bool ? preferences[key] as bool : fallback)
        ? '1'
        : '0';
    final enabled = flag('notifications_enabled');
    if (enabled == '0') {
      await OneSignal.User.pushSubscription.optOut();
    } else if (OneSignal.Notifications.permission) {
      await OneSignal.User.pushSubscription.optIn();
    }
    await OneSignal.User.addTags({
      'nu_notifications': enabled,
      'nu_notify_tmas': flag('notify_tmas'),
      'nu_notify_exams': flag('notify_exams'),
      'nu_notify_results': flag('notify_results'),
      'nu_notify_fees': flag('notify_fees'),
      'nu_notify_general': flag('notify_general'),
    });
  }

  static Future<void> logoutStudent() async {
    _student = null;
    _pendingDestination = null;
    if (!pushAvailable) return;
    try { await OneSignal.logout(); } catch (_) {
      // Device sign-out remains available if the push service is unreachable.
    }
  }
}
