import 'package:flutter/material.dart';

import '../core/appearance.dart';
import '../core/app_config.dart';
import '../core/feature_help.dart';
import '../widgets/feature_guidance.dart';
import '../widgets/native_ui.dart';

class AppGuide extends StatefulWidget {
  const AppGuide({super.key, required this.onOpen});
  final ValueChanged<String> onOpen;

  @override
  State<AppGuide> createState() => _AppGuideState();
}

class _AppGuideState extends State<AppGuide> {
  String _search = '';
  bool _saving = false;

  void _open(String id) {
    Navigator.pop(context);
    widget.onOpen(id);
  }

  Future<void> _guided(bool value) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await Appearance.instance.setGuidedHelp(value);
    } catch (_) {
      if (mounted)
        nuMessage(context, 'Your introduction preference could not be saved.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => NuPage(
    title: 'App guide',
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const NuTitle(
          'What would you like to do?',
          subtitle: 'Choose a tool to see what it does and try the steps one at a time.',
        ),
        NuPanel(
          padding: 0,
          child: Column(
            children: [
              SwitchListTile(
                title: const Text('Show first-use introductions'),
                subtitle: const Text(
                  'Show a brief walkthrough the first time you open each feature.',
                ),
                value: Appearance.instance.guidedHelp,
                onChanged: _saving ? null : _guided,
              ),
              ListTile(
                leading: const Icon(Icons.format_size),
                title: const Text('Make the text larger'),
                subtitle: const Text(
                  'Open Settings and choose Large or Extra Large.',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _open('settings'),
              ),
            ],
          ),
        ),
        TextField(
          onChanged: (value) =>
              setState(() => _search = value.trim().toLowerCase()),
          decoration: const InputDecoration(
            labelText: 'Find a feature',
            prefixIcon: Icon(Icons.search),
          ),
        ),
        const SizedBox(height: 10),
        for (final guide in featureHelp.where(
          (g) => (!AppConfig.playStoreEdition || !const {'wallet','hire-project-writer','premium','tma-solver','exam-summary','mock','course-summary'}.contains(g.id)) && '${g.title} ${g.purpose} ${g.aliases.join(' ')}'
              .toLowerCase()
              .contains(_search),
        ))
          NuPanel(
            padding: 0,
            child: ListTile(
              title: Text(
                guide.title,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(guide.purpose),
              minVerticalPadding: 10,
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showFeatureGuide(
                context,
                guide,
                onOpen: guide.openTool ? () => _open(guide.id) : null,
              ),
            ),
          ),
      ],
    ),
  );
}
