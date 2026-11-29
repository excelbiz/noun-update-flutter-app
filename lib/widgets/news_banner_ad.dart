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

/// A single low profile banner in the published news list. Failures leave
/// no blank space and there are no overlays or ads on study or payment pages.
class NewsBannerAd extends StatelessWidget {
  const NewsBannerAd({super.key, required this.api, required this.accountId});
  final ApiClient api;
  final String? accountId;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge(
            [PremiumService.instance, Appearance.instance, AdPolicy.instance]),
        builder: (context, _) {
          final unit = AdPolicy.bannerId;
          final eligible = eligibleForNewsAds(
              accountId: accountId,
              unit: unit,
              premium: PremiumService.instance,
              dataSaver: Appearance.instance.dataSaver);
          if (!eligible) return const SizedBox.shrink();
          return LayoutBuilder(
              builder: (context, box) => box.maxWidth < AdSize.banner.width
                  ? const SizedBox.shrink()
                  : _NewsBanner(
                      key: ValueKey('$accountId-${AdPolicy.instance.revision}'),
                      api: api,
                      unit: unit!,
                      accountId: accountId!,
                    ));
        },
      );
}

class _NewsBanner extends StatefulWidget {
  const _NewsBanner(
      {super.key,
      required this.api,
      required this.unit,
      required this.accountId});
  final ApiClient api;
  final String unit, accountId;
  @override
  State<_NewsBanner> createState() => _NewsBannerState();
}

class _NewsBannerState extends State<_NewsBanner> {
  BannerAd? banner;
  bool loaded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) load();
    });
  }

  bool eligible(int session) =>
      mounted &&
      widget.api.sessionGeneration == session &&
      ModalRoute.of(context)?.isCurrent == true &&
      eligibleForNewsAds(
          accountId: widget.accountId,
          unit: widget.unit,
          premium: PremiumService.instance,
          dataSaver: Appearance.instance.dataSaver);

  Future<void> load() async {
    final session = widget.api.sessionGeneration;
    try {
      if (!eligible(session)) return;
      if (!admobTestMode) {
        final config = unpack(await widget.api.getJson('/ads/config'));
        if (config['news_banner'] != true) return;
      }
      final allowed = await AdPolicy.instance.consent(() => eligible(session));
      if (!allowed || !eligible(session)) return;
      await AdPolicy.instance.initialize();
      if (!eligible(session)) return;
      final ad = BannerAd(
        size: AdSize.banner,
        adUnitId: widget.unit,
        request: const AdRequest(nonPersonalizedAds: true),
        listener: BannerAdListener(
          onAdLoaded: (ad) {
            if (eligible(session) && mounted) setState(() => loaded = true);
          },
          onAdFailedToLoad: (ad, _) {
            if (banner == ad) banner = null;
            ad.dispose();
          },
        ),
      );
      banner = ad;
      await ad.load();
    } catch (_) {
      banner?.dispose();
      banner = null;
    }
  }

  @override
  void dispose() {
    banner?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ad = banner;
    if (!loaded || ad == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(children: [
        Text('Advertisement', style: Theme.of(context).textTheme.labelSmall),
        const SizedBox(height: 4),
        SizedBox(
            width: ad.size.width.toDouble(),
            height: ad.size.height.toDouble(),
            child: AdWidget(ad: ad)),
      ]),
    );
  }
}
