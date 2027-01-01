import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import '../core/content_links.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';
import '../core/app_config.dart';
import '../core/api_client.dart';
import '../core/app_support.dart';
import '../widgets/native_ui.dart';

const _categories = <String, String>{
  '': 'All videos',
  'coursevideo': 'Course lectures',
  'nounyoutube': 'NOUN Update videos',
  'podcast': 'Video podcasts',
};
final _videoIdPattern = RegExp(r'^[A-Za-z0-9_-]{11}$');
final _coursePattern = RegExp(r'^[A-Z]{2,8}[0-9]{3,4}$');

class _Lecture {
  const _Lecture(this.videoId, this.title, this.caption, this.category,
      this.course, this.module, this.unit);
  final String videoId, title, caption, category, course, module, unit;
  factory _Lecture.fromJson(Map<String, dynamic> json) {
    final id = json['youtube_id']?.toString() ?? '';
    if (!_videoIdPattern.hasMatch(id)) {
      throw const FormatException('Invalid video ID');
    }
    return _Lecture(id, json['title']?.toString() ?? 'Lecture',
        json['caption']?.toString() ?? '', json['category']?.toString() ?? '',
        json['course_code']?.toString() ?? '',
        json['module_number']?.toString() ?? '',
        json['unit_number']?.toString() ?? '');
  }
  String get label => category == 'coursevideo'
      ? '$course · Module $module · Unit $unit'
      : _categories[category] ?? 'Video';
  Uri get watch => Uri.https('www.youtube.com', '/watch', {'v': videoId});
  Uri get embed => Uri.https('www.youtube.com', '/embed/$videoId',
      {'playsinline': '1', 'autoplay': '0'});
  String get thumbnail => 'https://i.ytimg.com/vi/$videoId/mqdefault.jpg';
}

/// Public catalogue, separate from the subscription and private-video APIs.
class FreeLectureCentre extends StatefulWidget {
  const FreeLectureCentre({super.key, required this.api, this.initialCourse, this.currentCourses = const [], this.client});
  final ApiClient api;
  final String? initialCourse;
  final List<String> currentCourses;
  final http.Client? client;
  @override
  State<FreeLectureCentre> createState() => _FreeLectureCentreState();
}

class _FreeLectureCentreState extends State<FreeLectureCentre> {
  late final TextEditingController _search;
  String _category = '';
  String _query = '';
  List<_Lecture> _items = [];
  bool _busy = true, _more = false;
  String? _failure;
  int _page = 1, _generation = 0;

  @override
  void initState() {
    super.initState();
    _query = widget.initialCourse?.trim().toUpperCase() ?? '';
    _search = TextEditingController(text: _query);
    if (_coursePattern.hasMatch(_query)) _category = 'coursevideo';
    _load(1);
  }

  @override
  void dispose() {
    _generation++;
    _search.dispose();
    super.dispose();
  }

  Future<void> _load(int page) async {
    final generation = ++_generation;
    final query = _query;
    final course = query.toUpperCase();
    final params = <String, String>{
      'page': '$page',
      if (_category.isNotEmpty) 'category': _category,
      if (_coursePattern.hasMatch(course)) 'course': course
      else if (query.isNotEmpty) 'q': query,
    };
    setState(() {
      _busy = true;
      _failure = null;
      if (page == 1) {
        _items = [];
        _more = false;
        _page = 1;
      }
    });
    try {
      final uri = Uri.parse(AppConfig.apiBaseUrl).replace(
          path: '/api/youtube-lectures.php', queryParameters: params);
      final response = await (widget.client?.get(uri, headers: {'Accept': 'application/json'}) ?? http.get(uri, headers: {'Accept': 'application/json'}))
          .timeout(const Duration(seconds: 25));
      if (response.statusCode != 200) {
        throw const FormatException('Lecture feed unavailable');
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map || decoded['data'] is! Map) {
        throw const FormatException('Unexpected lecture feed');
      }
      final data = decoded['data'] as Map;
      if (data['items'] is! List) throw const FormatException('Missing videos');
      final records = (data['items'] as List)
          .whereType<Map>()
          .map((row) => _Lecture.fromJson(Map<String, dynamic>.from(row)))
          .toList();
      if (!mounted || generation != _generation) return;
      setState(() {
        final existing = page == 1 ? <_Lecture>[] : [..._items];
        final ids = existing.map((item) => item.videoId).toSet();
        _items = [...existing, ...records.where((item) => ids.add(item.videoId))];
        _page = page;
        _more = data['has_more'] == true;
        _busy = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _failure = 'The lecture library could not load. Check your connection and try again.';
        _busy = false;
      });
    }
  }

  Future<void> _requestLecture() async {
    final course = _query.trim().toUpperCase();
    final contact = await SupportConfiguration.load(widget.api);
    if (!mounted) return;
    final opened = await contact.openWhatsApp(
      'Hello NOUN Update Support, I cannot find a lecture' +
      (_coursePattern.hasMatch(course) ? ' for $course' : '') +
      ' in the mobile Lecture Centre. Please help make it available. Sent from NOUN Update App.');
    if (!opened && mounted) nuMessage(context, 'Could not open WhatsApp. Please try again.');
  }

  void _chooseCourse(String course) {
    _search.text = course;
    _query = course;
    _category = 'coursevideo';
    _load(1);
  }

  void _submit() {
    FocusScope.of(context).unfocus();
    _query = _search.text.trim();
    _load(1);
  }

  @override
  Widget build(BuildContext context) => NuPage(
    title: 'Lecture Centre',
    actions: [
      IconButton(tooltip: 'Refresh lectures', icon: const Icon(Icons.refresh),
          onPressed: _busy ? null : () => _load(1)),
    ],
    child: Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Free video lectures', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(height: 5),
          const Text('Free to watch, no subscription required. Stream using YouTube; internet access is required.'),
          const SizedBox(height: 12),
          TextField(
            controller: _search, maxLength: 100,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              hintText: 'Search course code or title', counterText: '',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(tooltip: 'Search', onPressed: _submit,
                  icon: const Icon(Icons.arrow_forward)),
              border: const OutlineInputBorder(),
            ),
          ),
          if (widget.currentCourses.isNotEmpty) ...[
            const SizedBox(height: 6),
            SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
              const Padding(padding: EdgeInsets.only(right: 8), child: Text('My courses')),
              for (final code in widget.currentCourses)
                Padding(padding: const EdgeInsets.only(right: 5), child: ChoiceChip(
                  label: Text(code), selected: _query.toUpperCase() == code,
                  onSelected: (_) => _chooseCourse(code))),
            ])),
          ],
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            key: ValueKey(_category),
            initialValue: _category, isExpanded: true,
            decoration: const InputDecoration(labelText: 'Category', border: OutlineInputBorder()),
            items: _categories.entries.map((e) => DropdownMenuItem(
                value: e.key, child: Text(e.value))).toList(),
            onChanged: (v) {
              if (v == null) return;
              _category = v;
              _query = _search.text.trim();
              _load(1);
            },
          ),
        ]),
      ),
      Expanded(
        child: RefreshIndicator(
          onRefresh: () => _load(1),
          child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
            itemCount: _items.length + 1,
            itemBuilder: (context, index) {
              if (index == _items.length) {
                if (_busy) return const Padding(padding: EdgeInsets.all(30),
                    child: Center(child: CircularProgressIndicator()));
                if (_failure != null) return Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(children: [
                      Text(_failure!, textAlign: TextAlign.center),
                      TextButton(onPressed: () => _load(_items.isEmpty ? 1 : _page + 1),
                          child: const Text('Try again')),
                    ]));
                if (_items.isEmpty) return Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(children: [
                      const Icon(Icons.video_library_outlined, size: 46),
                      const SizedBox(height: 10),
                      const Text('No videos found. We are adding lectures gradually.', textAlign: TextAlign.center),
                      TextButton.icon(onPressed: _requestLecture, icon: const Icon(Icons.support_agent),
                        label: const Text('Request a lecture on WhatsApp')),
                    ]));
                if (_more) return Padding(
                    padding: const EdgeInsets.all(12),
                    child: OutlinedButton(onPressed: () => _load(_page + 1),
                      child: const Text('Load more videos')));
                return const SizedBox(height: 8);
              }
              final lecture = _items[index];
              return Card(
                clipBehavior: Clip.antiAlias,
                margin: const EdgeInsets.symmetric(vertical: 5),
                child: InkWell(
                  onTap: () => pushNu(context, _LecturePlayer(lecture: lecture)),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      ClipRRect(borderRadius: BorderRadius.circular(8),
                          child: Image.network(lecture.thumbnail, width: 112, height: 70,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => const SizedBox(width: 112, height: 70,
                                child: Icon(Icons.ondemand_video_outlined, size: 36)))),
                      const SizedBox(width: 12),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(lecture.label, style: TextStyle(fontSize: 11,
                            color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 3),
                        Text(lecture.title, maxLines: 2, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        if (lecture.caption.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(lecture.caption, maxLines: 2, overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall),
                        ],
                      ])),
                      const Icon(Icons.chevron_right),
                    ]),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    ]),
  );
}

class _LecturePlayer extends StatefulWidget {
  const _LecturePlayer({required this.lecture});
  final _Lecture lecture;
  @override
  State<_LecturePlayer> createState() => _LecturePlayerState();
}

class _LecturePlayerState extends State<_LecturePlayer> with WidgetsBindingObserver {
  WebViewController? _controller;
  bool _loading = true;
  String? _error;
  Route<void>? _fullscreenRoute;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _setup();
  }

  @override
  void dispose() {
    _generation++;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if ((state == AppLifecycleState.paused || state == AppLifecycleState.hidden) && _controller != null) {
      _generation++;
      final route = _fullscreenRoute;
      _fullscreenRoute = null;
      if (route != null && route.isActive) route.navigator?.removeRoute(route);
      setState(() {
        _controller = null;
        _loading = false;
        _error = 'Playback paused while the app was in the background. Reload to continue.';
      });
    }
  }

  Future<void> _setup() async {
    final gen = ++_generation;
    setState(() { _loading = true; _error = null; _controller = null; });
    try {
      final info = await PackageInfo.fromPlatform();
      final appId = info.packageName.toLowerCase();
      if (!RegExp(r'^[a-z0-9][a-z0-9_.-]+$').hasMatch(appId)) {
        throw const FormatException('Invalid app identity');
      }
      if (!mounted || gen != _generation) return;
      final PlatformWebViewControllerCreationParams params;
      if (WebViewPlatform.instance is WebKitWebViewPlatform) {
        params = WebKitWebViewControllerCreationParams(
          allowsInlineMediaPlayback: true,
          mediaTypesRequiringUserAction: const {PlaybackMediaTypes.audio, PlaybackMediaTypes.video},
        );
      } else {
        params = const PlatformWebViewControllerCreationParams();
      }
      final controller = WebViewController.fromPlatformCreationParams(params);
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setNavigationDelegate(NavigationDelegate(
        onPageFinished: (_) {
          if (mounted && gen == _generation) setState(() => _loading = false);
        },
        onWebResourceError: (error) {
          if (error.isForMainFrame == true && mounted && gen == _generation) {
            setState(() {
              _loading = false;
              _error = 'The embedded video could not load. Try again or watch on YouTube.';
            });
          }
        },
        onNavigationRequest: (request) async {
          // Keep the official player's ads, controls, and consent flow intact.
          // Hand explicit YouTube watch-page navigation off to the OS if possible.
          final uri = Uri.tryParse(request.url);
          if (request.isMainFrame && uri != null &&
              uri.scheme == 'https' &&
              (({'www.youtube.com','youtube.com','m.youtube.com'}.contains(uri.host)
                  && uri.path == '/watch') || uri.host == 'youtu.be')) {
            try {
              if (await openContentLink(uri, allowBrowserFallback: true)) {
                return NavigationDecision.prevent;
              }
            } catch (_) {}
          }
          // Only the official player/consent flow stays in this WebView.
          // External HTTPS destinations use the app's existing content-link policy.
          if (request.isMainFrame) {
            if (uri == null || uri.scheme != 'https') return NavigationDecision.prevent;
            final playerHost = {'www.youtube.com','youtube.com','m.youtube.com',
              'www.youtube-nocookie.com','consent.youtube.com','consent.google.com','accounts.google.com'}.contains(uri.host);
            if (!playerHost) {
              await openContentLink(uri, allowBrowserFallback: true);
              return NavigationDecision.prevent;
            }
          }
          return NavigationDecision.navigate;
        },
      ));
      final platform = controller.platform;
      if (platform is AndroidWebViewController) {
        await platform.setMediaPlaybackRequiresUserGesture(true);
        await platform.setCustomWidgetCallbacks(
          onShowCustomWidget: (view, onHide) {
            if (!mounted) {onHide(); return;}
            final navigator = Navigator.of(context);
            final route = MaterialPageRoute<void>(
              fullscreenDialog: true,
              builder: (_) => Scaffold(backgroundColor: Colors.black,
                  body: SafeArea(child: Center(child: view))),
            );
            _fullscreenRoute = route;
            navigator.push(route).whenComplete(() {
              if (identical(_fullscreenRoute, route)) {
                _fullscreenRoute = null;
                onHide();
              }
            });
          },
          onHideCustomWidget: () {
            final route = _fullscreenRoute;
            _fullscreenRoute = null;
            if (route != null && route.isActive) route.navigator?.removeRoute(route);
          },
        );
      }
      if (!mounted || gen != _generation) return;
      setState(() => _controller = controller);
      // YouTube requires the genuine app identity for WebView embeds.
      await controller.loadRequest(widget.lecture.embed,
          headers: {'Referer': 'https://$appId/'});
    } catch (_) {
      if (mounted && gen == _generation) {
        setState(() {
          _loading = false;
          _error = 'The player is unavailable. Try again or watch on YouTube.';
        });
      }
    }
  }

  Future<void> _watchOnYouTube() async {
    try {
      if (await openContentLink(widget.lecture.watch, allowBrowserFallback: true)) return;
    } catch (_) {}
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open YouTube.')));
  }

  @override
  Widget build(BuildContext context) => NuPage(
    title: 'Watch lecture',
    child: ListView(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 24),
      children: [
        Text(widget.lecture.label, style: TextStyle(
            fontWeight: FontWeight.w700, color: Theme.of(context).colorScheme.primary)),
        const SizedBox(height: 6),
        Text(widget.lecture.title, style: Theme.of(context).textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800)),
        const SizedBox(height: 12),
        LayoutBuilder(builder: (context, constraints) {
          final width = constraints.maxWidth;
          if (width < 200) return const Text('Open YouTube for a larger player.');
          return SizedBox(
            height: math.max(200.0, width * 9 / 16),
            child: ColoredBox(color: Colors.black,
              child: _controller == null ? const Center(child: Icon(
                  Icons.ondemand_video, color: Colors.white70, size: 48))
                : WebViewWidget(controller: _controller!),
            ),
          );
        }),
        if (_loading) const LinearProgressIndicator(),
        if (_error != null) Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(children: [Text(_error!),
              TextButton(onPressed: _setup, child: const Text('Reload player'))])),
        const SizedBox(height: 12),
        const Text('YouTube · Free streaming · Internet required'),
        OutlinedButton.icon(onPressed: _watchOnYouTube,
            icon: const Icon(Icons.open_in_new), label: const Text('Watch on YouTube')),
        if (widget.lecture.caption.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(widget.lecture.caption),
        ],
      ],
    ),
  );
}
