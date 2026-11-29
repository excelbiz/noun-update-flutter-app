import 'package:flutter/foundation.dart';
import 'package:onesignal_flutter/onesignal_flutter.dart';

import 'app_config.dart';
import 'notification_destination.dart';

class NotificationService {
  const NotificationService._();
  static bool get pushAvailable => AppConfig.oneSignalAppId.isNotEmpty;
  static final inboxUpdates = ValueNotifier<int>(0);
  static final inboxOpens = ValueNotifier<int>(0);
  static NotificationDestination? _pendingDestination;

  static NotificationDestination? takeDestination() {
    final destination = _pendingDestination;
    _pendingDestination = null;
    return destination;
  }

  static void initialise() {
    if (!pushAvailable) return;
    OneSignal.initialize(AppConfig.oneSignalAppId);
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
  }

  static Future<bool> requestPermission() async {
    if (!pushAvailable) return false;
    return OneSignal.Notifications.requestPermission(false);
  }

  static Future<void> loginStudent(String studentId) async {
    if (AppConfig.oneSignalAppId.isEmpty) return;
    await OneSignal.login(studentId);
  }

  static Future<void> applyPreferences(Map<String, dynamic> preferences) async {
    if (AppConfig.oneSignalAppId.isEmpty) return;
    String flag(String key, {bool fallback = true}) =>
        (preferences[key] is bool ? preferences[key] as bool : fallback)
        ? '1'
        : '0';
    final enabled = flag('notifications_enabled');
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
    if (AppConfig.oneSignalAppId.isEmpty) return;
    _pendingDestination = null;
    await OneSignal.logout();
  }
}
