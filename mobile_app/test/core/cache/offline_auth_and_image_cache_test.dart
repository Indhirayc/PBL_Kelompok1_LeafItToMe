import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/auth/auth_session_storage.dart';
import 'package:mobile_app/core/cache/cached_network_image_view.dart';
import 'package:mobile_app/core/cache/persistent_image_cache.dart';
import 'package:mobile_app/core/errors/exceptions.dart';
import 'package:mobile_app/core/network/api_config.dart';
import 'package:mobile_app/data/datasources/remote/auth_api_source.dart';
import 'package:mobile_app/data/models/user_model.dart';
import 'package:mobile_app/data/repositories/user_repository.dart';
import 'package:mobile_app/features/history/widgets/scanned_leaf_image.dart';
import 'package:mobile_app/features/plants/widgets/plant_image.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _InMemorySecureStore implements SecureKeyValueStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

class _ConfigurableAuthApiSource implements AuthApiSource {
  Object? meError;
  Object? loginError;
  UserModel user = UserModel(
    uid: 'usr_offline_1',
    namaLengkap: 'Petani Offline',
    email: 'petani@example.com',
    fotoProfil: 'https://res.cloudinary.com/demo/image/upload/avatar.png',
    createdAt: DateTime.utc(2026, 12, 1),
    updatedAt: DateTime.utc(2026, 12, 1),
  );
  DateTime expiresAt = DateTime.now().toUtc().add(const Duration(days: 7));

  @override
  Future<AuthApiResult> login({
    required String email,
    required String password,
  }) async {
    if (loginError != null) throw loginError!;
    return AuthApiResult(
      user: user,
      accessToken: 'tok_${'x' * 60}',
      expiresAt: expiresAt,
    );
  }

  @override
  Future<AuthApiResult> register({
    required String nama,
    required String email,
    required String password,
  }) async {
    return login(email: email, password: password);
  }

  @override
  Future<void> logout(String accessToken) async {}

  @override
  Future<UserModel> me(String accessToken) async {
    if (meError != null) throw meError!;
    return user;
  }

  @override
  Future<UserModel> getProfile(String accessToken) async => me(accessToken);

  @override
  Future<UserModel> updateProfile(
    String accessToken, {
    required String nama,
    required String email,
    String? noTelepon,
    String? fotoProfil,
  }) async => user;

  @override
  Future<void> changePassword(
    String accessToken, {
    required String currentPassword,
    required String newPassword,
  }) async {}
}

class _StubHttpAdapter implements HttpClientAdapter {
  _StubHttpAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;
  int requestCount = 0;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requestCount++;
    return handler(options);
  }
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  final onePxPng = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
  );

  group('Part A — Offline Authentication', () {
    test('1. First-time user without internet cannot log in offline', () async {
      final store = _InMemorySecureStore();
      final storage = AuthSessionStorage(store: store);
      final api = _ConfigurableAuthApiSource()
        ..loginError = const NetworkException('Offline');
      final repo = UserRepository(
        authApiSource: api,
        sessionStorage: storage,
        apiConfig: const ApiConfig(baseUrl: 'http://127.0.0.1:8000/api'),
      );

      await expectLater(
        () => repo.login('baru@example.com', 'Rahasia123'),
        throwsA(isA<NetworkException>()),
      );
      final restored = await repo.restoreSession();
      expect(restored, AuthSessionStatus.unauthenticated);
    });

    test(
      '2. Previously logged-in user with valid session enters offlineAuthenticated on SocketException / TimeoutException / 502',
      () async {
        final store = _InMemorySecureStore();
        final storage = AuthSessionStorage(store: store);
        final api = _ConfigurableAuthApiSource();
        final repo = UserRepository(
          authApiSource: api,
          sessionStorage: storage,
          apiConfig: const ApiConfig(baseUrl: 'http://127.0.0.1:8000/api'),
        );

        await repo.login('petani@example.com', 'Rahasia123');
        expect(
          store.values.values.any((v) => v.contains('Rahasia123')),
          isFalse,
        );

        for (final error in <Object>[
          const SocketException('No internet'),
          TimeoutException('Timed out'),
          DioException.connectionError(
            requestOptions: RequestOptions(path: '/auth/me'),
            reason: 'Offline',
          ),
          const ServerException('Bad Gateway', statusCode: 502),
        ]) {
          api.meError = error;
          final session = await repo.restoreSession();
          expect(session, AuthSessionStatus.offlineAuthenticated);

          final profile = await repo.getCurrentUserProfile();
          expect(profile?.uid, 'usr_offline_1');
          expect(
            profile?.fotoProfil,
            'https://res.cloudinary.com/demo/image/upload/avatar.png',
          );
        }
      },
    );

    test(
      '3. Logged-out user has session cleared and cannot enter offline',
      () async {
        final store = _InMemorySecureStore();
        final storage = AuthSessionStorage(store: store);
        final api = _ConfigurableAuthApiSource();
        final repo = UserRepository(
          authApiSource: api,
          sessionStorage: storage,
          apiConfig: const ApiConfig(baseUrl: 'http://127.0.0.1:8000/api'),
        );

        await repo.login('petani@example.com', 'Rahasia123');
        await repo.logout();

        api.meError = const SocketException('Offline');
        final session = await repo.restoreSession();
        expect(session, AuthSessionStatus.unauthenticated);
        expect(await repo.getCurrentUserProfile(), isNull);
        expect(store.values, isEmpty);
      },
    );

    test(
      '4. Expired token does NOT fall back to offlineAuthenticated',
      () async {
        final store = _InMemorySecureStore();
        final storage = AuthSessionStorage(store: store);
        final api = _ConfigurableAuthApiSource()
          ..expiresAt = DateTime.now().toUtc().subtract(
            const Duration(minutes: 5),
          );
        final repo = UserRepository(
          authApiSource: api,
          sessionStorage: storage,
          apiConfig: const ApiConfig(baseUrl: 'http://127.0.0.1:8000/api'),
        );

        await repo.login('petani@example.com', 'Rahasia123');
        api.meError = const SocketException('Offline');

        final session = await repo.restoreSession();
        expect(session, AuthSessionStatus.unauthenticated);
        expect(await repo.getCurrentUserProfile(), isNull);
      },
    );

    test(
      '5. Server HTTP 401 clears session and does NOT fall back to offlineAuthenticated',
      () async {
        final store = _InMemorySecureStore();
        final storage = AuthSessionStorage(store: store);
        final api = _ConfigurableAuthApiSource();
        final repo = UserRepository(
          authApiSource: api,
          sessionStorage: storage,
          apiConfig: const ApiConfig(baseUrl: 'http://127.0.0.1:8000/api'),
        );

        await repo.login('petani@example.com', 'Rahasia123');
        api.meError = const ServerException('Unauthorized', statusCode: 401);

        final session = await repo.restoreSession();
        expect(session, AuthSessionStatus.unauthenticated);
        expect(await repo.getCurrentUserProfile(), isNull);
        expect(store.values, isEmpty);
      },
    );
  });

  group('Part B — Shared Persistent Image Cache', () {
    test(
      '1 & 2. SHA-256 deterministic key, magic-byte validation rejects HTML, and valid PNG persists on disk',
      () async {
        final tempDir = Directory.systemTemp.createTempSync('leaf_img_cache_');
        addTearDown(() => tempDir.deleteSync(recursive: true));

        var returnHtml = true;
        final adapter = _StubHttpAdapter((options) async {
          if (returnHtml) {
            return ResponseBody.fromBytes(
              utf8.encode('<html><body>Not an image</body></html>'),
              200,
            );
          }
          return ResponseBody.fromBytes(onePxPng, 200);
        });
        final dio = Dio()..httpClientAdapter = adapter;
        final cache = PersistentImageCache(
          directoryProvider: () async => tempDir.path,
          dio: dio,
          failureCooldown: Duration.zero,
        );

        const url = 'https://res.cloudinary.com/demo/image/upload/plant_1.png';
        expect(
          PersistentImageCache.cacheKeyForUrl(url),
          PersistentImageCache.cacheKeyForUrl(' $url '),
        );

        final rejected = await cache.getOrFetch(url);
        expect(rejected, isNull);
        expect(tempDir.listSync(), isEmpty);

        returnHtml = false;
        final saved = await cache.getOrFetch(url);
        expect(saved, isNotNull);
        expect(saved!.existsSync(), isTrue);
        expect(saved.path.endsWith('.png'), isTrue);
        expect(cache.getCachedFileSync(url)?.path, saved.path);
      },
    );

    test(
      '3. Cached image is served offline with zero additional HTTP requests',
      () async {
        final tempDir = Directory.systemTemp.createTempSync('leaf_img_offline_');
        addTearDown(() => tempDir.deleteSync(recursive: true));

        var isOffline = false;
        final adapter = _StubHttpAdapter((options) async {
          if (isOffline) {
            throw const SocketException('Offline');
          }
          return ResponseBody.fromBytes(onePxPng, 200);
        });
        final dio = Dio()..httpClientAdapter = adapter;
        final cache = PersistentImageCache(
          directoryProvider: () async => tempDir.path,
          dio: dio,
        );

        const url = 'https://res.cloudinary.com/demo/image/upload/avatar.png';
        final first = await cache.getOrFetch(url);
        expect(first, isNotNull);
        expect(adapter.requestCount, 1);

        isOffline = true;
        final secondCacheInstance = PersistentImageCache(
          directoryProvider: () async => tempDir.path,
          dio: dio,
        );
        await secondCacheInstance.warmUp();
        expect(secondCacheInstance.getCachedFileSync(url)?.path, first!.path);
        final cachedOffline = await secondCacheInstance.getOrFetch(url);
        expect(cachedOffline, isNotNull);
        expect(cachedOffline!.path, first.path);
        expect(adapter.requestCount, 1);
      },
    );

    test(
      '4 & 5. In-flight deduplication and offline negative-attempt cooldown prevent spam',
      () async {
        final tempDir = Directory.systemTemp.createTempSync('leaf_img_dedup_');
        addTearDown(() => tempDir.deleteSync(recursive: true));

        var failNext = false;
        final adapter = _StubHttpAdapter((options) async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          if (failNext) throw const SocketException('Offline');
          return ResponseBody.fromBytes(onePxPng, 200);
        });
        final dio = Dio()..httpClientAdapter = adapter;
        final cache = PersistentImageCache(
          directoryProvider: () async => tempDir.path,
          dio: dio,
          failureCooldown: const Duration(seconds: 30),
        );

        const url1 = 'https://res.cloudinary.com/demo/image/upload/dedup.png';
        final results = await Future.wait([
          cache.getOrFetch(url1),
          cache.getOrFetch(url1),
        ]);
        expect(results[0], isNotNull);
        expect(results[1], isNotNull);
        expect(adapter.requestCount, 1);

        failNext = true;
        const url2 = 'https://res.cloudinary.com/demo/image/upload/missing.png';
        expect(await cache.getOrFetch(url2), isNull);
        expect(await cache.getOrFetch(url2), isNull);
        expect(adapter.requestCount, 2);
      },
    );

    testWidgets(
      '6 & 7. CachedNetworkImageView renders cached file offline and falls back when uncached offline',
      (tester) async {
        final tempDir = Directory.systemTemp.createTempSync('leaf_img_widget_');
        addTearDown(() {
          PaintingBinding.instance.imageCache.clear();
          try {
            tempDir.deleteSync(recursive: true);
          } catch (_) {}
        });

        final adapter = _StubHttpAdapter(
          (_) async => throw const SocketException('Offline'),
        );
        final cache = PersistentImageCache(
          directoryProvider: () async => tempDir.path,
          dio: Dio()..httpClientAdapter = adapter,
        );

        const cachedUrl =
            'https://res.cloudinary.com/demo/image/upload/cached.png';
        const uncachedUrl =
            'https://res.cloudinary.com/demo/image/upload/uncached.png';

        await tester.runAsync(() => cache.putBytes(cachedUrl, onePxPng));

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  CachedNetworkImageView(
                    imageUrl: cachedUrl,
                    cache: cache,
                    width: 48,
                    height: 48,
                    fallbackBuilder: (_) => const Icon(Icons.broken_image),
                  ),
                  CachedNetworkImageView(
                    imageUrl: uncachedUrl,
                    cache: cache,
                    width: 48,
                    height: 48,
                    fallbackBuilder: (_) => const Icon(Icons.eco_rounded),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
        await tester.pump();

        expect(
          find.byWidgetPredicate((w) => w is Image && w.image is FileImage),
          findsOneWidget,
        );
        expect(find.byIcon(Icons.eco_rounded), findsOneWidget);
        expect(find.byIcon(Icons.broken_image), findsNothing);
      },
    );

    testWidgets(
      '8 & 9. PlantImage & ScannedLeafImage private Cloudinary URLs use shared PersistentImageCache offline without signedUrlLoader',
      (tester) async {
        const privateCloudUrl =
            'https://res.cloudinary.com/amoce42r/image/private/s--sig--/v1/leafittome/scans/u1/scan_offline.png';
        await tester.runAsync(
          () => PersistentImageCache.instance.putBytes(
            privateCloudUrl,
            onePxPng,
          ),
        );
        addTearDown(
          () => tester.runAsync(
            () => PersistentImageCache.instance.evict(privateCloudUrl),
          ),
        );

        var signedLoaderCalled = false;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  ScannedLeafImage(
                    scanId: 'scan_offline',
                    cloudImageUrl: privateCloudUrl,
                    width: 60,
                    height: 60,
                    signedUrlLoader: (_) async {
                      signedLoaderCalled = true;
                      throw const SocketException('Offline');
                    },
                  ),
                  buildPlantPhotoOrFallback(
                    imagePath: privateCloudUrl,
                    size: 60,
                    fallback: const Icon(Icons.eco),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
        await tester.pump();

        expect(signedLoaderCalled, isFalse);
        expect(
          find.byWidgetPredicate((w) => w is Image && w.image is FileImage),
          findsNWidgets(2),
        );
      },
    );
  });
}
