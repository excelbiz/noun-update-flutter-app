import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'app_config.dart';
import 'archive_catalogue.dart';
import 'mobile_content.dart';
import 'protected_document.dart';
import 'public_content_cache.dart';
import 'website_statuses.dart';

class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode, this.code});

  final String message;
  final int? statusCode;
  final String? code;

  @override
  String toString() => message;
}

const offlineApiError = ApiException(
  'You are offline or the connection was interrupted. Check your internet and try again.',
  code: 'NETWORK_UNAVAILABLE',
);

String studentMessage(Object? error, {
  String fallback = 'This service is temporarily unavailable. Please try again shortly.',
}) {
  final text = switch (error) {
    ApiException() => error.message,
    String() => error,
    TimeoutException() || SocketException() || http.ClientException() => offlineApiError.message,
    _ => '',
  };
  if (text.isEmpty || text.length > 380 || RegExp(
    r'https?://|(?:^|[\s:])/[a-zA-Z0-9_.-]+/|[A-Za-z]:[\\/]|SQLSTATE|PDOException|mysqli_|'
    r'Stack trace|FileSystemException|ClientException|SocketException|Unhandled Exception|'
    r'\b(?:GET|POST) /|\.php(?:\b|:)|[A-Fa-f0-9]{48,}',
    caseSensitive: false,
  ).hasMatch(text)) return fallback;
  return text;
}

class SessionStore {
  const SessionStore();

  static const _storage = FlutterSecureStorage();
  static const _accessTokenKey = 'noun_central_access_token';
  static const _refreshTokenKey = 'noun_central_refresh_token';
  static const _cachedAccount = 'noun_central_offline_account';
  static const _coachScope = 'noun_study_coach_session_scope';

  Future<String?> readAccessToken() => _storage.read(key: _accessTokenKey);
  Future<String?> readRefreshToken() => _storage.read(key: _refreshTokenKey);

  Future<void> saveTokens({
    required String accessToken,
    required String refreshToken,
  }) async {
    await Future.wait([
      _storage.write(key: _accessTokenKey, value: accessToken),
      _storage.write(key: _refreshTokenKey, value: refreshToken),
    ]);
  }

  Future<String?> readCachedAccount() => _storage.read(key: _cachedAccount);
  Future<void> cacheAccount(String json) => _storage.write(key: _cachedAccount, value: json);
  Future<void> clearCachedAccount() => _storage.delete(key: _cachedAccount);
  Future<String?> readCoachScope() => _storage.read(key: _coachScope);
  Future<void> saveCoachScope(String scope) => _storage.write(key: _coachScope, value: scope);
  Future<void> clearCoachScope() => _storage.delete(key: _coachScope);

  Future<void> clear() => _storage.deleteAll();
}

class ApiClient {
  ApiClient({
    http.Client? client,
    SessionStore? sessionStore,
    PublicContentCache? cache,
    bool Function()? saveData,
    Future<bool> Function()? offline,
  })  : _client = client ?? http.Client(),
        _cache = cache ?? (client == null && !kIsWeb ? PublicContentCache() : null),
        _saveData = saveData ?? (() => false),
        _offline = offline ?? _connectivityOff,
        _sessionStore = sessionStore ?? const SessionStore();

  final http.Client _client;
  final PublicContentCache? _cache;
  final bool Function() _saveData;
  final Future<bool> Function() _offline;
  final _publicRequests = <String, Future<Object>>{};

  Future<bool> networkUnavailable() => _offline();

  static Future<bool> _connectivityOff() async {
    try {
      final current = await Connectivity().checkConnectivity();
      return current.isNotEmpty && current.every((value) => value == ConnectivityResult.none);
    } catch (_) {
      return false;
    }
  }

  bool _temporary(Object error) =>
      error is TimeoutException || error is SocketException || error is http.ClientException ||
      (error is ApiException && (error.code == 'NETWORK_UNAVAILABLE' || (error.statusCode ?? 0) >= 500));

  Future<T> _friendly<T>(Future<T> Function() work) async {
    try { return await work(); }
    on TimeoutException { throw offlineApiError; }
    on SocketException { throw offlineApiError; }
    on http.ClientException { throw offlineApiError; }
  }

  Future<Object> _publicRead(String path, Future<Object> Function() request) async {
    if (_cache == null || !PublicContentCache.allows(path)) return request();
    final pending = _publicRequests[path];
    if (pending != null) return pending;
    final next = _readWithCache(path, request);
    _publicRequests[path] = next;
    try { return await next; } finally { _publicRequests.remove(path); }
  }

  Future<Object> _readWithCache(String path, Future<Object> Function() request) async {
    final cached = await _cache?.read(path);
    if (cached != null && cached.age < Duration(minutes: _saveData() ? 20 : 1)) {
      return cached.data;
    }
    if (await _offline()) {
      if (cached != null) return cached.data;
      throw offlineApiError;
    }
    try {
      final value = await request();
      await _cache?.write(path, value);
      return value;
    } catch (error) {
      if (cached != null && _temporary(error)) return cached.data;
      rethrow;
    }
  }

  Future<void> clearPublicCache() async { await _cache?.clear(); }

  final SessionStore _sessionStore;
  Future<bool>? _refreshing;
  int _sessionGeneration=0;
  int get sessionGeneration=>_sessionGeneration;
  Future<void> _sessionWrites=Future<void>.value();
  Future<void> _writeSession(Future<void> Function() action){
    final next=_sessionWrites.catchError((Object _){}).then((_)=>action());
    _sessionWrites=next;return next;
  }

  Future<bool> hasSession() async {
    final token = await _sessionStore.readAccessToken();
    return token != null && token.isNotEmpty;
  }

  Future<String?> accountScope() async {
    final generation = sessionGeneration;
    if (!await hasSession() || generation != sessionGeneration) return null;
    String? idFrom(Object? profile) {
      final id = profile is Map ? profile['id']?.toString() : null;
      return id != null && RegExp(r'^[1-9][0-9]*$').hasMatch(id) ? id : null;
    }

    final cached = await _sessionStore.readCachedAccount();
    if (generation != sessionGeneration) return null;
    if (cached != null) {
      try {
        final id = idFrom(jsonDecode(cached));
        if (id != null) return id;
      } on FormatException { /* Ask the account endpoint for a fresh identity. */ }
    }
    final response = await getJson('/app/bootstrap');
    final data = response['data'];
    return generation == sessionGeneration && data is Map ? idFrom(data['profile']) : null;
  }

  Future<void> clearSession(){
    _sessionGeneration++;
    return _writeSession(_sessionStore.clear);
  }
  Future<void> saveSession({required String accessToken,required String refreshToken}){
    _sessionGeneration++;
    return _writeSession(() async {
      if (_cache != null) await _sessionStore.clearCachedAccount();
      try { await _sessionStore.clearCoachScope(); } on MissingPluginException { /* No private offline storage on this platform. */ }
      await _sessionStore.saveTokens(accessToken:accessToken,refreshToken:refreshToken);
    });
  }

  Future<String?> coachCacheScope({bool create = false}) async {
    final generation = sessionGeneration;
    String? scope;
    await _writeSession(() async {
      if (generation != sessionGeneration || !await hasSession()) return;
      scope = await _sessionStore.readCoachScope();
      if (create && scope == null) {
        final random = Random.secure();
        scope = List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
        await _sessionStore.saveCoachScope(scope!);
      }
    });
    return generation == sessionGeneration ? scope : null;
  }
  /// Device sign-out is always possible, including after expiry or lost connectivity.
  Future<bool> signOut()async{
    bool revoked=false;
    try{await postJson('/auth/logout',{});revoked=true;}catch(_){/* Do not trap a student in an expired session. */}
    finally{await clearSession();}
    return revoked;
  }

  Future<bool> _refresh() async {
    final generation=_sessionGeneration;
    final token = await _sessionStore.readRefreshToken();
    if (token == null || token.isEmpty || generation!=_sessionGeneration) return false;
    final response = await _client.post(_uri('/auth/refresh'),
      headers: await _headers('/auth/refresh'), body: jsonEncode({'refresh_token': token}))
      .timeout(const Duration(seconds: 20));
    bool refreshed=false;
    if(response.statusCode==401){
      await _writeSession(()async{
        if(generation==_sessionGeneration && await _sessionStore.readRefreshToken()==token){
          _sessionGeneration++;await _sessionStore.clear();
        }
      });
      return false;
    }
    final data = _decode(response)['data'];
    if(data is! Map || data['access_token'] is! String || data['refresh_token'] is! String ||
       (data['access_token'] as String).isEmpty || (data['refresh_token'] as String).isEmpty){
      throw const ApiException('Session renewal returned an invalid response. Please try again.');
    }
    await _writeSession(()async{
      if(generation!=_sessionGeneration || await _sessionStore.readRefreshToken()!=token)return;
      await _sessionStore.saveTokens(accessToken:data['access_token'] as String,refreshToken:data['refresh_token'] as String);
      refreshed=true;
    });
    return refreshed;
  }

  Future<bool> _refreshOnce() async {
    if (_refreshing != null) return _refreshing!;
    _refreshing = _refresh();
    try { return await _refreshing!; } finally { _refreshing = null; }
  }

  bool _central(String path) {
    final value=Uri.tryParse(path);
    if(value==null||value.hasAuthority||value.hasScheme)return false;
    final route=value.path;
    return route.startsWith('/arena/')||route.startsWith('/semester-learning/')||route.startsWith('/mock/')||route.startsWith('/premium/')||route.startsWith('/motivation/')
      ||route=='/app/notifications/config'||route=='/app/media/photos'||route.startsWith('/app/support/')||route.startsWith('/auth/')||route.startsWith('/wallet')||route=='/app/bootstrap'
      ||route.startsWith('/study-hub/')||route=='/referrals'||route=='/referrals/claim'||route=='/workspace'||route=='/workspace/outcome'||route=='/saved-resources'||route.startsWith('/profile')||route.startsWith('/community/')
      ||route=='/course-summary'||route=='/orders'||route.startsWith('/orders/')
      ||route=='/pop-bank'||route.startsWith('/pop-bank/')
      ||route.startsWith('/tma-solver/')||route=='/ads/config'||route=='/study-status/checkout'
      ||RegExp(r'^/premium-papers/(catalog|purchases|[1-9][0-9]{0,9}/(read|buy|export|search|page/[1-9][0-9]?))$').hasMatch(route)
      ||route=='/exam-summaries/ownership'||route=='/exam-summaries/website'||_websiteSummaryFile.hasMatch(route)
      ||RegExp(r'^/posts/(announcements|exams)(/[1-9][0-9]*)?$').hasMatch(route)
      ||route.contains('/state')||route=='/exam-summaries/quote'||route=='/exam-summaries/purchase'
      ||RegExp(r'^/downloads/[1-9][0-9]{0,17}(?:/export|/search|/pdf|/read|/page/[1-9][0-9]{0,3})?$').hasMatch(route);
  }

  Uri _uri(String path) {
    final route = Uri.parse(path);
    final base=Uri.parse(AppConfig.apiBaseUrl);
    if (route.path.startsWith('/study-hub/')) {
      return base.replace(path: '/study-hub-api.php', queryParameters: {
        ...route.queryParameters, 'action': 'nounMobileStudyHub',
        'mobile_action': route.pathSegments.last,
      });
    }
    if(_central(path))return base.replace(path: '/api/central/index.php',
      queryParameters:{...route.queryParameters,'route':route.path});
    // Use the PHP entry point for study catalogues, including on shared hosts
    // where URL rewriting is disabled.
    if(route.path=='/project-writer'||route.path=='/course-summaries/catalogue'||route.path=='/exam-summaries'
      ||route.path=='/past-questions'||route.path=='/past-questions/pdf'
      ||route.path=='/tma-archive'||route.path.startsWith('/pop-practice')||(route.path=='/academic/assessments'||route.path=='/academic/semester')){
      return base.replace(path:'${base.path}/index.php',queryParameters:{...route.queryParameters,'route':route.path});
    }
    return Uri.parse('${AppConfig.apiBaseUrl}$path');
  }

  Future<List<WebsiteStatus>> getWebsiteStatuses() async {
    // The website home page reads this same public feed.
    final source = Uri.parse(AppConfig.apiBaseUrl).resolve('/fetch_statuses.php');
    final data = await _friendly(() => _publicRead('/fetch_statuses.php', () async {
      final response = await _client.get(source, headers: {
        'Accept': 'application/json',
        'X-Requested-With': 'XMLHttpRequest',
      }).timeout(const Duration(seconds: 12));
      if (response.statusCode != 200 || response.bodyBytes.length > 1000000) {
        throw ApiException('Status updates could not load.', statusCode: response.statusCode);
      }
      final value = jsonDecode(utf8.decode(response.bodyBytes));
      if (value is! List && value is! Map) throw const ApiException('Status updates could not load.');
      return value as Object;
    }));
    return decodeWebsiteStatuses(jsonEncode(data), source, now: DateTime.now());
  }

  /// Authenticated media requests stay on the configured NOUN Update API.
  Future<({Uri uri, Map<String, String> headers})> semesterVideoAccess(
    int id, String semester, {bool download = false}
  ) async {
    if (id < 1 || !RegExp(r'^20[0-9]{2}_[12]$').hasMatch(semester)) {
      throw const ApiException('Invalid lecture.');
    }
    final path = Uri(path: '/semester-learning/video/$id', queryParameters: {
      'semester': semester, if (download) 'download': '1',
    }).toString();
    final generation = sessionGeneration;
    final headers = await _headers(path);
    if (generation != sessionGeneration || !headers.containsKey('Authorization')) {
      throw const ApiException('Sign in to watch this lecture.');
    }
    return (uri: _uri(path), headers: headers);
  }

  /// Obtain a short-lived HLS manifest after the central API authorises Study Hub access.
  Future<Uri> hostedSemesterVideoAccess(int id, String semester) async {
    if (id < 1 || !RegExp(r'^20[0-9]{2}_[12]$').hasMatch(semester)) {
      throw const ApiException('Invalid lecture.');
    }
    final generation=sessionGeneration;
    final path=Uri(path:'/semester-learning/playback/$id',queryParameters:{'semester':semester}).toString();
    final reply=await getJson(path);
    if (generation!=sessionGeneration) throw const ApiException('Your account changed. Reopen the lecture.');
    final data=reply['data'];
    final raw=data is Map?data['hls']:null;
    final uri=raw is String?Uri.tryParse(raw):null;
    if(uri==null||uri.scheme!='https'||!RegExp(r'^customer-[a-z0-9-]+\.cloudflarestream\.com$').hasMatch(uri.host)
       ||uri.userInfo.isNotEmpty||uri.hasPort||!uri.path.endsWith('/manifest/video.m3u8')) {
      throw const ApiException('Protected playback is unavailable.');
    }
    return uri;
  }

  Future<http.StreamedResponse> downloadSemesterVideo(int id, String semester) async {
    final access = await semesterVideoAccess(id, semester, download: true);
    final request = http.Request('GET', access.uri)..followRedirects = false;
    request.headers.addAll(access.headers);
    final response = await _client.send(request).timeout(const Duration(seconds: 60));
    if (response.statusCode != 200 || !(response.headers['content-type'] ?? '').startsWith('video/mp4')) {
      await response.stream.drain<void>();
      throw const ApiException('This lecture could not be downloaded. Refresh and try again.');
    }
    return response;
  }

  Future<Map<String, dynamic>> getJson(String path) => _friendly(() async {
    if (path == '/app/bootstrap' && _cache != null) return _bootstrap();
    if (_communityOrStudy(path) && await networkUnavailable()) throw offlineApiError;
    return await _publicRead(path, () => _readJson(path)) as Map<String, dynamic>;
  });

  bool _communityOrStudy(String path) => path.startsWith('/arena/') || path.startsWith('/community/') || path.startsWith('/study-hub/') || path.startsWith('/mock/attempt/');

  Future<Map<String, dynamic>> _bootstrap() async {
    final generation = sessionGeneration;
    final token = await _sessionStore.readAccessToken();
    try {
      if (await _offline()) throw offlineApiError;
      final current = await _readJson('/app/bootstrap');
      final data = current['data'];
      final profile = data is Map ? data['profile'] : null;
      if (token != null && profile is Map && generation == sessionGeneration) {
        final safeProfile = {
          'id': profile['id'],
          'name': profile['name'],
        };
        try {
          await _writeSession(() async {
            if (generation == sessionGeneration) {
              await _sessionStore.cacheAccount(jsonEncode(safeProfile));
            }
          });
        } catch (_) {}
      }
      return current;
    } catch (error) {
      if (!_temporary(error) || generation != sessionGeneration || token == null) rethrow;
      try {
        final stored = await _sessionStore.readCachedAccount();
        if (stored != null && generation == sessionGeneration) {
          final profile = jsonDecode(stored);
          if (profile is Map && profile['id'] != null) {
            return {'data': {
              'profile': profile,
              'offline': true,
              'wallet_warning': 'You’re offline. Reconnect to view your wallet balance.',
            }};
          }
        }
      } catch (_) {}
      rethrow;
    }
  }

  Future<Map<String, dynamic>> getSearchJson(String path, Future<void> abort) =>
      _friendly(() => _readJson(path, abort: abort));

  Future<Map<String, dynamic>> _readJson(String path, {Future<void>? abort}) async {
    final route = Uri.parse(path).path;
    final popRequest = route == '/pop-bank' || route.startsWith('/pop-bank/');
    final popPaper = popRequest && route != '/pop-bank/status';
    final protectedRead = route.endsWith('/read') && _validReader(route.substring(0, route.length - 5));
    final generation=_sessionGeneration;
    Future<http.Response> request(Duration limit) async {
      final uri = _uri(path);
      final headers = await _headers(path);
      if (_communityOrStudy(route) && generation != sessionGeneration) {
        throw const ApiException('Your account changed. Reopen this page.', statusCode: 401, code: 'SESSION_CHANGED');
      }
      try {
        if (abort == null) return await _client.get(uri, headers: headers).timeout(limit);
        final req = http.AbortableRequest('GET', uri, abortTrigger: abort)
          ..followRedirects = false
          ..headers.addAll(headers);
        return await _client.send(req).then(http.Response.fromStream).timeout(limit);
      } on TimeoutException {
        if (popRequest) {
          throw const ApiException('The POP server took too long to respond. Try again.', code:'POP_TIMEOUT');
        }
        rethrow;
      } on http.ClientException {
        if (popRequest && abort == null) {
          throw const ApiException('The app could not reach the POP server. Check your connection and try again.', code:'POP_CONNECTION');
        }
        rethrow;
      }
    }

    var response = await request(Duration(seconds: popPaper ? 25 : protectedRead ? 20 : 12));
    if (response.statusCode == 401 && _central(path) && generation==_sessionGeneration && await _refreshOnce()) {
      if(generation!=_sessionGeneration)throw const ApiException('Your session changed. Reopen this page.',statusCode:401,code:'SESSION_CHANGED');
      response = await request(Duration(seconds: popPaper ? 25 : 20));
    }
    if ((abort != null || _communityOrStudy(route)) && generation != _sessionGeneration) {
      throw const ApiException('Your session changed. Open this page again.',code:'SESSION_CHANGED');
    }
    final result = _decode(response);
    final post = path.startsWith('/posts/');
    if (!post && path != '/calendar') return result;
    final data = result['data'];
    if (data is! Map) return result;
    final key = post ? 'items' : 'events';
    final items = data[key];
    if (items is List) {
      return {...result, 'data': {...data, key: [
        for (final item in items)
          if (item is Map && !isPasAnnouncement(item['title']) &&
              !isPasAnnouncement(item['category'])) item,
      ]}};
    }
    if (post && isPasAnnouncement(data['title'])) {
      throw const ApiException('This article is unavailable.', statusCode: 404);
    }
    return result;
  }

  Future<Map<String, dynamic>> postJson(
    String path,
    Map<String, dynamic> body, {
    String? idempotencyKey,
  }) => _friendly(() async {
    final uri = Uri.parse(path);
    if (AppConfig.playStoreEdition && AppConfig.blocksExternalCheckout(uri)) {
      throw const ApiException('This edition opens resources already available on your account.', code: 'PLAY_EXISTING_ACCESS');
    }
    if (AppConfig.playStoreEdition && uri.path == '/course-summary' &&
        uri.queryParameters['action'] == 'summarize_init') {
      body = {...body}..remove('expected_price');
    }
    final generation=_sessionGeneration;
    final privateStudy = _communityOrStudy(uri.path);
    if (privateStudy && await networkUnavailable()) throw offlineApiError;
    final timeout = Duration(seconds: path.startsWith('/course-summary') ? 300
      : path == '/tma-solver/answer' || uri.path == '/study-hub/generate' ? 225 : path.startsWith('/pop-bank/') ? 160 : 60);
    final headers = await _headers(path);
    if (privateStudy && generation != sessionGeneration) {
      throw const ApiException('Your account changed. Reopen this page.', statusCode: 401, code: 'SESSION_CHANGED');
    }
    if (idempotencyKey != null) {
      headers['Idempotency-Key'] = idempotencyKey;
    }
    var response = await _client
        .post(
          _uri(path),
          headers: headers,
          body: jsonEncode(body),
        )
        .timeout(timeout);
    if (response.statusCode == 401 && _central(path) && !path.startsWith('/auth/') && generation==_sessionGeneration && await _refreshOnce()) {
      if(generation!=_sessionGeneration)throw const ApiException('Your session changed. Reopen this page.',statusCode:401,code:'SESSION_CHANGED');
      final retryHeaders = await _headers(path);
      if (privateStudy && generation != sessionGeneration) {
        throw const ApiException('Your account changed. Reopen this page.', statusCode: 401, code: 'SESSION_CHANGED');
      }
      if (idempotencyKey != null) retryHeaders['Idempotency-Key'] = idempotencyKey;
      response = await _client.post(_uri(path), headers: retryHeaders,
        body: jsonEncode(body)).timeout(timeout);
    }
    return _decode(response);
  });

  static const maxPhotoBytes = 150000;
  static const _photoPath = '/profile/photo';

  Future<http.StreamedResponse> _photoRequest(String method, {Uint8List? photo}) async {
    final generation = _sessionGeneration;
    Future<http.StreamedResponse> send() async {
      final headers = await _headers(_photoPath);
      if (generation != _sessionGeneration || !headers.containsKey('Authorization')) {
        throw const ApiException('Sign in again to manage your profile photo.', statusCode: 401);
      }
      final request = http.Request(method, _uri(_photoPath))..followRedirects = false;
      request.headers.addAll(headers);
      if (photo != null) {
        request.headers['Content-Type'] = 'image/jpeg';
        request.bodyBytes = photo;
      }
      request.headers['Accept'] = method == 'GET' ? 'image/jpeg, application/json' : 'application/json';
      final response = await _client.send(request).timeout(const Duration(seconds: 25));
      if (generation != _sessionGeneration) {
        unawaited(response.stream.drain<void>().catchError((Object _) {}));
        throw const ApiException('Your session changed. Sign in and try again.', statusCode: 401);
      }
      return response;
    }

    var response = await send();
    if (response.statusCode == 401) {
      final body = await _readPhotoResponse(response);
      if (generation != _sessionGeneration || !await _refreshOnce()) {
        _decode(body);
        throw const ApiException('Sign in again to manage your profile photo.', statusCode: 401);
      }
      response = await send();
    }
    return response;
  }

  Future<http.Response> _readPhotoResponse(http.StreamedResponse response) async {
    final bytes = BytesBuilder(copy: false);
    await for (final part in response.stream.timeout(const Duration(seconds: 25))) {
      if (bytes.length + part.length >= maxPhotoBytes) {
        throw const ApiException('The profile photo exceeds the size limit.');
      }
      bytes.add(part);
    }
    return http.Response.bytes(bytes.takeBytes(), response.statusCode, headers: response.headers);
  }

  Future<Uint8List?> getProfilePhoto() async {
    final generation = _sessionGeneration;
    final result = await _readPhotoResponse(await _photoRequest('GET'));
    if (generation != _sessionGeneration) return null;
    if (result.statusCode == 404) return null;
    if (result.statusCode != 200) {
      _decode(result);
      throw const ApiException('Unable to load your profile photo.');
    }
    final bytes = result.bodyBytes;
    if (result.headers['content-type']?.split(';').first != 'image/jpeg' ||
        bytes.length < 4 || bytes[0] != 255 || bytes[1] != 216) {
      throw const ApiException('The profile photo could not be read.');
    }
    return bytes;
  }

  Future<String> uploadProfilePhoto(Uint8List bytes) async {
    if (bytes.isEmpty || bytes.length >= maxPhotoBytes) {
      throw const ApiException('Your photo must be smaller than 150 KB.');
    }
    final response = _decode(await _readPhotoResponse(await _photoRequest('POST', photo: bytes)));
    final data = response['data'];
    if (data is Map && data['revision'] is String && RegExp(r'^[a-f0-9]{32}$').hasMatch(data['revision'] as String)) {
      return data['revision'] as String;
    }
    throw const ApiException('Could not confirm the new photo. Refresh your profile.');
  }

  Future<void> removeProfilePhoto() async {
    final response = await _readPhotoResponse(await _photoRequest('DELETE'));
    _decode(response);
  }

  static final _websiteSummaryFile=RegExp(r'^/exam-summaries/website/[1-9][0-9]{0,17}/[1-9][0-9]{0,2}/(?:export|search|pdf|read|page/[1-9][0-9]{0,3})$');
  static final _protectedReader=RegExp(r'^/(?:premium-papers/[1-9][0-9]{0,9}|downloads/[1-9][0-9]{0,17})$');
  static bool _validReader(String path) =>
      _protectedReader.hasMatch(path) || _websiteSummaryFile.hasMatch('$path/read');
  static bool isPrivatePdfPath(String path) => (_websiteSummaryFile.hasMatch(path) && path.endsWith('/pdf')) ||
      RegExp(r'^/downloads/[1-9][0-9]*/pdf$').hasMatch(path);

  Future<Uint8List> getProtectedPage(String readerPath, int page, String revision) async =>
      (await _protectedPage(readerPath, page, revision)).image;

  Future<ProtectedDocumentPage> getInteractiveProtectedPage(String readerPath, int page, String revision, {required bool lite}) =>
      _protectedPage(readerPath, page, revision, interactive: true, lite: lite);

  Future<ProtectedDocumentPage> _protectedPage(String readerPath, int page, String revision, {
    bool interactive = false, bool lite = false,
  }) async {
    final maxPages = readerPath.startsWith('/premium-papers/') ? 40 : 1200;
    if (!_validReader(readerPath) || page < 1 || page > maxPages || !RegExp(r'^[a-f0-9]{16}$').hasMatch(revision)) {
      throw const ApiException('Invalid document page.');
    }
    final session=_sessionGeneration;
    final query = Uri(queryParameters: {
      'revision': revision, 'format': interactive ? 'interactive' : 'json',
      if (lite) 'quality': 'lite',
    }).query;
    final path = '$readerPath/page/$page?$query';
    const invalid = ApiException(
      'The server sent an unreadable protected page. Try again or contact NOUN Update support.',
      code: 'READER_PAGE_RESPONSE',
    );
    Future<http.Response> fetch() async {
      final request = http.Request('GET', _uri(path))..followRedirects = false;
      request.headers.addAll(await _headers(path));
      request.headers['Accept'] = 'application/json, image/jpeg';
      if (!request.headers.containsKey('Authorization') || session != _sessionGeneration) {
        throw const ApiException('Sign in to read this document.', statusCode: 401);
      }
      final response = await _client.send(request);
      final bytes = BytesBuilder(copy: false);
      final limit = response.statusCode == 200 ? 2150000 : 16000;
      await for (final chunk in response.stream.timeout(const Duration(seconds: 8))) {
        if (bytes.length + chunk.length > limit) throw invalid;
        bytes.add(chunk);
      }
      return http.Response.bytes(bytes.takeBytes(), response.statusCode, headers: response.headers);
    }

    try {
      var response = await fetch().timeout(const Duration(seconds: 24));
      if (response.statusCode == 401 && session == _sessionGeneration && await _refreshOnce()) {
        response = await fetch().timeout(const Duration(seconds: 24));
      }
      if (session != _sessionGeneration) {
        throw const ApiException('Your account changed. Reopen your library.', code: 'SESSION_CHANGED');
      }
      if (response.statusCode != 200) _decode(response);
      final mime = response.headers.entries
          .where((header) => header.key.toLowerCase() == 'content-type')
          .firstOrNull?.value.split(';').first.trim().toLowerCase();
      var image = response.bodyBytes;
      var links = const <DocumentLink>[];
      double? ratio;
      if (mime == 'application/json') {
        final envelope = _decode(response)['data'];
        final jpeg = envelope is Map ? envelope['jpeg'] : null;
        if (jpeg is! String) throw invalid;
        if (envelope is Map) {
          links = ProtectedDocumentPage.parseLinks(envelope['links'], maxPages);
          final width = envelope['width'], height = envelope['height'];
          if (width is int && height is int && width > 0 && width <= 1600 && height > 0 && height <= 1600) {
            ratio = width / height;
          }
        }
        try {
          image = base64Decode(jpeg);
        } on FormatException {
          throw invalid;
        }
      } else if (mime != 'image/jpeg') {
        throw invalid;
      }
      if (image.length < 5 || image.length > 1600000 || image[0] != 255 || image[1] != 216 || image[2] != 255
          || image[image.length - 2] != 255 || image.last != 217) {
        throw invalid;
      }
      return ProtectedDocumentPage(image, links, aspectRatio: ratio);
    } on TimeoutException {
      throw const ApiException('This protected page took too long to load. Try again.', code: 'READER_TIMEOUT');
    } on http.ClientException {
      throw const ApiException('Could not reach the protected reader. Check your connection and try again.', code: 'READER_CONNECTION');
    }
  }

  Future<ProtectedSearchResults> searchProtectedDocument(
    String readerPath, String revision, String query, int firstPage, int maxPages,
  ) async {
    if (!_validReader(readerPath)) throw const ApiException('Invalid protected document.');
    final generation = sessionGeneration;
    final response = await postJson('$readerPath/search', {
      'revision': revision, 'query': query, 'first_page': firstPage,
    });
    if (generation != sessionGeneration) {
      throw const ApiException('Your account changed. Reopen your library.');
    }
    final data = response['data'];
    if (data is! Map<String, dynamic>) throw const ApiException('Protected search is unavailable on this server.');
    return ProtectedSearchResults(data, maxPages);
  }

  Future<void> exportProtectedPdf(String readerPath, String matric, File destination) async {
    if (!_validReader(readerPath)) throw const ApiException('Invalid protected document.');
    final session = _sessionGeneration;
    final path = '$readerPath/export';

    Future<http.StreamedResponse> requestCopy() async {
      final request = http.Request('POST', _uri(path))..followRedirects = false;
      request.headers.addAll(await _headers(path));
      request.headers['Accept'] = 'application/pdf, application/json';
      request.headers['Accept-Encoding'] = 'identity';
      request.body = jsonEncode({'matric_number': matric});
      if (!request.headers.containsKey('Authorization') || session != _sessionGeneration) {
        throw const ApiException('Sign in to download this purchase.', statusCode: 401);
      }
      return _client.send(request).timeout(const Duration(seconds: 55));
    }

    try {
      var response = await requestCopy();
      if (response.statusCode == 401) {
        final rejected = await _sizedResponse(response, 16000);
        if (session == _sessionGeneration && await _refreshOnce()) {
          response = await requestCopy();
        } else {
          _decode(rejected);
          throw const ApiException('Sign in to download this purchase.', statusCode: 401);
        }
      }
      if (response.statusCode != 200) {
        _decode(await _sizedResponse(response, 16000));
        throw const ApiException('The protected download could not be opened.');
      }
      const maxSize = 54 * 1024 * 1024;
      const incomplete = ApiException('The PDF transfer was incomplete. Try downloading it again.',
        code: 'READER_DOWNLOAD_INCOMPLETE');
      final digest = response.headers['x-noun-pdf-sha256']?.trim().toLowerCase();
      final encoding = response.headers['content-encoding']?.trim().toLowerCase();
      // The server digest refers to the PDF itself, even if a hosting proxy changes its wire encoding.
      final expected = digest == null && (encoding == null || encoding == 'identity')
          ? response.contentLength : null;
      if (response.headers['content-type']?.split(';').first.trim().toLowerCase() != 'application/pdf' ||
          (digest != null && !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest)) ||
          (expected != null && (expected < 5 || expected > maxSize))) {
        await response.stream.listen(null).cancel();
        throw const ApiException('The server did not send a protected PDF.');
      }
      var size = 0;
      final file = destination.openWrite();
      try {
        await file.addStream(response.stream.timeout(const Duration(seconds: 35)).map((chunk) {
          size += chunk.length;
          if (size > maxSize || session != _sessionGeneration) {
            throw const ApiException('This download could not be completed. Try again from your library.');
          }
          return chunk;
        }));
        await file.flush();
      } finally {
        await file.close();
      }
      final input = await destination.open();
      try {
        final prefix = await input.read(5);
        final trailerSize = min(size, 1024);
        await input.setPosition(size - trailerSize);
        final trailer = await input.read(trailerSize);
        if ((expected != null && expected != size) ||
            ascii.decode(prefix, allowInvalid: true) != '%PDF-' ||
            !RegExp(r'%%EOF[\x00\x09\x0a\x0c\x0d\x20]*$').hasMatch(ascii.decode(trailer, allowInvalid: true))) {
          throw incomplete;
        }
      } finally {
        await input.close();
      }
      if (digest != null && (await sha256.bind(destination.openRead()).first).toString() != digest) {
        throw incomplete;
      }
      if (session != _sessionGeneration) {
        throw const ApiException('Your account changed. Reopen the document to download it.', code: 'SESSION_CHANGED');
      }
    } on TimeoutException {
      throw const ApiException('The protected download timed out. Try again on a steady connection.');
    } on http.ClientException {
      throw const ApiException('The protected download was interrupted. Check your connection and try again.');
    }
  }

  Future<http.Response> _sizedResponse(http.StreamedResponse response, int limit) async {
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.stream.timeout(const Duration(seconds: 10))) {
      if (bytes.length + chunk.length > limit) break;
      bytes.add(chunk);
    }
    return http.Response.bytes(bytes.takeBytes(), response.statusCode, headers: response.headers);
  }

  Future<Uint8List> studyCoachAudio({required int module, required int revision, required bool sample,
      required int size}) => _friendly(() async {
    if (module < 1 || revision < 1 || size < 128 || size > 1048576) {
      throw const ApiException('The coach recording is unavailable.');
    }
    final path = '/study-hub/coach-audio?module=$module&revision=$revision${sample ? '&sample=1' : ''}';
    final generation = sessionGeneration;
    Future<http.StreamedResponse> send() async {
      final headers = await _headers(path);
      if (generation != sessionGeneration || !headers.containsKey('Authorization')) {
        throw const ApiException('Sign in to listen to the Study Coach.', statusCode: 401);
      }
      final request = http.Request('GET', _uri(path))..followRedirects = false;
      request.headers.addAll(headers);
      request.headers['Accept'] = 'audio/mpeg, application/json';
      return _client.send(request).timeout(const Duration(seconds: 24));
    }

    var response = await send();
    if (response.statusCode == 401) {
      final rejection = await _sizedResponse(response, 16000);
      if (generation == sessionGeneration && await _refreshOnce()) {
        response = await send();
      } else {
        _decode(rejection);
        throw const ApiException('Sign in to listen to the Study Coach.', statusCode: 401);
      }
    }
    if (response.statusCode != 200) {
      _decode(await _sizedResponse(response, 16000));
      throw const ApiException('The coach recording could not be opened.');
    }
    if (response.headers['content-type']?.split(';').first.trim().toLowerCase() != 'audio/mpeg' ||
        (response.contentLength != null && response.contentLength != size)) {
      await response.stream.listen(null).cancel();
      throw const ApiException('The coach recording is unavailable.');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.stream.timeout(const Duration(seconds: 24))) {
      if (generation != sessionGeneration || bytes.length + chunk.length > size) {
        throw const ApiException('The recording download was interrupted.');
      }
      bytes.add(chunk);
    }
    if (bytes.length != size || generation != sessionGeneration) {
      throw const ApiException('The recording download was interrupted.');
    }
    return bytes.takeBytes();
  });

  static const communityMediaLimit = 12 * 1024 * 1024;
  static final _communityRoom = RegExp(r'^(general|course-[a-z0-9_-]{5,32}|(?:centre|programme)-[a-f0-9]{20}|dm-[a-f0-9]{28})$');
  static final _communityMessage = RegExp(r'^[a-f0-9]{32}$');

  Future<Map<String, dynamic>> sendCommunityAttachment(
    String room, String requestId, String kind, String caption, Uint8List data, {
    String category = 'chat', Map<String, dynamic>? reply,
  }) async {
    if (!_communityRoom.hasMatch(room) || !_communityMessage.hasMatch(requestId) ||
        !const {'image', 'video', 'audio', 'voice'}.contains(kind)) {
      throw const ApiException('The community attachment is unavailable.');
    }
    if (data.isEmpty || data.length > communityMediaLimit) {
      throw const ApiException('Choose an attachment smaller than 12 MB.');
    }
    final generation = _sessionGeneration;
    final path = '/community/rooms/$room/attachment';
    if (await networkUnavailable()) throw offlineApiError;
    final request = http.MultipartRequest('POST', _uri(path))..followRedirects = false;
    request.headers.addAll(await _headers(path));
    if (!request.headers.containsKey('Authorization') || generation != _sessionGeneration) {
      throw const ApiException('Sign in to send a message.', statusCode: 401);
    }
    request.fields.addAll({
      'request_id': requestId, 'kind': kind, 'text': caption, 'category': category,
      if (reply != null) 'reply': jsonEncode(reply),
    });
    request.files.add(http.MultipartFile.fromBytes('media', data, filename: 'attachment'));
    final response = await _client.send(request).then(http.Response.fromStream).timeout(const Duration(seconds: 55));
    if (generation != _sessionGeneration) throw const ApiException('Your account changed.');
    return _decode(response);
  }

  Future<Uint8List> getCommunityAttachment(String room, String id) async {
    if (!_communityRoom.hasMatch(room) || !_communityMessage.hasMatch(id)) {
      throw const ApiException('The community attachment is unavailable.');
    }
    final generation = _sessionGeneration;
    final path = '/community/rooms/$room/media/$id';
    if (await networkUnavailable()) throw offlineApiError;
    final request = http.Request('GET', _uri(path))..followRedirects = false;
    request.headers.addAll(await _headers(path));
    if (!request.headers.containsKey('Authorization') || generation != _sessionGeneration) {
      throw const ApiException('Sign in to save this attachment.', statusCode: 401);
    }
    final response = await _client.send(request).timeout(const Duration(seconds: 25));
    final bytes = BytesBuilder(copy: false);
    final limit = response.statusCode == 200 ? communityMediaLimit : 16000;
    await for (final chunk in response.stream.timeout(const Duration(seconds: 20))) {
      if (bytes.length + chunk.length > limit) throw const ApiException('The attachment is too large.');
      bytes.add(chunk);
    }
    if (generation != _sessionGeneration) throw const ApiException('Your account changed.');
    final data = bytes.takeBytes();
    if (response.statusCode != 200) _decode(http.Response.bytes(data,response.statusCode,headers:response.headers));
    if (data.isEmpty) throw const ApiException('The attachment is unavailable.');
    return data;
  }

  Future<Uint8List> getPdf(String path) async {
    if (Uri.tryParse(path)?.path.startsWith('/premium-papers/') ?? false) {
      throw const ApiException('Open Premium Past Questions in the protected reader.',code:'PAPER_READER_ONLY');
    }
    final base=Uri.parse(AppConfig.apiBaseUrl);
    final uri=path.startsWith('https://')?Uri.parse(path):_uri(path);
    final privatePdf=_central(path)&&isPrivatePdfPath(Uri.parse(path).path);
    final archivePdf=publicArchiveDocument(uri,base.origin)!=null&&
      uri.pathSegments.last.toLowerCase().endsWith('.pdf');
    if(uri.origin!=base.origin||uri.userInfo.isNotEmpty||
      (!archivePdf&&!uri.path.startsWith('${base.path}/')&&!(privatePdf&&uri.path=='/api/central/index.php'))){
      throw const ApiException('Invalid document location.');
    }
    final session=_sessionGeneration;
    final request=http.Request('GET',uri)..followRedirects=false;
    request.headers.addAll(await _headers(path));
    if(privatePdf&&(!request.headers.containsKey('Authorization')||session!=_sessionGeneration)){
      throw const ApiException('Sign in to open this purchased PDF.',statusCode:401,code:'LOGIN_REQUIRED');
    }
    final response=await _client.send(request).timeout(const Duration(seconds:45));
    if(response.statusCode!=200){
      final body=BytesBuilder();
      await for(final part in response.stream.timeout(const Duration(seconds:10))){
        if(body.length+part.length>16384)break;
        body.add(part);
      }
      _decode(http.Response.bytes(body.takeBytes(),response.statusCode,headers:response.headers));
      throw const ApiException('Unable to load this PDF. Please try again.');
    }
    final bytes=BytesBuilder();
    await for(final part in response.stream.timeout(const Duration(seconds:45))){bytes.add(part);if(bytes.length>50000000)throw const ApiException('This document is too large to open on this device.');}
    final data=bytes.takeBytes();
    if(privatePdf&&session!=_sessionGeneration)throw const ApiException('Your session changed. Reopen this document.',code:'SESSION_CHANGED');
    if(data.length<5||ascii.decode(data.sublist(0,5),allowInvalid:true)!='%PDF-')throw const ApiException('This resource is not a readable PDF.');
    return data;
  }

  Future<Uint8List> _publicBytes(http.Request request, int limit) async {
    request.followRedirects = false;
    final response = await _client.send(request).timeout(const Duration(seconds: 16));
    if (response.statusCode != 200) {
      await response.stream.listen(null).cancel();
      throw ApiException('The published archive could not load.', statusCode: response.statusCode);
    }
    if ((response.contentLength ?? 0) > limit) {
      await response.stream.listen(null).cancel();
      throw const ApiException('This archive file is too large to open.');
    }
    final bytes = BytesBuilder();
    await for (final part in response.stream.timeout(const Duration(seconds: 16))) {
      if (bytes.length + part.length > limit) {
        throw const ApiException('This archive file is too large to open.');
      }
      bytes.add(part);
    }
    return bytes.takeBytes();
  }

  Future<List<ArchiveDocument>> archiveSearch(ArchiveKind kind, String course) async {
    if (!validArchiveCode(course)) throw const ApiException('Enter a valid course code.');
    final base = Uri.parse(AppConfig.apiBaseUrl);
    try {
      final response = await getJson('${kind.route}?q=${Uri.encodeQueryComponent(course)}');
      final items = (response['data'] as Map?)?['items'];
      if (items is! List) throw const FormatException('Invalid archive list.');
      return items.whereType<Map>().map((row) => ArchiveDocument.parse(
        Map<String, dynamic>.from(row), kind, base.origin)).nonNulls.toList(growable: false);
    } on ApiException catch (error) {
      // A 401 here is the old API routing these public lookups through its
      // legacy wallet. Only fall back to the operator's public search form.
      if (base.origin != 'https://nounupdate.com' ||
          (![401, 404, 405].contains(error.statusCode) && error.code != 'ARCHIVE_UNAVAILABLE')) {
        rethrow;
      }
      final request = http.Request('POST', base.replace(path: kind.websiteSearch))
        ..headers['X-Requested-With'] = 'XMLHttpRequest'
        ..headers['Accept'] = 'text/html'
        ..bodyFields = {'input': course};
      final bytes = await _publicBytes(request, 350000);
      return parseWebsiteArchive(utf8.decode(bytes, allowMalformed: true), kind, base.origin);
    }
  }

  Future<Uint8List> getArchiveDocument(ArchiveDocument document) {
    final uri = Uri.tryParse(document.path);
    final base = Uri.parse(AppConfig.apiBaseUrl);
    if (uri == null || publicArchiveDocument(uri, base.origin) == null ||
        document.format == 'pdf' || !archiveFormats.contains(document.format) ||
        !uri.pathSegments.last.toLowerCase().endsWith('.${document.format}')) {
      throw const ApiException('Invalid archive file location.');
    }
    return _publicBytes(http.Request('GET', uri), 6000000);
  }

  Future<Map<String, String>> _headers(String path) async {
    final token = _central(path) ? await _sessionStore.readAccessToken() : null;
    return {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'User-Agent': 'NOUNUpdateMobile/central-v1',
      'X-App-Platform': 'flutter',
      'X-App-Version': AppConfig.version,
      'X-Noun-Distribution': AppConfig.playStoreEdition ? 'play' : 'direct',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Map<String, dynamic> _decode(http.Response response) {
    Map<String, dynamic> payload;
    try {
      payload = jsonDecode(response.body) as Map<String, dynamic>;
    } on Object {
      throw ApiException(
        'NOUN Update is temporarily unavailable. Please try again shortly.',
        statusCode: response.statusCode,
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final error = payload['error'];
      final errorMap = error is Map<String, dynamic> ? error : null;
      throw ApiException(
        studentMessage(errorMap?['message'] ?? error),
        statusCode: response.statusCode,
        code: errorMap?['code'] is String && RegExp(r'^[A-Z0-9_]{1,48}$').hasMatch(errorMap!['code'] as String)
            ? errorMap['code'] as String : null,
      );
    }
    return payload;
  }
}

