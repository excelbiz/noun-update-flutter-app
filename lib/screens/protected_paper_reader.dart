import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_saver/file_saver.dart';

import '../core/api_client.dart';
import '../widgets/native_ui.dart';

class ProtectedPaperReader extends StatefulWidget {
  const ProtectedPaperReader({
    super.key,
    required this.api,
    required int paper,
    required this.title,
  }) : _paper = paper,
       _summaryPath = null;

  const ProtectedPaperReader.summary({
    super.key,
    required this.api,
    required String path,
    required this.title,
  }) : _paper = null,
       _summaryPath = path;

  final ApiClient api;
  final String title;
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
  bool _visible = true;
  bool _downloadable = false;
  bool _exporting = false;
  Future<void>? _protection;
  int _page = 1;
  int _pages = 0;
  String _revision = '';
  late Future<Uint8List> _image;
  MemoryImage? _decoded;

  @override
  void initState() {
    super.initState();
    _account = widget.api.sessionGeneration;
    WidgetsBinding.instance.addObserver(this);
    _image = _open();
  }

  Future<Uint8List> _open() async {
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
    _revision = revision;
    _page = _page.clamp(1, _pages).toInt();
    _downloadable = data['downloadable'] == true;
    return widget.api.getProtectedPage(widget.path, _page, _revision);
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
    try {
      final bytes = await widget.api.exportProtectedPdf(widget.path, matric);
      if (!mounted || _account != widget.api.sessionGeneration) return;
      final name = widget.title
          .replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), '')
          .trim();
      final location = await FileSaver.instance.saveAs(
        name: name.isEmpty ? 'NOUN Update' : name,
        bytes: bytes,
        fileExtension: 'pdf',
        mimeType: MimeType.pdf,
      );
      if (mounted && location != null && location.isNotEmpty) {
        nuMessage(
          context,
          'Protected PDF saved. Use your uppercase matric number without spaces or slashes to open it.',
        );
      }
    } catch (error) {
      if (mounted) nuMessage(context, error);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _turn(int page) {
    unawaited(_decoded?.evict() ?? Future<bool>.value(false));
    _decoded = null;
    setState(() {
      _page = page;
      _image = widget.api.getProtectedPage(widget.path, page, _revision);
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
    child: FutureBuilder<Uint8List>(
      future: _image,
      builder: (context, snapshot) {
        if (!_visible || _account != widget.api.sessionGeneration)
          return const SizedBox.expand();
        if (snapshot.connectionState != ConnectionState.done)
          return const Center(child: CircularProgressIndicator());
        if (!snapshot.hasData) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: AsyncError(
                '${snapshot.error ?? 'This page is unavailable.'}',
                _reopen,
              ),
            ),
          );
        }
        final image = _decoded ??= MemoryImage(snapshot.data!);
        return Column(
          children: [
            Expanded(
              child: InteractiveViewer(
                key: ValueKey(_page),
                maxScale: 4,
                child: Center(
                  child: Image(
                    image: image,
                    semanticLabel: 'Page $_page of $_pages',
                    errorBuilder: (_, _, _) => AsyncError(
                      'This protected page could not be displayed.',
                      _reopen,
                    ),
                  ),
                ),
              ),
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
                  Text('Page $_page of $_pages'),
                  IconButton(
                    tooltip: 'Next page',
                    onPressed: _page < _pages ? () => _turn(_page + 1) : null,
                    icon: const Icon(Icons.chevron_right),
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
