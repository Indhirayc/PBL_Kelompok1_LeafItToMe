// ignore_for_file: prefer_initializing_formals
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

/// Cache gambar persisten bersama di penyimpanan internal aplikasi (`image_cache`).
///
/// - Menggunakan SHA-256 dari URL kanonik sebagai nama file yang aman.
/// - Memvalidasi header byte gambar agar file HTML/rusak tidak tersimpan.
/// - Mencegah download ganda untuk URL yang sama melalui `_inFlightDownloads`.
class PersistentImageCache {
  PersistentImageCache({
    Future<String> Function()? directoryProvider,
    Dio? dio,
    this.failureCooldown = const Duration(seconds: 20),
  }) : _directoryProvider = directoryProvider,
       _dio = dio;

  static final PersistentImageCache instance = PersistentImageCache();

  final Future<String> Function()? _directoryProvider;
  final Dio? _dio;
  final Duration failureCooldown;

  final Map<String, File> _memoryIndex = {};
  final Map<String, Future<File?>> _inFlightDownloads = {};
  final Map<String, DateTime> _recentFailures = {};
  String? _resolvedDirPath;
  Dio? _defaultDio;

  Dio get _httpClient =>
      _dio ??
      (_defaultDio ??= Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 15),
          sendTimeout: const Duration(seconds: 8),
        ),
      ));

  static bool isNetworkUrl(String? url) {
    if (url == null || url.trim().isEmpty) return false;
    final uri = Uri.tryParse(url.trim());
    return uri != null &&
        uri.hasScheme &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  /// Menghasilkan cache key hex SHA-256 yang aman dan konsisten dari URL.
  static String cacheKeyForUrl(String url) {
    final normalized = url.trim();
    return _sha256Hex(utf8.encode(normalized));
  }

  static bool isValidImageBytes(Uint8List bytes) {
    if (bytes.length < 12) return false;
    // JPEG: FF D8 FF
    if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
      return true;
    }
    // PNG: 89 50 4E 47 0D 0A 1A 0A
    if (bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return true;
    }
    // WebP: RIFF....WEBP
    if (bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return true;
    }
    // GIF: GIF87a / GIF89a
    if (bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46) {
      return true;
    }
    return false;
  }

  static String _extensionFromBytesOrUrl(Uint8List bytes, String url) {
    if (bytes.length >= 4 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'png';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57) {
      return 'webp';
    }
    final uri = Uri.tryParse(url);
    final ext = path.extension(uri?.path ?? '').toLowerCase().replaceFirst('.', '');
    if (ext == 'png' || ext == 'webp' || ext == 'jpg' || ext == 'jpeg') {
      return ext == 'jpeg' ? 'jpg' : ext;
    }
    return 'jpg';
  }

  Future<Directory> _cacheDirectory() async {
    final String dirPath;
    if (_directoryProvider != null) {
      dirPath = await _directoryProvider();
    } else {
      final dbDir = await getDatabasesPath();
      dirPath = path.join(path.dirname(dbDir), 'image_cache');
    }
    final dir = Directory(dirPath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _resolvedDirPath = dir.path;
    return dir;
  }

  /// Memindai folder cache persisten di disk ke `_memoryIndex` saat startup
  /// agar `getCachedFileSync` langsung hit setelah aplikasi ditutup & dibuka ulang.
  Future<void> warmUp() async {
    try {
      final dir = await _cacheDirectory();
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = path.basename(entity.path);
        final dot = name.lastIndexOf('.');
        if (dot <= 0) continue;
        final ext = name.substring(dot + 1).toLowerCase();
        if (ext != 'jpg' && ext != 'png' && ext != 'webp') continue;
        final key = name.substring(0, dot);
        if (entity.lengthSync() >= 12) {
          _memoryIndex[key] = entity;
        }
      }
    } catch (e) {
      debugPrint('PersistentImageCache.warmUp error: $e');
    }
  }

  File? getCachedFileSync(String cacheKeyUrl) {
    final key = cacheKeyForUrl(cacheKeyUrl);
    final mem = _memoryIndex[key];
    if (mem != null && mem.existsSync() && mem.lengthSync() >= 12) {
      return mem;
    }
    _memoryIndex.remove(key);
    final dirPath = _resolvedDirPath;
    if (dirPath != null) {
      for (final ext in const ['jpg', 'png', 'webp']) {
        final candidate = File(path.join(dirPath, '$key.$ext'));
        if (candidate.existsSync() && candidate.lengthSync() >= 12) {
          _memoryIndex[key] = candidate;
          return candidate;
        }
      }
    }
    return null;
  }

  Future<File?> getCachedFile(String cacheKeyUrl) async {
    if (cacheKeyUrl.trim().isEmpty) return null;
    final key = cacheKeyForUrl(cacheKeyUrl);
    final syncHit = getCachedFileSync(cacheKeyUrl);
    if (syncHit != null) return syncHit;

    try {
      final dir = await _cacheDirectory();
      for (final ext in const ['jpg', 'png', 'webp']) {
        final candidate = File(path.join(dir.path, '$key.$ext'));
        if (await candidate.exists()) {
          final bytes = await candidate.readAsBytes();
          if (isValidImageBytes(bytes)) {
            _memoryIndex[key] = candidate;
            return candidate;
          }
          // File rusak -> hapus secara aman
          await candidate.delete();
        }
      }
    } catch (e) {
      debugPrint('PersistentImageCache.getCachedFile error: $e');
    }
    return null;
  }

  Future<File?> putBytes(String cacheKeyUrl, Uint8List bytes) async {
    if (cacheKeyUrl.trim().isEmpty || !isValidImageBytes(bytes)) {
      return null;
    }
    final key = cacheKeyForUrl(cacheKeyUrl);
    try {
      final dir = await _cacheDirectory();
      final ext = _extensionFromBytesOrUrl(bytes, cacheKeyUrl);
      final target = File(path.join(dir.path, '$key.$ext'));
      final temp = File(path.join(dir.path, '$key.tmp'));
      await temp.writeAsBytes(bytes, flush: true);
      if (await target.exists()) {
        await target.delete();
      }
      final saved = await temp.rename(target.path);
      _memoryIndex[key] = saved;
      _recentFailures.remove(key);
      return saved;
    } catch (e) {
      debugPrint('PersistentImageCache.putBytes error: $e');
      return null;
    }
  }

  Future<void> evict(String cacheKeyUrl) async {
    final key = cacheKeyForUrl(cacheKeyUrl);
    _memoryIndex.remove(key);
    try {
      final dir = await _cacheDirectory();
      for (final ext in const ['jpg', 'png', 'webp', 'tmp']) {
        final f = File(path.join(dir.path, '$key.$ext'));
        if (await f.exists()) {
          await f.delete();
        }
      }
    } catch (_) {}
  }

  @visibleForTesting
  void clearInMemoryState() {
    _memoryIndex.clear();
    _recentFailures.clear();
  }

  /// Mengembalikan file cache lokal bila tersedia; jika belum tersedia dan [downloadUrl]
  /// valid, mengunduh sekali (tanpa duplicate in-flight) lalu menyimpan secara persisten.
  Future<File?> getOrFetch(
    String cacheKeyUrl, {
    String? downloadUrl,
  }) async {
    if (cacheKeyUrl.trim().isEmpty) return null;
    final key = cacheKeyForUrl(cacheKeyUrl);

    final cached = await getCachedFile(cacheKeyUrl);
    if (cached != null) return cached;

    final effectiveUrl = (downloadUrl ?? cacheKeyUrl).trim();
    if (!isNetworkUrl(effectiveUrl)) return null;

    final lastFailure = _recentFailures[key];
    if (lastFailure != null &&
        DateTime.now().difference(lastFailure) < failureCooldown) {
      return null;
    }

    final existing = _inFlightDownloads[key];
    if (existing != null) return existing;

    final future = _downloadAndPersist(key, cacheKeyUrl, effectiveUrl);
    _inFlightDownloads[key] = future;
    return future.whenComplete(() {
      if (identical(_inFlightDownloads[key], future)) {
        _inFlightDownloads.remove(key);
      }
    });
  }

  Future<File?> _downloadAndPersist(
    String key,
    String cacheKeyUrl,
    String downloadUrl,
  ) async {
    try {
      final response = await _httpClient.get<List<int>>(
        downloadUrl,
        options: Options(responseType: ResponseType.bytes),
      );
      final status = response.statusCode ?? 0;
      final raw = response.data;
      if (status < 200 || status >= 300 || raw == null) {
        _recentFailures[key] = DateTime.now();
        return null;
      }
      final bytes = Uint8List.fromList(raw);
      if (!isValidImageBytes(bytes)) {
        _recentFailures[key] = DateTime.now();
        return null;
      }
      return await putBytes(cacheKeyUrl, bytes);
    } catch (e) {
      _recentFailures[key] = DateTime.now();
      debugPrint('PersistentImageCache download gagal ($key): $e');
      return null;
    }
  }
}

String _sha256Hex(List<int> input) {
  const k = <int>[
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
    0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
    0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
    0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
    0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
    0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
    0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
    0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
    0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];
  var h0 = 0x6a09e667;
  var h1 = 0xbb67ae85;
  var h2 = 0x3c6ef372;
  var h3 = 0xa54ff53a;
  var h4 = 0x510e527f;
  var h5 = 0x9b05688c;
  var h6 = 0x1f83d9ab;
  var h7 = 0x5be0cd19;

  final bitLen = input.length * 8;
  final padded = <int>[...input, 0x80];
  while ((padded.length % 64) != 56) {
    padded.add(0);
  }
  for (var i = 56; i >= 0; i -= 8) {
    padded.add((bitLen >> i) & 0xff);
  }

  int rotr(int x, int n) => ((x & 0xffffffff) >> n) | ((x << (32 - n)) & 0xffffffff);

  final w = List<int>.filled(64, 0);
  for (var i = 0; i < padded.length; i += 64) {
    for (var t = 0; t < 16; t++) {
      w[t] = (padded[i + t * 4] << 24) |
          (padded[i + t * 4 + 1] << 16) |
          (padded[i + t * 4 + 2] << 8) |
          padded[i + t * 4 + 3];
    }
    for (var t = 16; t < 64; t++) {
      final s0 = rotr(w[t - 15], 7) ^ rotr(w[t - 15], 18) ^ ((w[t - 15] & 0xffffffff) >> 3);
      final s1 = rotr(w[t - 2], 17) ^ rotr(w[t - 2], 19) ^ ((w[t - 2] & 0xffffffff) >> 10);
      w[t] = (w[t - 16] + s0 + w[t - 7] + s1) & 0xffffffff;
    }

    var a = h0, b = h1, c = h2, d = h3, e = h4, f = h5, g = h6, h = h7;
    for (var t = 0; t < 64; t++) {
      final s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
      final ch = (e & f) ^ ((~e & 0xffffffff) & g);
      final temp1 = (h + s1 + ch + k[t] + w[t]) & 0xffffffff;
      final s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final temp2 = (s0 + maj) & 0xffffffff;
      h = g;
      g = f;
      f = e;
      e = (d + temp1) & 0xffffffff;
      d = c;
      c = b;
      b = a;
      a = (temp1 + temp2) & 0xffffffff;
    }

    h0 = (h0 + a) & 0xffffffff;
    h1 = (h1 + b) & 0xffffffff;
    h2 = (h2 + c) & 0xffffffff;
    h3 = (h3 + d) & 0xffffffff;
    h4 = (h4 + e) & 0xffffffff;
    h5 = (h5 + f) & 0xffffffff;
    h6 = (h6 + g) & 0xffffffff;
    h7 = (h7 + h) & 0xffffffff;
  }

  String hex32(int v) => (v & 0xffffffff).toRadixString(16).padLeft(8, '0');
  return '${hex32(h0)}${hex32(h1)}${hex32(h2)}${hex32(h3)}'
      '${hex32(h4)}${hex32(h5)}${hex32(h6)}${hex32(h7)}';
}
