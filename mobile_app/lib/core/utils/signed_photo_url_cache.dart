import '../../data/datasources/remote/scan_api_source.dart';

class _CachedSignedPhotoUrl {
  const _CachedSignedPhotoUrl({
    required this.result,
  });

  final ScanImageUrlResult result;
}

/// Cache in-memory sementara untuk signed delivery URL foto Cloudinary private.
///
/// Tidak pernah disimpan ke SQLite, SharedPreferences, file, atau log.
/// Key diisolasi per `(userId, scanId)` dan dibersihkan saat logout / ganti akun.
class SignedPhotoUrlCache {
  SignedPhotoUrlCache({
    DateTime Function()? nowProvider,
    this.expiryLeeway = const Duration(seconds: 15),
  }) : _nowProvider = nowProvider ?? (() => DateTime.now().toUtc());

  static final SignedPhotoUrlCache instance = SignedPhotoUrlCache();

  final DateTime Function() _nowProvider;
  final Duration expiryLeeway;

  final Map<String, _CachedSignedPhotoUrl> _entries =
      <String, _CachedSignedPhotoUrl>{};
  final Map<String, Future<ScanImageUrlResult>> _inFlight =
      <String, Future<ScanImageUrlResult>>{};
  int _generation = 0;

  String _key(String userId, String scanId) => '${userId.trim()}::${scanId.trim()}';

  ScanImageUrlResult? getValid(String userId, String scanId) {
    final key = _key(userId, scanId);
    final entry = _entries[key];
    if (entry == null) {
      return null;
    }

    final expiresAt = entry.result.expiresAt;
    if (expiresAt != null) {
      final now = _nowProvider().toUtc();
      if (!expiresAt.toUtc().isAfter(now.add(expiryLeeway))) {
        _entries.remove(key);
        return null;
      }
    }
    return entry.result;
  }

  Future<ScanImageUrlResult> getOrFetch({
    required String userId,
    required String scanId,
    required Future<ScanImageUrlResult> Function() fetcher,
    bool forceRefresh = false,
  }) async {
    final key = _key(userId, scanId);

    if (!forceRefresh) {
      final cached = getValid(userId, scanId);
      if (cached != null) {
        return cached;
      }
      final existingFlight = _inFlight[key];
      if (existingFlight != null) {
        return existingFlight;
      }
    } else {
      _entries.remove(key);
    }

    final flightGeneration = _generation;
    final future = () async {
      try {
        final result = await fetcher();
        if (_generation == flightGeneration) {
          _entries[key] = _CachedSignedPhotoUrl(result: result);
        }
        return result;
      } finally {
        if (identical(_inFlight[key], null) == false) {
          _inFlight.remove(key);
        }
      }
    }();

    _inFlight[key] = future;
    return future;
  }

  void invalidate(String userId, String scanId) {
    final key = _key(userId, scanId);
    _entries.remove(key);
    _inFlight.remove(key);
  }

  void clearUser(String userId) {
    final prefix = '${userId.trim()}::';
    _entries.removeWhere((key, _) => key.startsWith(prefix));
    _inFlight.removeWhere((key, _) => key.startsWith(prefix));
  }

  void clearAll() {
    _generation++;
    _entries.clear();
    _inFlight.clear();
  }

  int get length => _entries.length;
}
