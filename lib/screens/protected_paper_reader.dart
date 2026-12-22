import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';

import '../core/api_client.dart';
import '../core/app_support.dart';
import '../core/appearance.dart';
import '../core/pdf_download.dart';
import '../core/protected_document.dart';
import '../widgets/whatsapp_support.dart';
import '../widgets/native_ui.dart';

class ProtectedPaperReader extends StatefulWidget {
  const ProtectedPaperReader({
    super.key,
    required this.api,
    required int paper,
    required this.title,
    this.course,
  }) : _paper = paper,
       _summaryPath = null;

  const ProtectedPaperReader.summary({
    super.key,
    required this.api,
    required String path,
    required this.title,
    this.course,
  }) : _paper = null,
       _summaryPath = path;

  final ApiClient api;
  final String title;
  final String? course;
  final int? _paper;
  final String? _summaryPath;
  String get path => _summaryPath ?? '/premium-papers/$_paper';
  @override
  State<ProtectedPaperReader> createState() => _ProtectedPaperReaderState();
}

class _ProtectedPaperReaderState extends State<ProtectedPaperReader>
    with WidgetsBindingObserver {
  static const _window = MethodChannel('nounupdate/protected_reader');
  static int _nextLease = 0;
  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  final String _lease = 'reader-${++_nextLease}';
  late final int _account;
  SharedPreferences? _prefs;
  String? _position;
  bool _resuming = true;
  bool _savingBookmark = false;
  int? _bookmark;
  SupportContext _support([Object? error]) => SupportContext(
    category: widget._paper == null ? SupportCategory.summaries : SupportCategory.papers,
    origin: widget._paper == null ? 'summary_reader' : 'premium_paper_reader',
    course: widget.course ?? RegExp(r'\b[A-Z]{2,5}[0-9]{3}\b').firstMatch(widget.title.toUpperCase())?.group(0),
    diagnostic: error is ApiException ? error.code : null,
  );
  bool _visible = true;
  bool _downloadable = false;
  bool _exporting = false;
  Future<void>? _protection;
  int _page = 1;
  int _pages = 0;
  String _revision = '';
  late Future<ProtectedDocumentPage> _image;
  List<DocumentSection> _contents = const [];
  List<Rect> _highlights = const [];
  final _recentPages = <int, ProtectedDocumentPage>{};
  bool get _sameAccount => _account == widget.api.sessionGeneration;
  MemoryImage? _decoded;

  @override
  void initState() {
    super.initState();
    _account = widget.api.sessionGeneration;
    WidgetsBinding.instance.addObserver(this);
    _image = _open();
  }

  Future<ProtectedDocumentPage> _open() async {
    if (!supported)
      throw const ApiException(
        'Protected in-app reading is available on Android.',
      );
    try {
      await (_protection ??= _window.invokeMethod<void>('protect', _lease));
    } catch (_) {
      _protection = null;
      throw const ApiException(
        'Update NOUN Update to open this protected reader.',
      );
    }
    if (!mounted || _account != widget.api.sessionGeneration) {
      throw const ApiException('Your account changed. Reopen your library.');
    }
    final data = unpack(await widget.api.getJson('${widget.path}/read'));
    if (!mounted || _account != widget.api.sessionGeneration) {
      throw const ApiException('Your account changed. Reopen your library.');
    }
    final pages = data['pages'];
    final revision = data['revision'];
    if (pages is! int || pages < 1 || pages > 1200 || revision is! String ||
        !RegExp(r'^[a-f0-9]{16}$').hasMatch(revision)) {
      throw const ApiException('The reader could not confirm this document. Reopen it from your library.');
    }
    _pages = pages;
    if (_revision != revision) {
      _recentPages.clear();
      _highlights = const [];
    }
    _revision = revision;
    _contents = documentSections(data['contents'], pages);
    if (_resuming) {
      try {
        final scope = await widget.api.accountScope();
        if (scope != null && mounted && _sameAccount) {
          final prefs = await SharedPreferences.getInstance();
          if (mounted && _sameAccount) {
            final position = 'nu-protected-position-v1.$scope.${widget.path}';
            _prefs = prefs;
            _position = position;
            _page = prefs.getInt(position) ?? 1;
            final bookmarked = prefs.getInt('$position.bookmark');
            if (bookmarked != null && bookmarked >= 1 && bookmarked <= pages) _bookmark = bookmarked;
          }
        }
      } catch (_) {
        // Reading remains available when local progress storage is unavailable.
      }
    }
    _resuming = false;
    if (!mounted || _account != widget.api.sessionGeneration) {
      throw const ApiException('Your account changed. Reopen your library.');
    }
    _page = _page.clamp(1, _pages).toInt();
    setState(() => _downloadable = data['downloadable'] == true);
    return _loadPage(_page);
  }

  Future<void> _export() async {
    if (_exporting ||
        !_downloadable ||
        _account != widget.api.sessionGeneration)
      return;
    final matric = await showDialog<String>(
      context: context,
      builder: (_) => const _DownloadMatricDialog(),
    );
    if (!mounted || matric == null || _account != widget.api.sessionGeneration)
      return;
    setState(() => _exporting = true);
    Directory? temporary;
    try {
      temporary = await (await getTemporaryDirectory()).createTemp('nu-protected-');
      final file = File('${temporary.path}/download.pdf');
      await widget.api.exportProtectedPdf(widget.path, matric, file);
      if (!mounted || _account != widget.api.sessionGeneration) return;
      final location = await saveStudentPdf(widget.title, filePath: file.path);
      if (mounted && _sameAccount && location != null) {
        nuMessage(
          context,
          'Saved to $location. Use your uppercase matric number without spaces or slashes to open the PDF.',
        );
      }
    } catch (error) {
      if (mounted) nuMessage(context, error);
    } finally {
      try { await temporary?.delete(recursive: true); } catch (_) {}
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _savePosition(int page) async {
    final position = _position;
    if (position == null || !_sameAccount) return;
    try { await _prefs?.setInt(position, page); } catch (_) {}
  }

  Future<void> _markPage() async {
    if (_savingBookmark || !_sameAccount) return;
    final remove = _bookmark == _page;
    final page = _page;
    final prefs = _prefs;
    final position = _position;
    setState(() => _savingBookmark = true);
    try {
      if (prefs != null && position != null) {
        final key = '$position.bookmark';
        final saved = remove ? await prefs.remove(key) : await prefs.setInt(key, page);
        if (!saved) throw StateError('Bookmark storage failed');
      }
      if (!mounted || !_sameAccount) return;
      setState(() => _bookmark = remove ? null : page);
      final message = remove ? 'Bookmark removed.'
          : position == null ? 'Page $page marked for this reading session.' : 'Bookmarked page $page.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(message), behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 72), duration: const Duration(seconds: 2),
      ));
    } catch (_) {
      if (mounted && _sameAccount) nuMessage(context, 'Could not save your page bookmark.');
    } finally {
      if (mounted) setState(() => _savingBookmark = false);
    }
  }

  Future<ProtectedDocumentPage> _loadPage(int page) async {
    if (!_sameAccount) throw const ApiException('Your account changed. Reopen your library.');
    final cached = _recentPages.remove(page);
    final revision = _revision;
    final result = cached ?? await widget.api.getInteractiveProtectedPage(
      widget.path, page, revision, lite: Appearance.instance.dataSaver,
    );
    if (!mounted || !_sameAccount || revision != _revision) {
      throw const ApiException('Reopen this document from your library.');
    }
    _recentPages[page] = result;
    while (_recentPages.length > 4) {
      _recentPages.remove(_recentPages.keys.first);
    }
    if (_page == page) unawaited(_savePosition(page));
    return result;
  }

  void _turn(int page, {List<Rect> highlights = const []}) {
    if (page < 1 || page > _pages || !_sameAccount) return;
    unawaited(_decoded?.evict() ?? Future<bool>.value(false));
    setState(() {
      _decoded = null;
      _page = page;
      _highlights = highlights;
      _image = _loadPage(page);
    });
  }

  Future<void> _showContents() async {
    int? active;
    for (var index = 0; index < _contents.length; index++) {
      final section = _contents[index];
      if (section.page <= _page &&
          (active == null || section.page >= _contents[active].page)) active = index;
    }
    final page = await showModalBottomSheet<int>(
      context: context, isScrollControlled: true, showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: FractionallySizedBox(
          heightFactor: 0.72,
          child: Column(children: [
            ListTile(
              title: Text('Table of contents', style: Theme.of(sheet).textTheme.titleLarge),
              subtitle: Text('Page $_page of $_pages'),
              trailing: TextButton(onPressed: () async {
                final number = await _pickPage(sheet);
                if (sheet.mounted && number != null) Navigator.pop(sheet, number);
              }, child: const Text('Go to page')),
            ),
            Expanded(child: _contents.isEmpty
              ? const Center(child: Padding(padding: EdgeInsets.all(20),
                    child: Text('This PDF has no linked contents. Use Go to page or search.')))
              : ListView.builder(
                itemCount: _contents.length,
                itemBuilder: (context, index) {
                  final section = _contents[index];
                  return ListTile(
                    selected: index == active,
                    selectedTileColor: Theme.of(context).colorScheme.primaryContainer,
                    contentPadding: EdgeInsetsDirectional.only(start: 18 + (section.level - 1) * 12, end: 18),
                    title: Text(section.title),
                    trailing: Text('${section.page}'),
                    onTap: () => Navigator.pop(sheet, section.page),
                  );
                },
              )),
          ]),
        ),
      ),
    );
    if (mounted && page != null) _turn(page);
  }

  Future<int?> _pickPage(BuildContext context) => showDialog<int>(
    context: context,
    builder: (dialog) {
      int? page;
      return AlertDialog(
        title: const Text('Go to page'),
        content: TextField(
          autofocus: true, keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
          decoration: InputDecoration(hintText: '1–$_pages'),
          onChanged: (text) => page = int.tryParse(text),
          onSubmitted: (_) { if (page != null && page! >= 1 && page! <= _pages) Navigator.pop(dialog, page); },
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Cancel')),
          FilledButton(onPressed: () {
            if (page != null && page! >= 1 && page! <= _pages) Navigator.pop(dialog, page);
          }, child: const Text('Go')),
        ],
      );
    },
  );

  Future<void> _showSearch() async {
    final result = await showModalBottomSheet<DocumentMatch>(
      context: context, isScrollControlled: true, showDragHandle: true,
      builder: (_) => _ProtectedSearch(
        search: (query, start) => widget.api.searchProtectedDocument(
          widget.path, _revision, query, start, _pages,
        ),
      ),
    );
    if (mounted && result != null) _turn(result.page, highlights: result.rects);
  }

  Widget _renderPage(ProtectedDocumentPage page) {
    final image = _decoded ??= MemoryImage(page.image);
    return LayoutBuilder(builder: (context, constraints) {
      final aspect = page.aspectRatio;
      final size = aspect == null ? constraints.biggest :
          applyBoxFit(BoxFit.contain, Size(aspect, 1), constraints.biggest).destination;
      Positioned area(Rect rect, Widget child) => Positioned(
        left: rect.left * size.width, top: rect.top * size.height,
        width: rect.width * size.width, height: rect.height * size.height, child: child,
      );
      return Center(child: InteractiveViewer(
        key: ValueKey(_page), maxScale: 4,
        child: SizedBox.fromSize(size: size, child: Stack(fit: StackFit.expand, children: [
          Image(
            image: image, fit: BoxFit.contain, semanticLabel: 'Page $_page of $_pages',
            errorBuilder: (_, _, _) => AsyncError('This protected page could not be displayed.', _reopen),
          ),
          if (aspect != null) ...[
            for (final box in _highlights)
              area(box, const IgnorePointer(child: ColoredBox(color: Color(0x80FFCA28)))),
            for (final link in page.links)
              if (link.page <= _pages)
                area(link.rect, Semantics(
                  button: true, label: 'Go to page ${link.page}',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _turn(link.page),
                    child: DecoratedBox(decoration: BoxDecoration(
                      border: Border(bottom: BorderSide(color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.55))),
                    )),
                  ),
                )),
          ],
        ])),
      ));
    });
  }

  void _reopen() {
    final image = _decoded;
    if (image != null) unawaited(image.evict());
    setState(() {
      _decoded = null;
      _image = _open();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (mounted) setState(() => _visible = state == AppLifecycleState.resumed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_decoded?.evict() ?? Future<bool>.value(false));
    final protection = _protection;
    if (protection != null) {
      unawaited(
        protection
            .then((_) async {
              await Future<void>.delayed(const Duration(milliseconds: 120));
              await _window.invokeMethod<void>('release', _lease);
            })
            .catchError((Object _) {}),
      );
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => NuPage(
    title: widget.title,
    support: _support(),
    actions: [
      IconButton(tooltip: 'Table of contents', onPressed: _pages > 0 ? _showContents : null,
        icon: const Icon(Icons.format_list_bulleted)),
      IconButton(tooltip: 'Search this PDF', onPressed: _pages > 0 ? _showSearch : null,
        icon: const Icon(Icons.search)),
    ],
    child: FutureBuilder<ProtectedDocumentPage>(
      future: _image,
      builder: (context, snapshot) {
        if (!_visible || !_sameAccount)
          return const SizedBox.expand();
        if (snapshot.connectionState != ConnectionState.done)
          return const Center(child: CircularProgressIndicator());
        if (!snapshot.hasData) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                AsyncError(snapshot.error is ApiException
                    ? (snapshot.error as ApiException).message
                    : 'We could not open this document. Check your connection and try again.', _reopen),
                WhatsAppSupport(details: _support(snapshot.error)),
              ]),
            ),
          );
        }
        return Column(
          children: [
            Expanded(child: _renderPage(snapshot.data!)),
            LinearProgressIndicator(
              value: _page / _pages, semanticsLabel: 'Reading progress',
              minHeight: 2,
            ),
            SafeArea(
              top: false,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  IconButton(
                    tooltip: 'Previous page',
                    onPressed: _page > 1 ? () => _turn(_page - 1) : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  TextButton(
                    onPressed: () async {
                      final page = await _pickPage(context);
                      if (mounted && page != null) _turn(page);
                    },
                    child: Text('$_page / $_pages', semanticsLabel: 'Page $_page of $_pages'),
                  ),
                  IconButton(
                    tooltip: 'Next page',
                    onPressed: _page < _pages ? () => _turn(_page + 1) : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Page bookmark',
                    enabled: !_savingBookmark,
                    icon: Icon(_bookmark == _page ? Icons.bookmark : Icons.bookmark_border),
                    onSelected: (action) {
                      if (action == 'save') unawaited(_markPage());
                      else if (_bookmark case final page?) _turn(page);
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(value: 'save', child: Text(_bookmark == _page ? 'Remove bookmark' : 'Bookmark this page')),
                      if (_bookmark != null) PopupMenuItem(value: 'jump', child: Text('Go to page $_bookmark')),
                    ],
                  ),
                  if (_downloadable)
                    IconButton(
                      tooltip: 'Download protected PDF',
                      onPressed: _exporting ? null : _export,
                      icon: _exporting
                          ? const SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.download_outlined),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}

class _ProtectedSearch extends StatefulWidget {
  const _ProtectedSearch({required this.search});
  final Future<ProtectedSearchResults> Function(String, int) search;
  @override
  State<_ProtectedSearch> createState() => _ProtectedSearchState();
}

class _ProtectedSearchState extends State<_ProtectedSearch> {
  final _query = TextEditingController();
  final _matches = <DocumentMatch>[];
  String? _phrase, _error;
  int? _next;
  bool _busy = false;

  Future<void> _find({bool more = false}) async {
    final query = _query.text.trim();
    if (query.length < 2 || _busy || (more && _next == null)) return;
    final start = more ? _next! : 1;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      if (!more) {
        _matches.clear();
        _next = null;
        _phrase = query;
      }
    });
    try {
      final result = await widget.search(query, start);
      if (!mounted) return;
      setState(() {
        _matches.addAll(result.matches);
        _next = result.nextPage;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error is ApiException ? error.message : 'Search is unavailable. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: FractionallySizedBox(
        heightFactor: 0.7,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              autofocus: true, controller: _query, enabled: !_busy,
              onChanged: (_) => setState(() { _matches.clear(); _next = null; _phrase = null; _error = null; }),
              onSubmitted: (_) => _find(),
              textInputAction: TextInputAction.search,
              inputFormatters: [LengthLimitingTextInputFormatter(64)],
              decoration: InputDecoration(
                labelText: 'Find in document',
                suffixIcon: IconButton(tooltip: 'Search', icon: const Icon(Icons.search), onPressed: _busy ? null : _find),
              ),
            ),
          ),
          if (_busy) const LinearProgressIndicator(minHeight: 2),
          Expanded(child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: [
              if (_error != null) AsyncError(_error!, () => _find(more: _next != null)),
              for (final match in _matches)
                ListTile(
                  leading: const Icon(Icons.find_in_page_outlined),
                  title: Text('Page ${match.page}'),
                  subtitle: Text('${match.rects.length} highlighted matches'),
                  onTap: () => Navigator.pop(context, match),
                ),
              if (_phrase != null && !_busy && _matches.isEmpty && _error == null)
                ListTile(title: Text(_next == null
                  ? 'No matching text found. Scanned pages may have no searchable text.'
                  : 'No matches in the pages searched so far.')),
              if (_next != null && !_busy)
                TextButton(onPressed: () => _find(more: true), child: const Text('Search more pages')),
            ],
          )),
        ]),
      ),
    ),
  );
}

class _DownloadMatricDialog extends StatefulWidget {
  const _DownloadMatricDialog();

  @override
  State<_DownloadMatricDialog> createState() => _DownloadMatricDialogState();
}

class _DownloadMatricDialogState extends State<_DownloadMatricDialog> {
  final _matric = TextEditingController();
  bool get _valid => RegExp(r'^NOUN?[0-9]{8,14}$')
      .hasMatch(_matric.text.toUpperCase().replaceAll(RegExp(r'[\s/-]+'), ''));

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Download protected PDF'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Your matric number will be the password for the saved PDF. Use uppercase letters without spaces or slashes.',
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _matric,
          textCapitalization: TextCapitalization.characters,
          maxLength: 36,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'NOUN matric number',
            counterText: '',
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _valid ? () => Navigator.pop(context, _matric.text) : null,
        child: const Text('Continue'),
      ),
    ],
  );

  @override
  void dispose() {
    _matric.dispose();
    super.dispose();
  }
}
