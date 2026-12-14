import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../core/ad_policy.dart';
import '../core/api_client.dart';
import '../core/appearance.dart';
import '../core/premium_service.dart';
import 'native_ui.dart';

bool eligibleForNewsAds({
  required String? accountId,
  required String? unit,
  required PremiumService premium,
  required bool dataSaver,
}) =>
    unit != null &&
    accountId != null &&
    premium.accountId == accountId &&
    premium.lastVerifiedAt != null &&
    premium.error == null &&
    !premium.suppressAds &&
    !dataSaver;

/// One ad after a story in the published news list.
class NewsFeedAd extends StatelessWidget {
  const NewsFeedAd({super.key, required this.api, required this.accountId});
  final ApiClient api;
  final String? accountId;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      PremiumService.instance,
      Appearance.instance,
      AdPolicy.instance,
    ]),
    builder: (context, _) {
      final unit = AdPolicy.newsUnitId;
      final eligible = eligibleForNewsAds(
        accountId: accountId,
        unit: unit,
        premium: PremiumService.instance,
        dataSaver: Appearance.instance.dataSaver,
      );
      if (!eligible) return const SizedBox.shrink();
      final native = AdPolicy.usesNativeNewsAd;
      return LayoutBuilder(
        builder: (context, box) {
          final minimumWidth = native ? 320 : AdSize.banner.width;
          if (box.maxWidth < minimumWidth) return const SizedBox.shrink();
          return _NewsAd(
            key: ValueKey('$accountId-${AdPolicy.instance.revision}'),
            api: api,
            unit: unit!,
            accountId: accountId!,
            native: native,
          );
        },
      );
    },
  );
}

class _NewsAd extends StatefulWidget {
  const _NewsAd({
    super.key,
    required this.api,
    required this.unit,
    required this.accountId,
    required this.native,
  });
  final ApiClient api;
  final String unit, accountId;
  final bool native;
  @override
  State<_NewsAd> createState() => _NewsAdState();
}

class _NewsAdState extends State<_NewsAd> {
  AdWithView? _ad;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_load());
    });
  }

  bool _eligible(int session) =>
      mounted &&
      widget.api.sessionGeneration == session &&
      ModalRoute.of(context)?.isCurrent == true &&
      eligibleForNewsAds(
        accountId: widget.accountId,
        unit: widget.unit,
        premium: PremiumService.instance,
        dataSaver: Appearance.instance.dataSaver,
      );

  Future<void> _load() async {
    final session = widget.api.sessionGeneration;
    try {
      if (!_eligible(session)) return;
      if (!admobTestMode) {
        final config = unpack(await widget.api.getJson('/ads/config'));
        if (config['news_banner'] != true) return;
      }
      final allowed = await AdPolicy.instance.consent(() => _eligible(session));
      if (!allowed || !_eligible(session)) return;
      await AdPolicy.instance.initialize();
      if (!_eligible(session) || !mounted) return;
      const request = AdRequest(nonPersonalizedAds: true);
      final ad = widget.native
          ? NativeAd(
              adUnitId: widget.unit,
              request: request,
              nativeTemplateStyle: _nativeTemplate(
                Theme.of(context).colorScheme,
              ),
              listener: NativeAdListener(
                onAdLoaded: (ad) => _show(ad, session),
                onAdFailedToLoad: (ad, _) => _disposeAd(ad),
              ),
            )
          : BannerAd(
              size: AdSize.banner,
              adUnitId: widget.unit,
              request: request,
              listener: BannerAdListener(
                onAdLoaded: (ad) => _show(ad, session),
                onAdFailedToLoad: (ad, _) => _disposeAd(ad),
              ),
            );
      _ad = ad;
      await ad.load();
    } catch (_) {
      _disposeAd(_ad);
    }
  }

  NativeTemplateStyle _nativeTemplate(ColorScheme colors) =>
      NativeTemplateStyle(
        templateType: TemplateType.small,
        mainBackgroundColor: colors.surfaceContainerLow,
        cornerRadius: 14,
        primaryTextStyle: NativeTemplateTextStyle(textColor: colors.onSurface),
        secondaryTextStyle: NativeTemplateTextStyle(
          textColor: colors.onSurfaceVariant,
        ),
        tertiaryTextStyle: NativeTemplateTextStyle(
          textColor: colors.onSurfaceVariant,
        ),
        callToActionTextStyle: NativeTemplateTextStyle(
          backgroundColor: colors.primary,
          textColor: colors.onPrimary,
          style: NativeTemplateFontStyle.bold,
        ),
      );

  void _show(Ad ad, int session) {
    if (!identical(ad, _ad)) return;
    if (!_eligible(session)) {
      _disposeAd(ad);
      return;
    }
    setState(() => _loaded = true);
  }

  void _disposeAd(Ad? ad) {
    if (ad == null || !identical(ad, _ad)) return;
    _ad = null;
    unawaited(ad.dispose().catchError((Object _) {}));
  }

  @override
  void dispose() {
    _disposeAd(_ad);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ad = _ad;
    if (!_loaded || ad == null) return const SizedBox.shrink();
    if (ad is NativeAd) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: SizedBox(width: 400, height: 120, child: AdWidget(ad: ad)),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        children: [
          Text('Advertisement', style: Theme.of(context).textTheme.labelSmall),
          const SizedBox(height: 4),
          SizedBox(
            width: AdSize.banner.width.toDouble(),
            height: AdSize.banner.height.toDouble(),
            child: AdWidget(ad: ad),
          ),
        ],
      ),
    );
  }
}
