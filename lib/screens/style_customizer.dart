import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/appearance.dart';
import '../core/green_glass.dart';
import '../core/personal_style.dart';
import '../core/premium_service.dart';
import '../widgets/glass_components.dart';
import '../widgets/native_ui.dart';
import '../widgets/scholar_card.dart';

class StyleCustomizer extends StatefulWidget {
  const StyleCustomizer({super.key, required this.api, this.profileOnly = false, this.name});
  final ApiClient api;
  final bool profileOnly;
  final String? name;

  @override
  State<StyleCustomizer> createState() => _StyleCustomizerState();
}

class _StyleCustomizerState extends State<StyleCustomizer> {
  final appearance = Appearance.instance;
  late GlassStyle style = appearance.glassStyle ?? GlassStyle.fromLegacy(PremiumService.instance.effectiveSkin);
  late ScholarStyle profile = appearance.scholarStyle ?? ScholarStyle.classic;
  late bool dark = Theme.of(context).brightness == Brightness.dark;
  bool saving = false;
  int _previewSection = 0;

  Future<void> _apply() async {
    setState(() => saving = true);
    try {
      await appearance.change(style: widget.profileOnly ? null : style,
        profileStyle: widget.profileOnly ? profile : null, api: widget.api);
      if (mounted) Navigator.pop(context);
    } on AppearanceSyncException {
      if (mounted) {
        nuMessage(context, 'Style saved on this device. It will sync when you reconnect.');
        Navigator.pop(context);
      }
    } catch (_) {
      if (mounted) nuMessage(context, 'The style could not be saved. Please try again.');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => NuPage(
    title: widget.profileOnly ? 'Profile styles' : 'Premium styles',
    child: ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Wrap(
          spacing: 8, runSpacing: 6,
          children: widget.profileOnly
              ? [for (final item in ScholarStyle.values)
                  ChoiceChip(label: Text(item.label), avatar: Icon(item.icon, size: 16),
                    selected: profile == item, onSelected: saving ? null : (_) => setState(() => profile = item))]
              : [for (final item in GlassStyle.values)
                  ChoiceChip(label: Text(item.label), avatar: CircleAvatar(backgroundColor: Color(item.lightAccent)),
                    selected: style == item, onSelected: saving ? null : (_) => setState(() => style = item))],
        ),
        const SizedBox(height: 12),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Preview dark mode'),
          value: dark,
          onChanged: saving ? null : (value) => setState(() => dark = value),
        ),
        const SizedBox(height: 8),
        Theme(
          data: buildGreenGlass(brightness: dark ? Brightness.dark : Brightness.light,
              fontFamily: appearance.family, style: style),
          child: Builder(builder: (context) {
            final colors = Theme.of(context).colorScheme;
            return DecoratedBox(
              decoration: BoxDecoration(color: colors.surfaceContainer, borderRadius: BorderRadius.circular(19)),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (!widget.profileOnly) ...[
                    GlassSegments(labels: const ['Home','Profile','Wallet'], selected: _previewSection,
                      onSelected: (value) => setState(() => _previewSection=value)),
                    const SizedBox(height: 10),
                  ],
                  if(widget.profileOnly || _previewSection==1)
                    ScholarCard(name: widget.name ?? 'Your student profile', style: profile, caption: profile.label),
                  if(!widget.profileOnly && _previewSection==0)...[
                    const GlassHero(title: 'Good evening', subtitle: 'Your study dashboard', icon: Icons.waving_hand_outlined),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(value: .6, borderRadius: BorderRadius.circular(8)),
                    const SizedBox(height: 10),
                    GlassAction(label:'Preview profile',onPressed:()=>setState(()=>_previewSection=1),icon:Icons.person_outline),
                  ],
                  if(!widget.profileOnly && _previewSection==2)...[
                    const GlassHero(title:'Central Wallet',subtitle:'Balance card preview',icon:Icons.account_balance_wallet_outlined),
                    const SizedBox(height:8),
                    GlassRow(icon:Icons.receipt_long_outlined,title:'Transaction list preview',compact:true),
                  ],
                ]),
              ),
            );
          }),
        ),
        const SizedBox(height: 12),
        FilledButton(onPressed: saving ? null : _apply,
          child: Text(saving ? 'Saving…' : 'Apply style')),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            TextButton(onPressed: saving ? null : () => Navigator.pop(context), child: const Text('Cancel')),
            TextButton(onPressed: saving ? null : () => setState(() {
              style = GlassStyle.classic;
              profile = ScholarStyle.classic;
            }), child: const Text('Preview default')),
          ],
        ),
      ],
    ),
  );
}
