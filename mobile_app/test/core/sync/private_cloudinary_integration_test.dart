import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/auth/auth_session_storage.dart';
import 'package:mobile_app/core/cache/cached_network_image_view.dart';
import 'package:mobile_app/core/errors/exceptions.dart';
import 'package:mobile_app/core/network/api_client.dart';
import 'package:mobile_app/core/network/api_config.dart';
import 'package:mobile_app/core/sync/sync_manager.dart';
import 'package:mobile_app/core/utils/signed_photo_url_cache.dart';
import 'package:mobile_app/data/datasources/local/app_database.dart';
import 'package:mobile_app/data/datasources/remote/cloudinary_source.dart';
import 'package:mobile_app/data/datasources/remote/scan_api_source.dart';
import 'package:mobile_app/data/datasources/remote/sync_api_source.dart';
import 'package:mobile_app/data/models/scan_record_model.dart';
import 'package:mobile_app/data/models/user_model.dart';
import 'package:mobile_app/features/history/widgets/scanned_leaf_image.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _InMemoryStore implements SecureKeyValueStore {
  final Map<String, String> _map = <String, String>{};

  @override
  Future<void> delete(String key) async => _map.remove(key);

  @override
  Future<String?> read(String key) async => _map[key];

  @override
  Future<void> write(String key, String value) async => _map[key] = value;
}

class _RecordingMultipartAdapter implements HttpClientAdapter {
  List<int> capturedBody = <int>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    capturedBody = <int>[];
    if (requestStream != null) {
      await for (final chunk in requestStream) {
        capturedBody.addAll(chunk);
      }
    }

    return ResponseBody.fromString(
      jsonEncode({
        'public_id': 'leafittome/scans/user-a/scan_private_1',
        'secure_url':
            'https://res.cloudinary.com/amoce42r/image/private/v1765000000/leafittome/scans/user-a/scan_private_1.jpg',
        'version': 1765000000,
        'format': 'jpg',
        'signature': 'resp_sig_123',
        'resource_type': 'image',
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _CapturingApiAdapter implements HttpClientAdapter {
  RequestOptions? lastRequest;
  int statusCode = 200;
  Map<String, dynamic> body = <String, dynamic>{};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastRequest = options;
    return ResponseBody.fromString(
      jsonEncode(body),
      statusCode,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _FakeSyncApi implements SyncApiSource {
  @override
  Future<SyncPullResult> pullChanges({
    String? plantCursor,
    String? scanCursor,
    int limit = 50,
  }) async {
    return const SyncPullResult(
      plants: [],
      scans: [],
      nextPlantCursor: null,
      nextScanCursor: null,
      hasMore: false,
      serverTime: '2026-12-06T12:00:00Z',
    );
  }

  @override
  Future<SyncPushResult> pushBatch({
    required List<Map<String, dynamic>> plants,
    required List<Map<String, dynamic>> scans,
  }) async {
    return SyncPushResult(
      plants: const [],
      scans: scans
          .map(
            (s) => SyncPushItemResult(
              id: (s['id_riwayat'] ?? '') as String,
              status: 'synced',
              record: s,
            ),
          )
          .toList(),
      serverTime: '2026-12-06T12:00:00Z',
    );
  }
}

class _PrivateScanApiMock implements ScanApiSource {
  int signatureCalls = 0;
  int confirmCalls = 0;
  String? lastConfirmedUrl;

  @override
  Future<CloudinaryUploadSignature> requestImageUploadSignature(
    String scanId,
  ) async {
    signatureCalls++;
    return CloudinaryUploadSignature(
      cloudName: 'amoce42r',
      apiKey: 'api_key_pub',
      timestamp: 1765000000,
      signature: 'sig_private_40hex',
      publicId: '${scanId}_priv',
      folder: 'leafittome/scans/user-a',
      allowedFormats: 'jpg,jpeg,png,webp',
      resourceType: 'image',
      type: 'private',
      uploadUrl: 'https://api.cloudinary.com/v1_1/amoce42r/image/upload',
      expiresAt: DateTime.now().toUtc().add(const Duration(minutes: 15)),
    );
  }

  @override
  Future<CloudinaryConfirmResult> confirmImageUpload(
    String scanId,
    CloudinaryUploadResult uploadResult,
  ) async {
    confirmCalls++;
    lastConfirmedUrl = uploadResult.secureUrl;
    return CloudinaryConfirmResult(
      scan: ScanRecordModel(
        id: scanId,
        userId: 'user-a',
        diseaseName: 'Healthy',
        confidence: 0.99,
        localImagePath: '',
        cloudImageUrl: uploadResult.secureUrl,
        scannedAt: DateTime.utc(2026, 12, 6),
        isSynced: true,
      ),
      cloudImageUrl: uploadResult.secureUrl,
      cloudinaryPublicId: uploadResult.publicId,
    );
  }

  @override
  Future<ScanImageUrlResult> getScanImageUrl(String scanId) async =>
      ScanImageUrlResult(
        imageUrl:
            'https://api.cloudinary.com/v1_1/amoce42r/image/download?public_id=$scanId',
        expiresAt: DateTime.now().toUtc().add(const Duration(seconds: 300)),
        deliveryType: 'private',
      );

  @override
  Future<void> deleteScan(String scanId) async {}

  @override
  Future<Uint8List> fetchScanImageBytes(String scanId) async => Uint8List(0);

  @override
  Future<ScanRecordModel> getScanById(String scanId) =>
      throw UnimplementedError();

  @override
  Future<List<ScanRecordModel>> getScans({
    int limit = 50,
    int offset = 0,
    String? plantId,
  }) async =>
      [];

  @override
  Future<void> saveScan(ScanRecordModel scan) async {}

  @override
  Future<ScanRecordModel> updateScan(ScanRecordModel scan) =>
      throw UnimplementedError();

  @override
  Future<String?> uploadScanImage(String scanId, String localPath) async =>
      null;
}

class _PrivateUploaderMock implements SignedCloudinaryUploader {
  int uploadCalls = 0;
  String? lastTypeSent;

  @override
  Future<CloudinaryUploadResult> uploadSignedScanImage({
    required String localPath,
    required CloudinaryUploadSignature signature,
  }) async {
    uploadCalls++;
    lastTypeSent = signature.type;
    return const CloudinaryUploadResult(
      secureUrl:
          'https://res.cloudinary.com/amoce42r/image/private/v1765000000/leafittome/scans/user-a/scan_priv.jpg',
      publicId: 'leafittome/scans/user-a/scan_priv',
      version: 1765000000,
      format: 'jpg',
      signature: 'resp_sig_priv',
      resourceType: 'image',
    );
  }
}

void main() {
  sqfliteFfiInit();

  group('Stage F2C.5C — Private Cloudinary Integration', () {
    test(
      '1. CloudinarySource mengirim field type sesuai response signature backend',
      () async {
        final tempDir = await Directory.systemTemp.createTemp('leaf_f2c5c_up_');
        final photoFile = File('${tempDir.path}/leaf.png');
        await photoFile.writeAsBytes(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
          ),
        );

        try {
          final adapter = _RecordingMultipartAdapter();
          final dio = Dio()..httpClientAdapter = adapter;
          final source = CloudinarySource(dio: dio);

          final sigFromBackend = CloudinaryUploadSignature.fromJson({
            'cloud_name': 'amoce42r',
            'api_key': 'pub_key',
            'timestamp': 1765000000,
            'signature': 'abcdef123456',
            'public_id': 'scan_private_1',
            'folder': 'leafittome/scans/user-a',
            'allowed_formats': 'jpg,jpeg,png,webp',
            'resource_type': 'image',
            'type': 'private',
            'upload_url':
                'https://api.cloudinary.com/v1_1/amoce42r/image/upload',
            'expires_at': DateTime.now()
                .toUtc()
                .add(const Duration(minutes: 10))
                .toIso8601String(),
          });

          final result = await source.uploadSignedScanImage(
            localPath: photoFile.path,
            signature: sigFromBackend,
          );

          final bodyText =
              utf8.decode(adapter.capturedBody, allowMalformed: true);
          expect(sigFromBackend.type, 'private');
          expect(bodyText, contains('name="type"'));
          expect(bodyText, contains('private'));
          expect(result.secureUrl, contains('/image/private/'));
        } finally {
          await tempDir.delete(recursive: true);
        }
      },
    );

    test(
      '2 & 3. SyncManager menyimpan /image/private/, tidak re-upload, dan mempertahankan foto lokal',
      () async {
        final tempDir =
            await Directory.systemTemp.createTemp('leaf_f2c5c_sync_');
        final photoFile = File('${tempDir.path}/leaf_priv.png');
        await photoFile.writeAsBytes(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
          ),
        );

        final db = AppDatabase.forTesting(
          databaseFactory: databaseFactoryFfi,
          databasePath: '${tempDir.path}/priv_sync.db',
        );

        try {
          final scan = ScanRecordModel(
            id: 'scan_priv_1',
            userId: 'user-a',
            diseaseName: 'Early Blight',
            confidence: 0.91,
            localImagePath: photoFile.path,
            scannedAt: DateTime.utc(2026, 12, 6),
          );
          await db.saveScanResult(scan);

          final scanApi = _PrivateScanApiMock();
          final uploader = _PrivateUploaderMock();
          final manager = SyncManager(
            localDb: db,
            apiSource: scanApi,
            syncApiSource: _FakeSyncApi(),
            apiConfig: const ApiConfig(baseUrl: 'https://api.example.test/api'),
            signedCloudinaryUploader: uploader,
            initialBackoff: const Duration(milliseconds: 5),
            maxBackoff: const Duration(milliseconds: 10),
          );

          final first = await manager.syncPendingRecords('user-a');
          expect(first.photoUploadedCount, 1);
          expect(uploader.lastTypeSent, 'private');
          expect(scanApi.lastConfirmedUrl, contains('/image/private/'));

          final stored = (await db.getScansByUser('user-a'))
              .where((s) => s.id == 'scan_priv_1')
              .firstOrNull;
          expect(stored?.cloudImageUrl, contains('/image/private/'));
          expect(stored?.localImagePath, photoFile.path);
          expect(await photoFile.exists(), isTrue);

          final second = await manager.syncPendingRecords('user-a');
          expect(second.photoUploadedCount, 0);
          expect(scanApi.signatureCalls, 1);
          expect(uploader.uploadCalls, 1);
          expect(
            SyncManager.isPhotoAlreadySynced(stored?.cloudImageUrl),
            isTrue,
          );
        } finally {
          await db.close();
          await tempDir.delete(recursive: true);
        }
      },
    );

    test(
      '4. ScanApiSource.getScanImageUrl memanggil GET /scans/{id}/image-url dengan Bearer token',
      () async {
        final sessionStorage = AuthSessionStorage(store: _InMemoryStore());
        await sessionStorage.saveSession(
          user: UserModel(
            uid: 'user-a',
            namaLengkap: 'User A',
            email: 'a@example.com',
            createdAt: DateTime.utc(2026, 12, 1),
            updatedAt: DateTime.utc(2026, 12, 1),
          ),
          accessToken: 'bearer-secret-token',
          expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
        );

        const apiConfig = ApiConfig(baseUrl: 'https://example.test/api');
        final adapter = _CapturingApiAdapter()
          ..statusCode = 200
          ..body = {
            'image_url':
                'https://api.cloudinary.com/v1_1/amoce42r/image/download?sig=abc',
            'expires_at': '2026-12-06T12:05:00Z',
            'delivery_type': 'private',
          };
        final dio = createApiClient(config: apiConfig)
          ..httpClientAdapter = adapter;

        final source = ScanApiSourceImpl(
          dio,
          apiConfig: apiConfig,
          sessionStorage: sessionStorage,
        );

        final result = await source.getScanImageUrl('scan/42');
        expect(adapter.lastRequest?.method, 'GET');
        expect(adapter.lastRequest?.path, '/scans/scan%2F42/image-url');
        expect(
          adapter.lastRequest?.headers['Authorization'],
          'Bearer bearer-secret-token',
        );
        expect(
          result.imageUrl,
          'https://api.cloudinary.com/v1_1/amoce42r/image/download?sig=abc',
        );
        expect(result.deliveryType, 'private');
        expect(result.expiresAt, DateTime.utc(2026, 12, 6, 12, 5));
      },
    );

    test(
      '5 & 6. SignedPhotoUrlCache mengisolasi per (userId, scanId), menghormati expires_at, dedup in-flight, dan clear saat logout',
      () async {
        var now = DateTime.utc(2026, 12, 6, 12, 0, 0);
        final cache = SignedPhotoUrlCache(
          nowProvider: () => now,
          expiryLeeway: const Duration(seconds: 15),
        );

        var fetchCount = 0;
        Future<ScanImageUrlResult> fetchFor(String id, Duration ttl) async {
          fetchCount++;
          await Future<void>.delayed(const Duration(milliseconds: 10));
          return ScanImageUrlResult(
            imageUrl: 'https://signed.test/$id?n=$fetchCount',
            expiresAt: now.add(ttl),
            deliveryType: 'private',
          );
        }

        // Dedup concurrent requests for same (userId, scanId)
        final concurrent = await Future.wait<ScanImageUrlResult>([
          cache.getOrFetch(
            userId: 'user-a',
            scanId: 'scan-1',
            fetcher: () => fetchFor('scan-1', const Duration(seconds: 300)),
          ),
          cache.getOrFetch(
            userId: 'user-a',
            scanId: 'scan-1',
            fetcher: () => fetchFor('scan-1', const Duration(seconds: 300)),
          ),
        ]);
        expect(fetchCount, 1);
        expect(concurrent[0].imageUrl, concurrent[1].imageUrl);

        // Isolated by userId
        await cache.getOrFetch(
          userId: 'user-b',
          scanId: 'scan-1',
          fetcher: () => fetchFor('scan-1-b', const Duration(seconds: 300)),
        );
        expect(fetchCount, 2);

        // Advance time within leeway -> expired -> refetch
        now = now.add(const Duration(seconds: 290));
        await cache.getOrFetch(
          userId: 'user-a',
          scanId: 'scan-1',
          fetcher: () => fetchFor('scan-1', const Duration(seconds: 300)),
        );
        expect(fetchCount, 3);

        // Clear on logout / account switch
        cache.clearAll();
        expect(cache.length, 0);
        await cache.getOrFetch(
          userId: 'user-a',
          scanId: 'scan-1',
          fetcher: () => fetchFor('scan-1', const Duration(seconds: 300)),
        );
        expect(fetchCount, 4);
      },
    );

    testWidgets(
      '7. ScannedLeafImage refresh satu kali pada 401/403 lalu fallback tanpa loop tak terbatas',
      (tester) async {
        final cache = SignedPhotoUrlCache();
        var loaderCalls = 0;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ScannedLeafImage(
                scanId: 'scan_priv_retry',
                userId: 'user-a',
                cloudImageUrl:
                    'https://res.cloudinary.com/amoce42r/image/private/v1/leafittome/scans/user-a/scan_priv_retry.jpg',
                signedUrlCache: cache,
                signedUrlLoader: (scanId) async {
                  loaderCalls++;
                  return ScanImageUrlResult(
                    imageUrl:
                        'https://signed.test/$scanId?attempt=$loaderCalls',
                    expiresAt:
                        DateTime.now().toUtc().add(const Duration(minutes: 5)),
                    deliveryType: 'private',
                  );
                },
                privateImageBuilder: (context, signedUrl, onImageError) {
                  return Column(
                    children: [
                      Text('IMG:$signedUrl'),
                      TextButton(
                        onPressed: onImageError,
                        child: const Text('Trigger403'),
                      ),
                    ],
                  );
                },
                fallbackWidget: const Text('FALLBACK_SHOWN'),
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();
        expect(loaderCalls, 1);
        expect(
          find.text('IMG:https://signed.test/scan_priv_retry?attempt=1'),
          findsOneWidget,
        );

        // First 401/403 triggers single refresh
        await tester.tap(find.text('Trigger403'));
        await tester.pumpAndSettle();
        expect(loaderCalls, 2);
        expect(
          find.text('IMG:https://signed.test/scan_priv_retry?attempt=2'),
          findsOneWidget,
        );

        // Second error does NOT loop; falls back gracefully
        await tester.tap(find.text('Trigger403'));
        await tester.pumpAndSettle();
        expect(loaderCalls, 2);
        expect(find.text('FALLBACK_SHOWN'), findsOneWidget);
      },
    );

    testWidgets(
      '8. Foto lokal diprioritaskan jika masih tersedia tanpa memanggil signedUrlLoader',
      (tester) async {
        late Directory tempDir;
        late File photoFile;
        await tester.runAsync(() async {
          tempDir = await Directory.systemTemp.createTemp('leaf_f2c5c_loc_');
          photoFile = File('${tempDir.path}/local_leaf.png');
          await photoFile.writeAsBytes(
            base64Decode(
              'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
            ),
          );
        });

        var loaderCalled = false;
        try {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: ScannedLeafImage(
                  scanId: 'scan_local',
                  localPath: photoFile.path,
                  cloudImageUrl:
                      'https://res.cloudinary.com/amoce42r/image/private/v1/leafittome/scans/user-a/scan_local.jpg',
                  signedUrlLoader: (_) async {
                    loaderCalled = true;
                    throw UnimplementedError();
                  },
                ),
              ),
            ),
          );
          await tester.pump();
          expect(find.byType(Image), findsOneWidget);
          expect(loaderCalled, isFalse);
        } finally {
          await tester.runAsync(() => tempDir.delete(recursive: true));
        }
      },
    );

    testWidgets(
      '9 & 10. Foto public legacy (upload) dan PHP legacy (/api/scans/{id}/image) tetap kompatibel',
      (tester) async {
        var signedLoaderCalled = false;
        var phpBytesCalled = false;
        final onePxPng = base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  ScannedLeafImage(
                    scanId: 'scan_pub',
                    cloudImageUrl:
                        'https://res.cloudinary.com/amoce42r/image/upload/v1/leafittome/scans/user-a/scan_pub.jpg',
                    signedUrlLoader: (_) async {
                      signedLoaderCalled = true;
                      throw UnimplementedError();
                    },
                  ),
                  ScannedLeafImage(
                    cloudImageUrl: '/api/scans/scan_php/image',
                    authenticatedBytesLoader: (scanId) async {
                      phpBytesCalled = scanId == 'scan_php';
                      return onePxPng;
                    },
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(signedLoaderCalled, isFalse);
        expect(phpBytesCalled, isTrue);
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is CachedNetworkImageView &&
                w.imageUrl ==
                    'https://res.cloudinary.com/amoce42r/image/upload/v1/leafittome/scans/user-a/scan_pub.jpg',
          ),
          findsOneWidget,
        );
        expect(
          find.byWidgetPredicate(
            (w) => w is Image && w.image is MemoryImage,
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '11. Error 404 atau offline pada private photo fallback gracefully tanpa crash',
      (tester) async {
        final cache = SignedPhotoUrlCache();

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Scaffold(
                body: ScannedLeafImage(
                  scanId: 'scan_404',
                  cloudImageUrl:
                      'https://res.cloudinary.com/amoce42r/image/private/v1/leafittome/scans/user-a/scan_404.jpg',
                  signedUrlCache: cache,
                  signedUrlLoader: (_) async {
                    throw const ServerException('Not found', statusCode: 404);
                  },
                  fallbackWidget: const Text('SAFE_FALLBACK_404'),
                ),
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();
        expect(find.text('SAFE_FALLBACK_404'), findsOneWidget);
      },
    );
  });
}
