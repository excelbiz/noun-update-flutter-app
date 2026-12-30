class AppConfig {
  const AppConfig._();

  static const apiBaseUrl = String.fromEnvironment(
    'NOUN_API_BASE_URL',
    defaultValue: 'https://nounupdate.com/api/v1',
  );

  static const version = String.fromEnvironment('NOUN_APP_VERSION', defaultValue: '0.10.42');
  static const supportWhatsAppNumber = '2349166272869';

  static const oneSignalAppId = String.fromEnvironment(
    'ONESIGNAL_APP_ID',
    defaultValue: '',
  );

  static const playStoreEdition = bool.fromEnvironment('PLAY_STORE_EDITION');

  static bool blocksExternalCheckout(Uri uri) => const {
    '/arena/redeem', '/wallet/fund', '/exam-summaries/quote', '/exam-summaries/purchase',
    '/premium/purchase', '/mock/activate', '/tma-solver/answer', '/study-hub/subscribe', '/semester-learning/activate',
  }.contains(uri.path) || RegExp(r'^/premium-papers/[1-9][0-9]*/buy$').hasMatch(uri.path);

  static const enableDemoFallback = bool.fromEnvironment(
    'ENABLE_DEMO_FALLBACK',
    defaultValue: false,
  );
}
