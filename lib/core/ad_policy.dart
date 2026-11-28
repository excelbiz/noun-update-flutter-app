import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

const admobTestMode = bool.fromEnvironment('ADMOB_TEST_ADS');

class AdPolicy extends ChangeNotifier {
  AdPolicy._();
  static final instance = AdPolicy._();

  Future<bool>? _sessionConsent;
  Future<InitializationStatus>? _initializing;
  bool privacyOptionsAvailable = false;
  int revision = 0;

  static String? get bannerId {
    if (kIsWeb) return null;
    final id = switch (defaultTargetPlatform) {
      TargetPlatform.android => admobTestMode
          ? 'ca-app-pub-3940256099942544/6300978111'
          : const String.fromEnvironment('ADMOB_ANDROID_BANNER_ID'),
      TargetPlatform.iOS => admobTestMode
          ? 'ca-app-pub-3940256099942544/2934735716'
          : const String.fromEnvironment('ADMOB_IOS_BANNER_ID'),
      _ => '',
    };
    return RegExp(r'^ca-app-pub-\d{16}/\d{10}$').hasMatch(id) ? id : null;
  }

  Future<bool> consent(FutureOr<bool> Function() stillVisible) async {
    if (bannerId == null || !await stillVisible()) return false;
    return _sessionConsent ??= _request(stillVisible).then((ok) {
      // If the visitor left before a consent form could be presented, a
      // later visit can ask again. A denied request never loads a banner.
      if (!ok) _sessionConsent = null;
      return ok;
    });
  }

  Future<bool> _request(FutureOr<bool> Function() stillVisible) async {
    final info = ConsentInformation.instance;
    try {
      final synced = Completer<bool>();
      info.requestConsentInfoUpdate(ConsentRequestParameters(), () {
        if (!synced.isCompleted) synced.complete(true);
      }, (_) {
        if (!synced.isCompleted) synced.complete(false);
      });
      if (!await synced.future.timeout(const Duration(seconds: 12)))
        return false;
      await _updatePrivacyOptions();
      if (!await stillVisible()) return false;
      final shown = Completer<bool>();
      ConsentForm.loadAndShowConsentFormIfRequired((error) {
        if (!shown.isCompleted) shown.complete(error == null);
      });
      if (!await shown.future) return false;
      await _updatePrivacyOptions();
      return await info.canRequestAds();
    } catch (_) {
      return false;
    }
  }

  Future<void> initialize() async {
    await MobileAds.instance.updateRequestConfiguration(
      RequestConfiguration(maxAdContentRating: MaxAdContentRating.g),
    );
    await (_initializing ??= MobileAds.instance.initialize())
        .timeout(const Duration(seconds: 12));
  }

  Future<void> _updatePrivacyOptions() async {
    privacyOptionsAvailable = await ConsentInformation.instance
            .getPrivacyOptionsRequirementStatus() ==
        PrivacyOptionsRequirementStatus.required;
    notifyListeners();
  }

  Future<void> privacyChoices() async {
    final changed = Completer<bool>();
    await ConsentForm.showPrivacyOptionsForm((error) {
      if (!changed.isCompleted) changed.complete(error == null);
    });
    if (!await changed.future)
      throw StateError('Could not open advertising choices.');
    _sessionConsent = null;
    revision++;
    await _updatePrivacyOptions();
  }
}
