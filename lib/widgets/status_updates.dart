import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

import '../core/api_client.dart';
import '../core/appearance.dart';
import '../core/content_links.dart';
import '../core/feature_help.dart';
import 'feature_guidance.dart';
import '../core/website_statuses.dart';
import 'native_ui.dart';

class StatusFeedPage extends StatefulWidget {
  const StatusFeedPage({super.key, required this.api, this.initial});

  final ApiClient api;
  final Future<List<WebsiteStatus>>? initial;

  @override
  State<StatusFeedPage> createState() => _StatusFeedPageState();
}

class _StatusFeedPageState extends State<StatusFeedPage> {
  late Future<List<WebsiteStatus>> _feed =
      widget.initial ?? widget.api.getWebsiteStatuses();

  Future<void> _refresh() async {
    final next = widget.api.getWebsiteStatuses();
    setState(() => _feed = next);
    try {
      await next;
    } catch (_) {
      // The status panel displays the retry action.
    }
  }

  @override
  Widget build(BuildContext context) => NuPage(
    title: 'Status Views',
    child: RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          StatusUpdates(feed: _feed, refresh: _refresh, showLoading: true),
        ],
      ),
    ),
  );
}

class StatusUpdates extends StatefulWidget {
  const StatusUpdates({
    super.key,
    required this.feed,
    required this.refresh,
    this.launcher,
    this.onEmpty,
    this.showLoading = false,
  });

  final Future<List<WebsiteStatus>> feed;
  final VoidCallback refresh;
  final Widget Function(VoidCallback onTap, bool unread)? launcher;
  final VoidCallback? onEmpty;
  final bool showLoading;

  @override
  State<StatusUpdates> createState() => _StatusUpdatesState();
}

class _StatusUpdatesState extends State<StatusUpdates> {
  static const _seenPreference = 'noun-status-viewed';
  final _seen = <String>{};
  SharedPreferences? _preferences;

  @override
  void initState() {
    super.initState();
    unawaited(_loadSeen());
  }

  Future<void> _loadSeen() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      if (!mounted) return;
      _preferences = preferences;
      setState(
        () => _seen.addAll(
          (preferences.getStringList(_seenPreference) ?? const <String>[])
              .reversed,
        ),
      );
    } catch (_) {
      // Device storage is optional for viewing status updates.
    }
  }

  void _markSeen(WebsiteStatus status) {
    if (!mounted || !_seen.add(status.seenKey)) return;
    setState(() {});
    unawaited(_saveSeen());
  }

  Future<void> _saveSeen() async {
    try {
      await _preferences?.setStringList(
        _seenPreference,
        _seen.toList().reversed.take(120).toList(),
      );
    } catch (_) {
      // Viewed rings can still be updated during this session.
    }
  }

  Future<void> _open(BuildContext context, List<WebsiteStatus> items, int index) async {
    if (!await showFeatureIntroduction(context, guideForService('statuses')!) || !context.mounted) return;
    final selected = items[index];
    final now = DateTime.now();
    final active = items.where((status) => status.activeAt(now)).toList();
    if (active.isEmpty) {
      (widget.onEmpty ?? widget.refresh)();
      return;
    }
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => StatusViewer(
          items: active,
          start: active.contains(selected) ? active.indexOf(selected) : 0,
          onView: _markSeen,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<WebsiteStatus>>(
    future: widget.feed,
    builder: (context, snapshot) {
      final items = snapshot.data;
      final launcher = widget.launcher;
      if (launcher != null) {
        final unread =
            items?.indexWhere((item) => !_seen.contains(item.seenKey)) ?? -1;
        return launcher(() {
          if (items != null && items.isNotEmpty) {
            _open(context, items, unread < 0 ? 0 : unread);
          } else {
            if (widget.onEmpty != null) {
              widget.onEmpty!();
            } else if (snapshot.hasError) {
              widget.refresh();
            }
          }
        }, unread >= 0);
      }
      final theme = Theme.of(context);
      final scheme = theme.colorScheme;
      if (items == null) {
        return snapshot.hasError
            ? TextButton.icon(
                onPressed: widget.refresh,
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Retry status updates'),
              )
            : widget.showLoading
            ? const Center(child: CircularProgressIndicator())
            : const SizedBox.shrink();
      }
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Status updates',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            if (items.isEmpty)
              Text('No active status updates', style: theme.textTheme.bodySmall)
            else
              SizedBox(
                height: 68 + MediaQuery.textScalerOf(context).scale(13) * 2.6,
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  itemCount: items.length,
                  itemBuilder: (context, index) => _StatusTile(
                    status: items[index],
                    ring: _seen.contains(items[index].seenKey)
                        ? scheme.outlineVariant
                        : scheme.primary,
                    seen: _seen.contains(items[index].seenKey),
                    onTap: () => _open(context, items, index),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}

class _StatusTile extends StatelessWidget {
  const _StatusTile({
    required this.status,
    required this.ring,
    required this.seen,
    required this.onTap,
  });

  final WebsiteStatus status;
  final Color ring;
  final bool seen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final label = status.title == 'NOUN Update' && status.caption.isNotEmpty
        ? status.caption
        : status.title;
    final icon = switch (status.kind) {
      StatusMedia.text => Icons.short_text_rounded,
      StatusMedia.image => Icons.image_outlined,
      StatusMedia.video => Icons.play_arrow_rounded,
      StatusMedia.audio => Icons.graphic_eq_rounded,
    };
    final graphic = Center(
      child: Icon(icon, size: 29, color: scheme.onPrimaryContainer),
    );
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 9),
      child: Semantics(
        button: true,
        onTap: onTap,
        label: seen ? 'Viewed status. $label' : 'New status. $label',
        child: ExcludeSemantics(
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: SizedBox(
              width: 81,
              child: Column(
                children: [
                  Container(
                    width: 60,
                    height: 60,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: ring, width: 2),
                    ),
                    child: ClipOval(
                      child: ColoredBox(
                        color: scheme.primaryContainer,
                        child: status.kind == StatusMedia.image && !Appearance.instance.dataSaver
                            ? Image.network(
                                status.media.toString(),
                                cacheWidth: 160,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => graphic,
                              )
                            : graphic,
                      ),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    label,
                    style: theme.textTheme.labelMedium,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class StatusViewer extends StatefulWidget {
  const StatusViewer({
    super.key,
    required this.items,
    required this.start,
    required this.onView,
    this.authorize,
    this.attachment,
    this.onManage,
    this.manageLabel,
  });

  final List<WebsiteStatus> items;
  final int start;
  final ValueChanged<WebsiteStatus> onView;
  final Future<WebsiteStatus> Function(WebsiteStatus)? authorize;
  final Future<Uint8List> Function(WebsiteStatus)? attachment;
  final Future<bool> Function(WebsiteStatus)? onManage;
  final String? manageLabel;

  @override
  State<StatusViewer> createState() => _StatusViewerState();
}

/// Give longer notices enough time to read at a steady pace.
Duration statusReadingDuration(WebsiteStatus item) {
  final text = item.caption.trim().isEmpty ? item.title : item.caption;
  final words = RegExp(r'\S+').allMatches(text).length;
  return Duration(seconds: (7 + (words / 3).ceil()).clamp(10, 90).toInt());
}

class _StatusViewerState extends State<StatusViewer> with WidgetsBindingObserver {
  static const _background = Color(0xff101916);
  final _progress = ValueNotifier<double>(0);
  late int _index = widget.start;
  int _generation = 0;
  var _ready = false;
  var _failed = false;
  var _held = false;
  var _paused = false;
  var _muted = true;
  var _closing = false;
  late bool _active = switch (WidgetsBinding.instance.lifecycleState) {
    null || AppLifecycleState.resumed => true,
    _ => false,
  };
  var _openingLink = false;
  var _seeking = false;
  int? _pointer;
  double _dragDown = 0;
  Timer? _readingTimer;
  Timer? _expiryTimer;
  int _readingMs = 0;
  bool _playOnDemand = false;
  bool _advancing = false;
  ImageProvider? _image;
  VideoPlayerController? _video;
  Directory? _videoFolder;
  WebsiteStatus? _authorized;

  WebsiteStatus get _item => _authorized ?? widget.items[_index];
  bool get _play =>
      _active && !_held && !_paused && !_closing && !_openingLink && !_seeking;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_show(_index));
    });
  }

  Future<void> _show(int index, {bool playNow = false}) async {
    final generation = ++_generation;
    _discardVideo();
    if (widget.attachment != null) unawaited(_image?.evict());
    _expiryTimer?.cancel();
    _readingTimer?.cancel();
    _readingTimer = null;
    _readingMs = 0;
    _advancing = false;
    _progress.value = 0;
    setState(() {
      _index = index;
      _authorized = null;
      _image = null;
      _paused = false;
      _seeking = false;
      _ready = false;
      _failed = false;
      _playOnDemand = !playNow && Appearance.instance.dataSaver &&
          _item.kind != StatusMedia.text;
    });
    if (_playOnDemand) return;
    try {
      final source = widget.items[index];
      final authorize = widget.authorize;
      final item = authorize == null ? source : await authorize(source);
      if (!mounted || generation != _generation) return;
      if (authorize != null && !item.activeAt(DateTime.now())) {
        _mediaFailed(generation);
        return;
      }
      if (widget.authorize != null) {
        _authorized = item;
        if (item.expiresAt case final expiry?) {
          _expiryTimer = Timer(expiry.difference(DateTime.now()), () => _mediaFailed(generation));
        }
      }
      switch (item.kind) {
        case StatusMedia.video:
        case StatusMedia.audio:
          final attachment = widget.attachment;
          final VideoPlayerController video;
          if (attachment == null) {
            video = VideoPlayerController.networkUrl(item.media!);
          } else {
            final bytes = await attachment(item);
            if (!mounted || generation != _generation || _failed) return;
            final folder = await (await getTemporaryDirectory()).createTemp('noun-status-');
            try {
              final file = await File('${folder.path}/status.mp4').writeAsBytes(bytes);
              if (!mounted || generation != _generation || _failed) {
                await _clearVideoFolder(folder);
                return;
              }
              _videoFolder = folder;
              video = VideoPlayerController.file(file);
            } catch (_) {
              await _clearVideoFolder(folder);
              rethrow;
            }
          }
          _video = video;
          await video.initialize().timeout(const Duration(seconds: 20));
          if (!mounted || generation != _generation) return;
          await video.setVolume(_muted ? 0 : 1);
          if (!mounted || generation != _generation) return;
          video.addListener(_onVideo);
        case StatusMedia.image:
          final width =
              (MediaQuery.sizeOf(context).width *
                      MediaQuery.devicePixelRatioOf(context))
                  .round()
                  .clamp(360, Appearance.instance.dataSaver ? 480 : 1080);
          final attachment = widget.attachment;
          final ImageProvider<Object> provider = attachment == null
            ? NetworkImage(item.media.toString()) : MemoryImage(await attachment(item));
          if (!mounted || generation != _generation || _failed) return;
          final image = ResizeImage(provider, width: width);
          await precacheImage(
            image,
            context,
            onError: (_, _) => _mediaFailed(generation),
          ).timeout(const Duration(seconds: 20));
          if (!mounted || generation != _generation) return;
          _image = image;
        case StatusMedia.text:
          break;
      }
    } catch (_) {
      if (!mounted || generation != _generation) return;
      _mediaFailed(generation);
    }
    if (!mounted || generation != _generation || _failed) return;
    setState(() => _ready = true);
    widget.onView(_item);
    _syncPlayback();
  }

  void _mediaFailed(int generation) {
    if (!mounted || generation != _generation || _failed) return;
    _discardVideo();
    _readingTimer?.cancel();
    _readingTimer = null;
    if (widget.attachment != null) unawaited(_image?.evict());
    setState(() { _failed = true; _ready = false; _image = null; });
  }

  void _onVideo() {
    final value = _video?.value;
    if (!mounted || value == null || _closing) return;
    if (value.hasError) {
      _mediaFailed(_generation);
      return;
    }
    final total = value.duration.inMilliseconds;
    if (total > 0) {
      _progress.value = value.position.inMilliseconds.clamp(0, total) / total;
    }
    if (value.isCompleted && _play && !_advancing) {
      _advancing = true;
      final generation = _generation;
      scheduleMicrotask(() {
        if (mounted && generation == _generation && _play) _next();
        else _advancing = false;
      });
    }
  }

  void _syncPlayback() {
    final video = _video;
    if (!_ready || _failed) return;
    if (video == null) {
      if (!_play) {
        _readingTimer?.cancel();
        _readingTimer = null;
      } else {
        _readingTimer ??= Timer.periodic(const Duration(milliseconds: 100), (_) {
          final total = statusReadingDuration(_item).inMilliseconds;
          _readingMs += 100;
          _progress.value = (_readingMs / total).clamp(0.0, 1.0).toDouble();
          if (_readingMs >= total) _next();
        });
      }
      return;
    }
    final play = _play && !video.value.isCompleted;
    if (video.value.isPlaying == play) return;
    unawaited((play ? video.play() : video.pause()).catchError((Object _) {
      if (identical(_video, video)) _mediaFailed(_generation);
    }));
  }

  Future<void> _togglePause() async {
    final video = _video;
    if (_playOnDemand) {
      await _show(_index, playNow: true);
      return;
    }
    if (!_ready || _seeking) return;
    if (video == null) {
      setState(() => _paused = !_paused);
      _syncPlayback();
      return;
    }
    if (video.value.isCompleted) {
      _seeking = true;
      try {
        await video.seekTo(Duration.zero);
      } catch (_) {
        if (identical(_video, video)) _mediaFailed(_generation);
        return;
      } finally {
        _seeking = false;
      }
      if (!mounted || !identical(_video, video)) return;
    }
    setState(() => _paused = !_paused);
    _syncPlayback();
  }

  void _hold(bool held) {
    _held = held;
    _syncPlayback();
  }

  void _endHold(PointerEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    _hold(false);
  }

  Future<void> _openLink(Uri link) async {
    _openingLink = true;
    _syncPlayback();
    final opened = await openContentLink(link);
    if (!mounted || _closing) return;
    _openingLink = false;
    _syncPlayback();
    if (!opened) nuMessage(context, 'This link could not be opened.');
  }

  Future<void> _toggleSound() async {
    setState(() => _muted = !_muted);
    final video = _video;
    if (video == null || !video.value.isInitialized) return;
    try {
      await video.setVolume(_muted ? 0 : 1);
    } catch (_) {
      if (identical(video, _video)) _mediaFailed(_generation);
    }
  }

  void _discardVideo() {
    final video = _video;
    final folder = _videoFolder;
    _videoFolder = null;
    _video = null;
    if (video == null) return;
    video.removeListener(_onVideo);
    unawaited(video.dispose().whenComplete(() => _clearVideoFolder(folder)));
  }

  Future<void> _clearVideoFolder(Directory? folder) async {
    try { await folder?.delete(recursive: true); } on FileSystemException { /* The OS can clear temporary files. */ }
  }

  Future<void> _manage() async {
    final manage = widget.onManage;
    if (manage == null || !_ready) return;
    final paused = _paused;
    setState(() => _paused = true);
    _syncPlayback();
    try {
      if (await manage(_item) && mounted) _close();
    } finally {
      if (mounted && !_closing) {
        setState(() => _paused = paused);
        _syncPlayback();
      }
    }
  }

  void _previous() {
    if (!_closing && !_seeking && _index > 0) {
      unawaited(_show(_index - 1));
    }
  }

  void _next() {
    if (_closing || _seeking) return;
    if (_index + 1 == widget.items.length) {
      _close();
    } else {
      unawaited(_show(_index + 1));
    }
  }

  void _close() {
    if (_closing) return;
    _closing = true;
    _syncPlayback();
    Navigator.of(context).pop();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    if (_active && widget.authorize != null) {
      unawaited(_show(_index));
      return;
    }
    _syncPlayback();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _discardVideo();
    if (widget.attachment != null) unawaited(_image?.evict());
    _expiryTimer?.cancel();
    _readingTimer?.cancel();
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mediaPlayer =
        _item.kind == StatusMedia.video || _item.kind == StatusMedia.audio;
    final posted = DateTime.tryParse(_item.postedAt);
    final timeLabel = _item.audience ?? (posted == null
        ? _item.postedAt
        : MaterialLocalizations.of(context).formatMediumDate(posted.toLocal()));
    return Theme(
      data: ThemeData.dark(useMaterial3: true),
      child: Scaffold(
        backgroundColor: _background,
        body: SafeArea(
          child: Column(
            children: [
              _progressStrip(),
              Padding(
                padding: const EdgeInsets.fromLTRB(13, 6, 2, 5),
                child: Row(
                  children: [
                    const CircleAvatar(
                      radius: 19,
                      backgroundColor: Color(0xff155c48),
                      foregroundColor: Colors.white,
                      child: Icon(Icons.campaign_outlined, size: 21),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          if (timeLabel.isNotEmpty)
                            Text(
                              timeLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white70),
                            ),
                        ],
                      ),
                    ),
                    if (mediaPlayer)
                      IconButton(
                        tooltip: _muted ? 'Unmute status' : 'Mute status',
                        onPressed: _toggleSound,
                        icon: Icon(_muted ? Icons.volume_off : Icons.volume_up),
                      ),
                    IconButton(
                      tooltip: _paused || _playOnDemand ? 'Play status' : 'Pause status',
                      onPressed: _ready || _playOnDemand ? _togglePause : null,
                      icon: Icon(_paused || _playOnDemand ? Icons.play_arrow : Icons.pause),
                    ),
                    IconButton(
                      tooltip: 'Close status',
                      onPressed: _close,
                      icon: const Icon(Icons.close),
                    ),
                    if (widget.onManage != null)
                      IconButton(tooltip: widget.manageLabel ?? 'Status options',
                        onPressed: _ready ? _manage : null, icon: const Icon(Icons.more_vert)),
                  ],
                ),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) => Listener(
                    onPointerDown: (event) {
                      if (_pointer != null) return;
                      _pointer = event.pointer;
                      _hold(true);
                    },
                    onPointerUp: _endHold,
                    onPointerCancel: _endHold,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      onTapUp: (tap) =>
                          tap.localPosition.dx < constraints.maxWidth / 2
                          ? _previous()
                          : _next(),
                      onLongPress: () {},
                      onVerticalDragStart: (_) => _dragDown = 0,
                      onVerticalDragUpdate: (event) =>
                          _dragDown += event.primaryDelta ?? 0,
                      onVerticalDragEnd: (event) {
                        if (_dragDown > 64 ||
                            (event.primaryVelocity ?? 0) > 650)
                          _close();
                      },
                      child: SizedBox.expand(child: _stage()),
                    ),
                  ),
                ),
              ),
              if (_ready && (_item.kind == StatusMedia.image ||
                      _item.kind == StatusMedia.video) &&
                  _item.caption.isNotEmpty)
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * .23,
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 5),
                    child: Text(
                      _item.caption,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white, fontSize: 16),
                    ),
                  ),
                ),
              if (_item.link case final link? when _ready)
                TextButton.icon(
                  onPressed: () => _openLink(link),
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  icon: const Icon(Icons.link),
                  label: const Text('Open link'),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      tooltip: 'Previous status',
                      onPressed: _index > 0 ? _previous : null,
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Text(
                      '${_index + 1} / ${widget.items.length}',
                      style: const TextStyle(color: Colors.white70),
                    ),
                    IconButton(
                      tooltip: 'Next status',
                      onPressed: _next,
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _progressStrip() => ExcludeSemantics(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(10, 7, 10, 0),
      child: Row(
        children: [
          for (var i = 0; i < widget.items.length; i++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1.4),
                child: i == _index && _ready
                    ? ValueListenableBuilder<double>(
                        valueListenable: _progress,
                        builder: (_, value, _) => _progressBar(value),
                      )
                    : _progressBar(i < _index ? 1 : 0),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _progressBar(double value) => LinearProgressIndicator(
    minHeight: 3,
    borderRadius: BorderRadius.circular(3),
    value: value,
    color: Colors.white,
    backgroundColor: Colors.white30,
  );

  Widget _stage() {
    if (_failed) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('This status couldn’t load.'),
            TextButton(
              onPressed: () => _show(_index),
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }
    if (_playOnDemand) {
      return Center(child: FilledButton.icon(onPressed: _togglePause,
        icon: const Icon(Icons.play_arrow_rounded), label: Text(_item.kind == StatusMedia.image ? 'Load image' : 'Play status')));
    }
    if (!_ready) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }
    switch (_item.kind) {
      case StatusMedia.image:
        return Image(
          image: _image!,
          fit: BoxFit.contain,
          semanticLabel: _item.caption.isEmpty ? 'Status image' : _item.caption,
        );
      case StatusMedia.video:
        final video = _video!;
        return Center(
          child: AspectRatio(
            aspectRatio: video.value.aspectRatio,
            child: VideoPlayer(video),
          ),
        );
      case StatusMedia.text:
      case StatusMedia.audio:
        return Container(
          color: const Color(0xff124b3d),
          alignment: Alignment.center,
          padding: const EdgeInsets.all(27),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_item.kind == StatusMedia.audio)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 15),
                    child: Icon(
                      Icons.graphic_eq_rounded,
                      color: Colors.white,
                      size: 42,
                    ),
                  ),
                Text(
                  _item.caption.isEmpty ? _item.title : _item.caption,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    height: 1.26,
                    fontSize: 26,
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        );
    }
  }
}
