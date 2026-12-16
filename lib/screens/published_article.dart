import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/appearance.dart';
import '../core/content_links.dart';
import '../core/published_updates.dart';
import '../widgets/native_ui.dart';
import '../widgets/published_story.dart';

class ArticlePage extends StatefulWidget {
  const ArticlePage({required this.api, required this.item, super.key});

  final ApiClient api;
  final Map<String, dynamic> item;

  @override
  State<ArticlePage> createState() => _ArticlePageState();
}

class _ArticlePageState extends State<ArticlePage> {
  late Future<Map<String, dynamic>> _article = _load();

  Future<Map<String, dynamic>> _load() => widget.api
      .getJson('/posts/${widget.item['category']}/${widget.item['id']}')
      .then(unpack);

  Future<void> _open(Uri url) async {
    if (!await openContentLink(url) && mounted) {
      nuMessage(context, 'This link could not be opened.');
    }
  }

  @override
  Widget build(BuildContext context) => NuPage(
    title: 'NOUN Update',
    child: FutureBuilder<Map<String, dynamic>>(
      future: _article,
      builder: (context, snapshot) {
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final data = snapshot.data ?? widget.item;
        final siteLink = contentLink(
          data['url'],
          relativeTo: articleBase(null),
        );
        final base = articleBase(siteLink?.toString());
        final cover =
            publishedImageUrl(data['image_url']) ??
            publishedImageUrl(widget.item['image_url']);
        final date = publishedDate(
          context,
          DateTime.tryParse('${data['published_at'] ?? ''}'),
        );
        final category = PostSource.values
            .where((source) => source.name == data['category'])
            .firstOrNull;
        final metadata = [
          if (category != null) category.storyLabel,
          if (date.isNotEmpty) date,
        ].join(' · ');
        final body = '${data['content_text'] ?? ''}'.trim();
        final blocks = records(data['body_blocks']);
        final ready =
            snapshot.connectionState == ConnectionState.done &&
            !snapshot.hasError;
        final bodyStyle = (theme.textTheme.bodyLarge ?? const TextStyle())
            .copyWith(fontSize: 17, height: 1.6, color: scheme.onSurface);
        final lead = '${data['excerpt'] ?? ''}'.trim();
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 710),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 19, 20, 44),
              children: [
                if (metadata.isNotEmpty)
                  Text(
                    metadata,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                const SizedBox(height: 8),
                Semantics(
                  header: true,
                  child: Text(
                    '${data['title'] ?? widget.item['title'] ?? 'Article'}',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontFamily: 'NUReading',
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.35,
                      height: 1.14,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                if (cover != null) ...[
                  const SizedBox(height: 18),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: AspectRatio(
                      aspectRatio: 1.65,
                      child: Semantics(button: true, label: 'View full article image',
                        child: InkWell(
                          onTap: () => showDialog<void>(context: context, builder: (context) => Dialog.fullscreen(
                            child: Stack(fit: StackFit.expand, children: [
                              InteractiveViewer(maxScale: 4, child: Image.network(cover, fit: BoxFit.contain,
                                errorBuilder: (_, _, _) => const Center(child: Text('This image could not load.')))),
                              Align(alignment: AlignmentDirectional.topEnd, child: SafeArea(child: CloseButton(onPressed: () => Navigator.pop(context)))),
                            ]),
                          )),
                          child: Appearance.instance.dataSaver
                              ? const Center(child: Text('View article image'))
                              : StoryArtwork(url: cover, cacheWidth: 1200, fit: BoxFit.contain),
                        )),

                    ),
                  ),
                ],
                const SizedBox(height: 15),
                const Divider(),
                const SizedBox(height: 12),
                if (ready && blocks.isNotEmpty)
                  for (final block in blocks)
                    _block(context, block, base, cover, bodyStyle)
                else if (ready && body.isNotEmpty)
                  for (final paragraph in body.split(RegExp(r'\n[ \t]*\n')))
                    _block(context, {'text': paragraph}, base, cover, bodyStyle)
                else if (lead.isNotEmpty)
                  _block(context, {'text': lead}, base, cover, bodyStyle),
                if (snapshot.hasError)
                  AsyncError(
                    'The full story could not load.',
                    () => setState(() {
                      _article = _load();
                    }),
                  )
                else if (!ready)
                  const LinearProgressIndicator(minHeight: 2),
                if (siteLink != null && ready) ...[
                  const Divider(),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: () => _open(siteLink),
                      icon: const Icon(Icons.open_in_new, size: 17),
                      label: const Text('Open on NOUN Update'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    ),
  );

  Widget _block(
    BuildContext context,
    Map<String, dynamic> block,
    Uri base,
    String? cover,
    TextStyle bodyStyle,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final type = block['type'];
    if (type == 'table') {
      return _ArticleTable(block: block, base: base, style: bodyStyle, onLink: _open);
    }
    if (type == 'image') {
      final image = publishedImageUrl(block['url']);
      final link = contentLink(block['href'], relativeTo: base);
      if (image == null || (cover == image && link == null)) {
        return const SizedBox.shrink();
      }
      final description = '${block['text'] ?? ''}'.trim();
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: _ArticleImage(
          key: ValueKey(image), url: image, description: description,
          onLink: link == null ? null : () => _open(link),
        ),
      );
    }

    final heading = type == 'heading';
    final caption = type == 'caption';
    final style = heading
        ? bodyStyle.copyWith(
            fontSize: 22,
            height: 1.25,
            fontWeight: FontWeight.w700,
          )
        : caption
        ? bodyStyle.copyWith(fontSize: 14, color: scheme.onSurfaceVariant)
        : bodyStyle;
    Widget paragraph = _ArticleParagraph(
      runs: articleRuns(block, base),
      style: style,
      onLink: _open,
    );
    if (heading) paragraph = Semantics(header: true, child: paragraph);
    if (type == 'bullet') {
      paragraph = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 12),
            child: Text('•', style: bodyStyle.copyWith(color: scheme.primary)),
          ),
          Expanded(child: paragraph),
        ],
      );
    }
    if (type == 'quote') {
      paragraph = DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          border: BorderDirectional(
            start: BorderSide(color: scheme.primary, width: 3),
          ),
        ),
        child: Padding(padding: const EdgeInsets.all(13), child: paragraph),
      );
    }
    return Padding(
      padding: EdgeInsets.only(
        top: heading ? 8 : 0,
        bottom: type == 'bullet' ? 8 : 16,
      ),
      child: paragraph,
    );
  }
}

class _ArticleTable extends StatefulWidget {
  const _ArticleTable({
    required this.block,
    required this.base,
    required this.style,
    required this.onLink,
  });

  final Map<String, dynamic> block;
  final Uri base;
  final TextStyle style;
  final Future<void> Function(Uri) onLink;

  @override
  State<_ArticleTable> createState() => _ArticleTableState();
}

class _ArticleTableState extends State<_ArticleTable> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rawRows = (widget.block['rows'] as List? ?? []).whereType<List>();
    final caption = widget.block['caption'];
    final rows = <List<_TableCellData>>[];
    var columns = 0;
    for (final rawRow in rawRows) {
      final row = <_TableCellData>[
        if (rows.isNotEmpty)
          for (final cell in rows.last)
            if (cell.rowsLeft > 1) cell.continueInNextRow(),
      ];
      var start = 0;
      for (final cell in rawRow.whereType<Map<String, dynamic>>()) {
        final span = ((cell['colspan'] as int?) ?? 1).clamp(1, 30).toInt();
        for (final occupied in [...row]..sort((a, b) => a.start.compareTo(b.start))) {
          if (start < occupied.end && start + span > occupied.start) start = occupied.end;
        }
        row.add(_TableCellData(start, span, (cell['rowspan'] as int?) ?? 1, cell));
        start += span;
      }
      if (row.isEmpty) continue;
      row.sort((a, b) => a.start.compareTo(b.start));
      if (row.last.end > columns) columns = row.last.end;
      rows.add(row);
    }
    if (rows.isEmpty) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 19),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (caption is Map<String, dynamic> && '${caption['text'] ?? ''}'.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _ArticleParagraph(
                runs: articleRuns(caption, widget.base),
                style: widget.style.copyWith(fontWeight: FontWeight.w700),
                onLink: widget.onLink,
              ),
            ),
          LayoutBuilder(builder: (context, constraints) {
            final width = (columns * 124.0).clamp(constraints.maxWidth, double.infinity).toDouble();
            final scrollable = width > constraints.maxWidth;
            return ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: DecoratedBox(
                decoration: BoxDecoration(border: Border.all(color: colors.outlineVariant)),
                child: Scrollbar(
                  controller: _scroll,
                  thumbVisibility: scrollable,
                  child: SingleChildScrollView(
                    controller: _scroll,
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.only(bottom: scrollable ? 9 : 0),
                    child: SizedBox(
                      width: width,
                      child: Column(
                        children: [
                          for (final row in rows)
                            IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  for (var index = 0; index < row.length; index++) ...[
                                    if (row[index].start > (index == 0 ? 0 : row[index - 1].end))
                                      Spacer(flex: row[index].start - (index == 0 ? 0 : row[index - 1].end)),
                                    Expanded(flex: row[index].span, child: _cell(row[index], row == rows.last)),
                                  ],
                                  if (row.last.end < columns) Spacer(flex: columns - row.last.end),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _cell(_TableCellData cell, bool lastRow) {
    final colors = Theme.of(context).colorScheme;
    final header = cell.data['header'] == true;
    final rule = BorderSide(color: colors.outlineVariant);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: header ? colors.secondaryContainer : colors.surfaceContainerLow,
        border: BorderDirectional(
          end: rule,
          bottom: cell.rowsLeft == 1 || lastRow ? rule : BorderSide.none,
        ),
      ),
      child: cell.continued
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
              child: Semantics(
                header: header,
                child: _ArticleParagraph(
                  runs: articleRuns(cell.data, widget.base),
                  style: widget.style.copyWith(
                    fontSize: 15,
                    height: 1.4,
                    color: header ? colors.onSecondaryContainer : colors.onSurface,
                    fontWeight: header ? FontWeight.w700 : null,
                  ),
                  onLink: widget.onLink,
                ),
              ),
            ),
    );
  }
}

class _TableCellData {
  const _TableCellData(this.start, this.span, this.rowsLeft, this.data, {this.continued = false});
  final int start, span, rowsLeft;
  final Map<String, dynamic> data;
  final bool continued;
  int get end => start + span;

  _TableCellData continueInNextRow() =>
      _TableCellData(start, span, rowsLeft - 1, data, continued: true);
}

class _ArticleParagraph extends StatefulWidget {
  const _ArticleParagraph({
    required this.runs,
    required this.style,
    required this.onLink,
  });

  final List<ArticleRun> runs;
  final TextStyle style;
  final Future<void> Function(Uri) onLink;

  @override
  State<_ArticleParagraph> createState() => _ArticleParagraphState();
}

class _ArticleParagraphState extends State<_ArticleParagraph> {
  final _recognizers = <Uri, TapGestureRecognizer>{};

  @override
  void didUpdateWidget(covariant _ArticleParagraph oldWidget) {
    super.didUpdateWidget(oldWidget);
    final used = widget.runs.map((run) => run.url).toSet();
    for (final url in _recognizers.keys.toList()) {
      if (!used.contains(url)) _recognizers.remove(url)?.dispose();
    }
  }

  TapGestureRecognizer _recognizer(Uri url) => _recognizers.putIfAbsent(
    url,
    () => TapGestureRecognizer()..onTap = () => unawaited(widget.onLink(url)),
  );

  @override
  void dispose() {
    for (final recognizer in _recognizers.values) {
      recognizer.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final linkColor = Theme.of(context).colorScheme.primary;
    return SelectableText.rich(
      TextSpan(
        children: [
          for (final run in widget.runs)
            TextSpan(
              text: run.text,
              recognizer: run.url == null ? null : _recognizer(run.url!),
              style: TextStyle(
                fontWeight: run.bold || run.url != null
                    ? FontWeight.w700
                    : null,
                fontStyle: run.italic ? FontStyle.italic : null,
                color: run.url == null ? null : linkColor,
                decoration: run.url == null ? null : TextDecoration.underline,
                decorationColor: run.url == null ? null : linkColor,
              ),
            ),
        ],
      ),
      style: widget.style,
    );
  }
}


class _ArticleImage extends StatefulWidget {
  const _ArticleImage({super.key, required this.url, required this.description, this.onLink});
  final String url, description;
  final VoidCallback? onLink;
  @override
  State<_ArticleImage> createState() => _ArticleImageState();
}

class _ArticleImageState extends State<_ArticleImage> {
  bool _requested = false;

  @override
  Widget build(BuildContext context) {
    if (Appearance.instance.dataSaver && !_requested) {
      return OutlinedButton.icon(
        icon: const Icon(Icons.image_outlined),
        label: Text(widget.description.isEmpty ? 'Load image' : 'Load image · ${widget.description}'),
        onPressed: () => setState(() => _requested = true),
      );
    }
    final picture = ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image.network(
        widget.url, width: double.infinity, fit: BoxFit.contain,
        semanticLabel: widget.description.isEmpty ? null : widget.description,
        errorBuilder: (_, _, _) => const Text('Image unavailable.'),
      ),
    );
    return widget.onLink == null ? picture : Semantics(
      link: true,
      label: widget.description.isEmpty ? 'Open image link' : widget.description,
      child: InkWell(onTap: widget.onLink, child: picture),
    );
  }
}
