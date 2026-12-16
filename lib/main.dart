import 'package:flutter/material.dart';

import 'app/noun_update_app.dart';
import 'core/notification_service.dart';
import 'core/api_client.dart';
import 'core/app_config.dart';
import 'core/appearance.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Appearance.instance.load();
  NotificationService.initialise(fetchAppId: () async {
    final edition = AppConfig.playStoreEdition ? 'play' : 'direct';
    final config = await ApiClient().getJson('/app/notifications/config?distribution=$edition');
    final data = config['data'];
    return data is Map && data['app_id'] is String ? data['app_id'] as String : null;
  });
  runApp(const NounUpdateApp());
}

