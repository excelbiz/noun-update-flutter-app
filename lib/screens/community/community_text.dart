import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../core/content_links.dart';

const communityReportReasons = [
  'Harassment or abuse',
  'Spam or scam',
  'Inappropriate material',
  'Copyright or privacy',
  'Other',
];

const communityReactions = {
  'like': ('👍', 'Like'),
  'love': ('❤️', 'Love'),
  'support': ('🙌', 'Support'),
  'celebrate': ('🎉', 'Celebrate'),
  'laugh': ('😂', 'Laugh'),
  'wow': ('😮', 'Wow'),
};

Future<String?> askCommunityReport(BuildContext context) => showDialog<String>(
  context: context,
  builder: (context) => SimpleDialog(
    title: const Text('Why are you reporting this?'),
    children: [
      for (final reason in communityReportReasons)
        SimpleDialogOption(
          onPressed: () => Navigator.pop(context, reason),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Text(reason),
          ),
        ),
    ],
  ),
);

/// Older local messages may include arbitrary text. Only first-party links get a tap target.
class CommunityText extends StatefulWidget {
  const CommunityText(this.text, {super.key, this.style});
  final String text;
  final TextStyle? style;

  @override
  State<CommunityText> createState() => _CommunityTextState();
}

class _CommunityTextState extends State<CommunityText> {
  static final _links = RegExp(
    r'(?:https?://|www\.)[^\s<>"\x27]+|(?<![a-z0-9_.@-])(?:[a-z0-9-]+\.)*(?:nounupdate\.com|nou\.edu\.ng|noun\.edu\.ng|nouonline\.net|mylearningspace\.nouedu2\.net)(?![a-z0-9.-])(?:/[^\s<>"\x27]*)?',
    caseSensitive: false,
  );
  static const _roots = ['nou.edu.ng', 'noun.edu.ng', 'nounupdate.com'];
  static const _other = {
    'nouonline.net',
    'www.nouonline.net',
    'admissions.nouonline.net',
    'mylearningspace.nouedu2.net',
  };
  final _recognizers = <TapGestureRecognizer>[];

  void _clear() {
    for (final item in _recognizers) {
      item.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _clear();
    final text = widget.text;
    final spans = <InlineSpan>[];
    var start = 0;
    for (final match in _links.allMatches(text)) {
      final value = match.group(0)!;
      final link = value.replaceFirst(RegExp(r'[.,!?;\])}]+$'), '');
      final uri = Uri.tryParse(
        link.startsWith(RegExp(r'https?://', caseSensitive: false))
            ? link
            : 'https://$link',
      );
      final host = uri?.host.toLowerCase() ?? '';
      if (uri == null ||
          uri.userInfo.isNotEmpty ||
          (uri.hasPort && uri.port != 80 && uri.port != 443) ||
          !(_other.contains(host) ||
              _roots.any((root) => host == root || host.endsWith('.$root')))) {
        continue;
      }
      // Preserve punctuation surrounding a URL as regular text.
      if (match.start > start)
        spans.add(TextSpan(text: text.substring(start, match.start)));
      final recognizer = TapGestureRecognizer()
        ..onTap = () =>
            openContentLink(uri.replace(scheme: 'https', port: 443));
      _recognizers.add(recognizer);
      spans.add(
        TextSpan(
          text: link,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurface,
            decoration: TextDecoration.underline,
            fontWeight: FontWeight.w700,
          ),
          recognizer: recognizer,
        ),
      );
      start = match.start + link.length;
    }
    if (start < text.length) spans.add(TextSpan(text: text.substring(start)));
    return Text.rich(TextSpan(children: spans), style: widget.style);
  }
}
