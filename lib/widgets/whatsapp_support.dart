import 'package:flutter/material.dart';

import '../core/content_links.dart';
import 'native_ui.dart';

final whatsAppSupportUri = Uri.https('wa.me', '/2349166272869');

class WhatsAppSupport extends StatelessWidget {
  const WhatsAppSupport({super.key, this.iconOnly = false});

  final bool iconOnly;

  Future<void> _open(BuildContext context) async {
    if (!await openContentLink(whatsAppSupportUri) && context.mounted) {
      nuMessage(context, 'Could not open WhatsApp. Try again shortly.');
    }
  }

  @override
  Widget build(BuildContext context) {
    const icon = ExcludeSemantics(
      child: SizedBox.square(
        dimension: 26,
        child: Stack(
          children: [
            Icon(Icons.chat_bubble_rounded, color: Color(0xff16854e), size: 26),
            Positioned(
              left: 7,
              top: 5,
              child: Icon(Icons.call_rounded, color: Colors.white, size: 13),
            ),
          ],
        ),
      ),
    );
    if (iconOnly) {
      return IconButton(
        tooltip: 'WhatsApp support',
        icon: icon,
        onPressed: () => _open(context),
      );
    }
    return ListTile(
      leading: icon,
      title: const Text('WhatsApp support'),
      subtitle: const Text('Chat with NOUN Update'),
      trailing: const Icon(Icons.open_in_new_rounded, size: 17),
      onTap: () => _open(context),
    );
  }
}
