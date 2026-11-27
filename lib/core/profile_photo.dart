import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'api_client.dart';

/// One account's in-memory cache. Nothing containing a photo is persisted locally.
class ProfilePhoto extends ChangeNotifier {
  ProfilePhoto(this.api);
  final ApiClient api;
  String? _account;
  String? _revision, _loadedRevision;
  Uint8List? _bytes;
  bool _disposed = false;
  int _read = 0;

  Uint8List? get bytes => _bytes;

  Future<void> sync(String? account, String? revision) async {
    if (_disposed) return;
    if (_account == account &&
        _revision == revision &&
        (_loadedRevision == revision || revision == null)) return;
    final read = ++_read;
    final generation = api.sessionGeneration;
    if (_account != account || revision == null) {
      _loadedRevision = null;
      _setBytes(null);
    }
    _account = account;
    _revision = revision;
    if (account == null || revision == null) return;
    try {
      final bytes = await api.getProfilePhoto();
      if (!_disposed && read == _read && generation == api.sessionGeneration) {
        _loadedRevision = revision;
        _setBytes(bytes);
      }
    } catch (_) {
      // Keep the last known photo for this account until the next refresh.
    }
  }

  bool _current(String account, int generation) =>
      !_disposed && account == _account && generation == api.sessionGeneration;

  Future<void> save(Uint8List bytes) async {
    final account = _account;
    if (account == null || _disposed)
      throw const ApiException('Sign in to save a profile photo.');
    final generation = api.sessionGeneration;
    final revision = await api.uploadProfilePhoto(bytes);
    if (!_current(account, generation)) return;
    ++_read;
    _revision = _loadedRevision = revision;
    _setBytes(bytes);
  }

  Future<void> remove() async {
    final account = _account;
    if (account == null || _disposed)
      throw const ApiException('Sign in to manage your photo.');
    final generation = api.sessionGeneration;
    await api.removeProfilePhoto();
    if (!_current(account, generation)) return;
    ++_read;
    _revision = _loadedRevision = null;
    _setBytes(null);
  }

  void _setBytes(Uint8List? value) {
    if (identical(_bytes, value)) return;
    _bytes = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
