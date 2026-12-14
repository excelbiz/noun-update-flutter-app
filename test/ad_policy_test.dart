import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noun_update_student_app/core/ad_policy.dart';

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('Android uses the native news unit selected for this build', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;

    expect(AdPolicy.usesNativeNewsAd, isTrue);
    expect(
      AdPolicy.newsUnitId,
      admobTestMode
          ? 'ca-app-pub-3940256099942544/2247696110'
          : 'ca-app-pub-9566024781213403/7273372702',
    );
  });

  test('iOS keeps its own banner unit and desktop has no ad unit', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(AdPolicy.usesNativeNewsAd, isFalse);
    expect(
      AdPolicy.newsUnitId,
      admobTestMode ? 'ca-app-pub-3940256099942544/2934735716' : isNull,
    );

    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    expect(AdPolicy.usesNativeNewsAd, isFalse);
    expect(AdPolicy.newsUnitId, isNull);
  });
}
