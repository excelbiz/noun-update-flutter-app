class AppConfig {
  const AppConfig._();

  static const apiBaseUrl = String.fromEnvironment(
    'NOUN_API_BASE_URL',
    defaultValue: 'https://nounupdate.com/api/v1',
  );

  static const version = String.fromEnvironment('NOUN_APP_VERSION', defaultValue: '0.10.26');
  static const supportWhatsAppNumber = '2349166272869';

  static const oneSignalAppId = String.fromEnvironment(
    'ONESIGNAL_APP_ID',
    defaultValue: '',
  );

  static const enableDemoFallback = bool.fromEnvironment(
    'ENABLE_DEMO_FALLBACK',
    defaultValue: false,
  );
}
