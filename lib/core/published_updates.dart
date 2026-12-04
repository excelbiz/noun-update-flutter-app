import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client.dart';

enum PostSource {
  news('General News'),
  blog('Posts'),
  guides('Guides'),
  scholarships('Scholarships'),
  career('Careers'),
  announcements('Announcement Posts'),
  exams('Exam Posts');

  const PostSource(this.label);
  final String label;

  String get storyLabel => switch (this) {
    news => 'News',
    blog => 'Post',
    guides => 'Guide',
    scholarships => 'Scholarship',
    career => 'Career',
    announcements => 'Announcement',
    exams => 'Exam',
  };
}

class PublishedPost {
  PublishedPost(this.source, this.data);

  final PostSource source;
  final Map<String, dynamic> data;
  String get key => '${source.name}:${data['id']}';
  String get title => '${data['title'] ?? ''}'.trim();
  String get excerpt =>
      '${data['excerpt'] ?? ''}'.trim().replaceAll(RegExp(r'\s+'), ' ');
  DateTime? get publishedAt =>
      DateTime.tryParse('${data['published_at'] ?? ''}');

  bool get isExamPost {
    if (source == PostSource.exams) return true;
    if (source != PostSource.news && source != PostSource.blog) return false;
    return RegExp(
      r'\b(?:exams?|examinations?|timetables?)\b',
      caseSensitive: false,
    ).hasMatch(title);
  }

  String get notificationCategory {
    if (source == PostSource.exams) return 'Exams';
    final text = title.toLowerCase();
    if (text.contains('tma')) return 'TMAs';
    if (text.contains('result')) return 'Results';
    if (text.contains('exam') || text.contains('timetable')) return 'Exams';
    if (text.contains('fee') || text.contains('payment')) return 'Fees';
    return 'General';
  }
}

/// Shared public feed with read state stored separately for each local account.
class PublishedUpdates extends ChangeNotifier {
  PublishedUpdates({required this.api, String? userId}) {
    setUser(userId);
  }

  final ApiClient api;
  static const homeSources = [
    PostSource.news,
    PostSource.blog,
    PostSource.announcements,
    PostSource.exams,
  ];

  static List<PostSource> feedSources(PostSource? source) => switch (source) {
    null => homeSources,
    PostSource.exams => [PostSource.exams, PostSource.news, PostSource.blog],
    _ => [source],
  };

  List<PublishedPost> feedPosts(PostSource? section) {
    final entries = posts(feedSources(section));
    return switch (section) {
      PostSource.news => entries.where((post) => !post.isExamPost).toList(),
      PostSource.exams => entries.where((post) => post.isExamPost).toList(),
      _ => entries,
    };
  }

  final _posts = <PostSource, List<PublishedPost>>{};
  final _requests = <PostSource, Future<void>>{};
  final _failed = <PostSource>{};
  final _read = <String>{};
  late String _readSlot;
  late Future<void> _readReady;
  int _userGeneration = 0;
  bool _readLoaded = false, _disposed = false;

  void setUser(String? userId) {
    final slot = 'nu-read-notices-${userId ?? 'guest'}';
    if (_userGeneration != 0 && slot == _readSlot) return;
    final generation = ++_userGeneration;
    _readSlot = slot;
    _readLoaded = false;
    _read.clear();
    _readReady = _loadRead(slot, generation);
    if (generation > 1) _notify();
  }

  Future<void> _loadRead(String slot, int generation) async {
    List<String> stored = const [];
    try {
      stored =
          (await SharedPreferences.getInstance()).getStringList(slot) ?? [];
    } catch (_) {
      // The inbox remains usable for this session if device storage is unavailable.
    }
    if (_disposed || generation != _userGeneration) return;
    _read.addAll(stored);
    _readLoaded = true;
    _notify();
  }

  bool isUnread(PublishedPost post) => _readLoaded && !_read.contains(post.key);

  int get unreadCount => _readLoaded
      ? _posts.values.expand((posts) => posts).where(isUnread).length
      : 0;

  List<PublishedPost> posts(Iterable<PostSource> sources) {
    final items = [for (final source in sources) ...?_posts[source]];
    items.sort((a, b) {
      final aTime = a.publishedAt, bTime = b.publishedAt;
      if (aTime != null && bTime != null) {
        final timeOrder = bTime.compareTo(aTime);
        if (timeOrder != 0) return timeOrder;
      } else if (aTime != null || bTime != null) {
        return aTime == null ? 1 : -1;
      }
      final sourceOrder = a.source.index.compareTo(b.source.index);
      if (sourceOrder != 0) return sourceOrder;
      return (int.tryParse('${b.data['id']}') ?? 0).compareTo(
        int.tryParse('${a.data['id']}') ?? 0,
      );
    });
    return items;
  }

  bool loading(Iterable<PostSource> sources) => sources.any(
    (source) => !_posts.containsKey(source) && _requests.containsKey(source),
  );
  bool failed(Iterable<PostSource> sources) => sources.any(_failed.contains);

  Future<void> refresh([
    Iterable<PostSource> sources = PostSource.values,
  ]) async {
    if (_disposed) return;
    final requests = [
      for (final source in sources)
        _requests.putIfAbsent(
          source,
          () => Future.microtask(() => _refreshSource(source)),
        ),
    ];
    _notify();
    await Future.wait(requests);
  }

  Future<void> _refreshSource(PostSource source) async {
    try {
      final response = await api.getJson('/posts/${source.name}');
      final data = response['data'];
      if (data is! Map || data['items'] is! List) {
        throw const FormatException('Invalid published feed');
      }
      if (_disposed) return;
      final byKey = <String, PublishedPost>{};
      for (final item in data['items'] as List) {
        if (item is! Map || int.tryParse('${item['id']}') == null) continue;
        final post = PublishedPost(source, {
          ...Map<String, dynamic>.from(item),
          'category': source.name,
        });
        if (post.title.isNotEmpty) byKey[post.key] = post;
      }
      _posts[source] = byKey.values.toList();
      _failed.remove(source);
    } catch (_) {
      // Keep the last published items if a source temporarily fails.
      if (!_disposed) _failed.add(source);
    } finally {
      _requests.remove(source);
      _notify();
    }
  }

  Future<void> markRead(Iterable<PublishedPost> posts) async {
    if (_disposed) return;
    final slot = _readSlot, generation = _userGeneration;
    final keys = posts.map((p) => p.key).toSet();
    if (keys.isEmpty) return;
    _read.addAll(keys);
    _notify();
    await _readReady;
    try {
      final prefs = await SharedPreferences.getInstance();
      final read = !_disposed && generation == _userGeneration
          ? _read
          : {...?prefs.getStringList(slot), ...keys};
      await prefs.setStringList(slot, read.toList());
    } catch (_) {
      // Keep the session's read state when local persistence is unavailable.
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
