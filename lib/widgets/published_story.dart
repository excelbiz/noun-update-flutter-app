import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/app_config.dart';
import '../core/appearance.dart';
import '../core/published_updates.dart';
import 'glass_components.dart';

String? publishedImageUrl(Object? value) {
  if (value is! String || value.trim().isEmpty) return null;
  final base = Uri.tryParse(AppConfig.apiBaseUrl);
  final image = Uri.tryParse(value.trim());
  if (image == null || base == null) return null;
  final site = Uri(
    scheme: base.scheme,
    host: base.host,
    port: base.hasPort ? base.port : null,
  );
  final photo = site.resolveUri(image);
  if (photo.host.isEmpty || photo.userInfo.isNotEmpty) return null;
  // Older posts sometimes store the site's own photo URL with http.
  if (photo.scheme == 'http' && photo.host == base.host) {
    return photo.replace(scheme: 'https', port: 443).toString();
  }
  return photo.scheme == 'https' ? photo.toString() : null;
}

String publishedDate(BuildContext context, DateTime? value) => value == null
    ? ''
    : MaterialLocalizations.of(context).formatMediumDate(value.toLocal());

/// Fixed-size covers keep the feed stable while images decode.
class StoryArtwork extends StatelessWidget {
  const StoryArtwork({
    super.key,
    required this.url,
    this.cacheWidth = 800,
    this.showFallbackIcon = true,
    this.fit = BoxFit.cover,
  });

  final String? url;
  final int cacheWidth;
  final bool showFallbackIcon;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [scheme.primaryContainer, scheme.surfaceContainer],
        ),
      ),
      child: showFallbackIcon
          ? Center(
              child: Icon(
                Icons.article_outlined,
                color: scheme.primary,
                size: cacheWidth <= 300 ? 23 : 33,
              ),
            )
          : null,
    );
    if (url == null) return ExcludeSemantics(child: fallback);
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(child: fallback),
        Image.network(
          url!,
          fit: fit,
          cacheWidth: Appearance.instance.dataSaver ? (cacheWidth > 480 ? 480 : cacheWidth) : cacheWidth,
          excludeFromSemantics: true,
          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
        ),
      ],
    );
  }
}

class PublishedStoryCard extends StatelessWidget {
  const PublishedStoryCard({
    super.key,
    required this.post,
    required this.onTap,
    this.featured = false,
  });

  final PublishedPost post;
  final VoidCallback onTap;
  final bool featured;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final url = publishedImageUrl(post.data['image_url']);
    final date = publishedDate(context, post.publishedAt);
    final category = post.source.storyLabel;
    final metadata = [
      category.toUpperCase(),
      if (date.isNotEmpty) date,
    ].join('  ·  ');
    final heading = Text(
      post.title,
      maxLines: featured ? 3 : 2,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.titleSmall?.copyWith(
        color: scheme.onSurface,
        fontSize: featured ? 21 : 16,
        fontWeight: FontWeight.w800,
        height: 1.25,
      ),
    );
    if (featured) {
      return GlassSurface(
        radius: 18,
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (url != null)
              LayoutBuilder(
                builder: (context, constraints) {
                  final height = (constraints.maxWidth / 1.95).clamp(
                    130.0,
                    210.0,
                  );
                  return ClipRRect(
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(16),
                    ),
                    child: SizedBox(
                      height: height,
                      child: StoryArtwork(
                        url: url,
                        cacheWidth: math.min(
                          1000,
                          math.max(
                            640,
                            (constraints.maxWidth *
                                    MediaQuery.devicePixelRatioOf(context))
                                .round(),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 13, 14, 15),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          metadata,
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: scheme.primary,
                            letterSpacing: .45,
                          ),
                        ),
                        const SizedBox(height: 3),
                        heading,
                        if (post.excerpt.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            post.excerpt,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 9),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      shape: BoxShape.circle,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(7),
                      child: Icon(
                        Icons.arrow_outward_rounded,
                        size: 16,
                        color: scheme.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return GlassSurface(
      radius: 14,
      padding: const EdgeInsets.all(10),
      onTap: onTap,
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: SizedBox(
              width: 84,
              height: 70,
              child: StoryArtwork(url: url, cacheWidth: 240),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  metadata,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: .25,
                    color: scheme.primary,
                  ),
                ),
                const SizedBox(height: 3),
                heading,
                if (post.excerpt.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    post.excerpt,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.35,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 4),
          Icon(
            Icons.chevron_right_rounded,
            size: 18,
            color: scheme.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}
