import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../core/api_client.dart';
import 'glass_components.dart';

/// Compact reading and discovery controls shared by the native study pages.
class StudySearch extends StatelessWidget {
  const StudySearch({
    super.key,
    required this.hint,
    this.controller,
    this.onChanged,
    this.onSubmit,
  });

  final String hint;
  final TextEditingController? controller;
  final ValueChanged<String>? onChanged, onSubmit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shape = OutlineInputBorder(
      borderRadius: BorderRadius.circular(15),
      borderSide: BorderSide(color: scheme.outlineVariant),
    );
    return TextField(
      controller: controller,
      textInputAction: TextInputAction.search,
      onChanged: onChanged,
      onSubmitted: onSubmit,
      decoration: InputDecoration(
        hintText: hint,
        filled: true,
        fillColor: scheme.surfaceContainer,
        prefixIcon: const Icon(CupertinoIcons.search, size: 18),
        suffixIcon: onSubmit == null
            ? null
            : IconButton(
                tooltip: 'Search',
                icon: const Icon(CupertinoIcons.arrow_right, size: 18),
                onPressed: () {
                  FocusScope.of(context).unfocus();
                  onSubmit!(controller?.text ?? '');
                },
              ),
        prefixIconColor: scheme.primary,
        border: shape,
        enabledBorder: shape,
        focusedBorder:
            shape.copyWith(borderSide: BorderSide(color: scheme.primary)),
      ),
    );
  }
}

class StudyNotice extends StatelessWidget {
  const StudyNotice({
    super.key,
    required this.title,
    required this.message,
    this.icon = CupertinoIcons.info_circle,
    this.action,
    this.onTap,
  });

  final String title, message;
  final IconData icon;
  final String? action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GlassSurface(
      radius: 17,
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            GlassLineIcon(icon, size: 35),
            const SizedBox(width: 10),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(title,
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(message,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.34,
                      )),
                ])),
          ]),
          if (action != null && onTap != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: onTap, child: Text(action!)),
            ),
        ],
      ),
    );
  }
}

class StudyError extends StatelessWidget {
  const StudyError({
    super.key,
    required this.feature,
    required this.error,
    required this.retry,
    this.signIn,
  });

  final String feature;
  final Object error;
  final VoidCallback retry;
  final VoidCallback? signIn;

  @override
  Widget build(BuildContext context) {
    final api = error is ApiException ? error as ApiException : null;
    final owner = api?.statusCode == 401;
    final missing = api?.code == 'NOT_AVAILABLE' ||
        (api?.statusCode == 404 && api?.code == null);
    return StudyNotice(
      icon: owner
          ? CupertinoIcons.person_crop_circle
          : CupertinoIcons.wifi_exclamationmark,
      title: owner ? 'Sign in to continue' : '$feature couldn’t load',
      message: missing
          ? 'This server hasn’t enabled the app connection for this feature yet.'
          : studentMessage(api, fallback: 'Check your connection, then try again.'),
      action: owner && signIn != null ? 'Sign in' : 'Try again',
      onTap: owner && signIn != null ? signIn : retry,
    );
  }
}

class PdfFileBadge extends StatelessWidget {
  const PdfFileBadge({super.key});

  @override
  Widget build(BuildContext context) => const GlassLineIcon(
        Icons.picture_as_pdf_rounded,
        tone: Color(0xffc73947),
        size: 40,
      );
}

class StudyFileRow extends StatelessWidget {
  const StudyFileRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailing,
  });

  final Widget icon;
  final String title, subtitle;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GlassSurface(
      radius: 17,
      child: Row(children: [
        Expanded(
            child: InkWell(
          borderRadius: BorderRadius.circular(17),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(11, 10, 8, 10),
            child: Row(children: [
              icon,
              const SizedBox(width: 10),
              Expanded(
                  child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w800),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 3),
                  Text(subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          height: 1.22),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis),
                ],
              )),
              const SizedBox(width: 4),
              const Icon(CupertinoIcons.chevron_right, size: 14),
            ]),
          ),
        )),
        if (trailing != null) trailing!,
      ]),
    );
  }
}
