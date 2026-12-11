import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/auth/auth_session_storage.dart';
import 'package:mobile_app/core/errors/exceptions.dart';
import 'package:mobile_app/core/network/api_client.dart';
import 'package:mobile_app/core/network/api_config.dart';
import 'package:mobile_app/core/sync/sync_manager.dart';
import 'package:mobile_app/data/datasources/local/app_database.dart';
import 'package:mobile_app/data/datasources/remote/cloudinary_source.dart';
import 'package:mobile_app/data/datasources/remote/scan_api_source.dart';
import 'package:mobile_app/data/datasources/remote/sync_api_source.dart';
import 'package:mobile_app/data/models/scan_record_model.dart';
import 'package:mobile_app/data/models/user_model.dart';
import 'package:mobile_app/features/history/widgets/scanned_leaf_image.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _InMemoryStore implements SecureKeyValueStore {
  final Map<String, String> _map = {};

  @override
  Future<void> delete(String key) async => _map.remove(key);

  @override
  Future<String?> read(String key) async => _map[key];

  @override
  Future<void> write(String key, String value) async => _map[key] = value;
}

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) {
    return handler(options);
  }
}

class _MockSyncApi implements SyncApiSource {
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
      serverTime: '2026-12-06T15:30:00Z',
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
      serverTime: '2026-12-06T15:30:00Z',
    );
  }
}

class _MockScanApi implements ScanApiSource {
  int signatureCalls = 0;
  int confirmCalls = 0;
  bool returnExpiredFirstSignature = false;
  int failNextConfirms = 0;

  @override
  Future<CloudinaryUploadSignature> requestImageUploadSignature(
    String scanId,
  ) async {
    signatureCalls++;
    final expired = returnExpiredFirstSignature && signatureCalls == 1;
    return CloudinaryUploadSignature(
      cloudName: 'amoce42r',
      apiKey: 'api_key_pub',
      timestamp: 1765000000,
      signature: 'sig_${signatureCalls}_40hex',
      publicId: '${scanId}_rand',
      folder: 'leafittome/scans/user-a',
      allowedFormats: 'jpg,jpeg,png,webp',
      resourceType: 'image',
      uploadUrl: 'https://api.cloudinary.com/v1_1/amoce42r/image/upload',
      expiresAt: expired
          ? DateTime.now().toUtc().subtract(const Duration(minutes: 1))
          : DateTime.now().toUtc().add(const Duration(minutes: 15)),
    );
  }

  @override
  Future<CloudinaryConfirmResult> confirmImageUpload(
    String scanId,
    CloudinaryUploadResult uploadResult,
  ) async {
    confirmCalls++;
    if (failNextConfirms > 0) {
      failNextConfirms--;
      throw const NetworkException('Confirm network timeout');
    }
    return CloudinaryConfirmResult(
      scan: ScanRecordModel(
        id: scanId,
        userId: 'user-a',
        diseaseName: 'Healthy',
        confidence: 0.98,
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
  Future<void> deleteScan(String scanId) async {}

  @override
  Future<Uint8List> fetchScanImageBytes(String scanId) async => Uint8List(0);

  @override
  Future<ScanImageUrlResult> getScanImageUrl(String scanId) async =>
      ScanImageUrlResult(
        imageUrl: 'https://api.cloudinary.com/v1_1/amoce42r/image/download?id=$scanId',
        expiresAt: DateTime.now().toUtc().add(const Duration(minutes: 5)),
        deliveryType: 'private',
      );

  @override
  Future<ScanRecordModel> getScanById(String scanId) =>
      throw UnimplementedError();

  @override
  Future<List<ScanRecordModel>> getScans({
    int limit = 50,
    int offset = 0,
    String? plantId,
  }) async => [];

  @override
  Future<void> saveScan(ScanRecordModel scan) async {}

  @override
  Future<ScanRecordModel> updateScan(ScanRecordModel scan) =>
      throw UnimplementedError();

  @override
  Future<String?> uploadScanImage(String scanId, String localPath) async =>
      null;
}

class _MockSignedUploader implements SignedCloudinaryUploader {
  int uploadCalls = 0;
  int failNextUploads = 0;

  @override
  Future<CloudinaryUploadResult> uploadSignedScanImage({
    required String localPath,
    required CloudinaryUploadSignature signature,
  }) async {
    uploadCalls++;
    if (failNextUploads > 0) {
      failNextUploads--;
      throw const NetworkException('Cloudinary upload failed temporarily');
    }
    final fullId = '${signature.folder}/${signature.publicId}';
    return CloudinaryUploadResult(
      secureUrl: 'https://res.cloudinary.com/amoce42r/image/upload/v1/$fullId.png',
      publicId: fullId,
      format: 'png',
      version: 1,
      signature: 'resp_sig_hex',
    );
  }
}

void main() {
  sqfliteFfiInit();

  test('ScanApiSource & CloudinarySource melakukan signed upload tanpa API Secret', () async {
    final store = _InMemoryStore();
    final sessionStorage = AuthSessionStorage(store: store);
    await sessionStorage.saveSession(
      user: UserModel(
        uid: 'usr_1',
        namaLengkap: 'Tester',
        email: 'tester@example.com',
        createdAt: DateTime.utc(2026, 12, 1),
        updatedAt: DateTime.utc(2026, 12, 1),
      ),
      accessToken: 'tok_bearer_abc',
      expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
    );

    const apiConfig = ApiConfig(baseUrl: 'https://api.example.test/api');
    final phpDio = createApiClient(config: apiConfig);
    String? authHeader;
    phpDio.httpClientAdapter = _StubAdapter((options) async {
      authHeader = options.headers['Authorization'] as String?;
      if (options.path.endsWith('/image/signature')) {
        return ResponseBody.fromString(
          jsonEncode({
            'cloud_name': 'amoce42r',
            'api_key': 'pub_key_123',
            'timestamp': 1765000000,
            'signature': 'sha1_upload_sig',
            'public_id': 'scn-1_abc',
            'folder': 'leafittome/scans/usr_1',
            'allowed_formats': 'jpg,jpeg,png,webp',
            'resource_type': 'image',
            'upload_url': 'https://api.cloudinary.com/v1_1/amoce42r/image/upload',
            'expires_at': DateTime.now().toUtc().add(const Duration(minutes: 15)).toIso8601String(),
          }),
          200,
          headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
        );
      }
      return ResponseBody.fromString(
        jsonEncode({
          'scan': {
            'id_riwayat': 'scn-1',
            'id_pengguna': 'usr_1',
            'nama_penyakit': 'Healthy',
            'confidence_score': 0.99,
            'tanggal_pemeriksaan': '2026-12-06T15:00:00Z',
            'cloud_image_url': 'https://res.cloudinary.com/amoce42r/image/upload/v1/leafittome/scans/usr_1/scn-1_abc.png',
            'status_sinkronisasi': 'synced',
          },
          'cloud_image_url': 'https://res.cloudinary.com/amoce42r/image/upload/v1/leafittome/scans/usr_1/scn-1_abc.png',
          'cloudinary_public_id': 'leafittome/scans/usr_1/scn-1_abc',
        }),
        200,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    });

    final scanApi = ScanApiSourceImpl(
      phpDio,
      apiConfig: apiConfig,
      sessionStorage: sessionStorage,
    );

    final sig = await scanApi.requestImageUploadSignature('scn-1');
    expect(authHeader, 'Bearer tok_bearer_abc');
    expect(sig.cloudName, 'amoce42r');
    expect(sig.uploadUrl, 'https://api.cloudinary.com/v1_1/amoce42r/image/upload');

    final tempDir = await Directory.systemTemp.createTemp('leafittome_cld_');
    final photoFile = File('${tempDir.path}/leaf.png');
    await photoFile.writeAsBytes(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      ),
    );

    try {
      final cldDio = Dio();
      String? postedUrl;
      cldDio.httpClientAdapter = _StubAdapter((options) async {
        postedUrl = options.uri.toString();
        return ResponseBody.fromString(
          jsonEncode({
            'secure_url': 'https://res.cloudinary.com/amoce42r/image/upload/v1/leafittome/scans/usr_1/scn-1_abc.png',
            'public_id': 'leafittome/scans/usr_1/scn-1_abc',
            'format': 'png',
            'version': 1,
            'signature': 'resp_sig',
            'resource_type': 'image',
          }),
          200,
          headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
        );
      });

      final cldSource = CloudinarySource(dio: cldDio);
      // Unsigned upload must throw UnsupportedError
      expect(
        () => cldSource.uploadScanImage(userId: 'usr_1', localPath: photoFile.path),
        throwsUnsupportedError,
      );

      final uploadRes = await cldSource.uploadSignedScanImage(
        localPath: photoFile.path,
        signature: sig,
      );
      expect(postedUrl, sig.uploadUrl);
      expect(uploadRes.publicId, 'leafittome/scans/usr_1/scn-1_abc');

      final confirmRes = await scanApi.confirmImageUpload('scn-1', uploadRes);
      expect(confirmRes.cloudImageUrl, uploadRes.secureUrl);
      expect(await photoFile.exists(), isTrue);
    } finally {
      await tempDir.delete(recursive: true);
    }
  });

  test('SyncManager: signed upload, skip URL Cloudinary & PHP lama, retry, expired signature, confirm failure recovery, dan isolasi akun', () async {
    final tempDir = await Directory.systemTemp.createTemp('leafittome_f2c2_');
    final photoFile = File('${tempDir.path}/leaf.png');
    await photoFile.writeAsBytes(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      ),
    );

    final db = AppDatabase.forTesting(
      databaseFactory: databaseFactoryFfi,
      databasePath: '${tempDir.path}/f2c2.db',
    );

    try {
      final scanApi = _MockScanApi()..returnExpiredFirstSignature = true;
      final uploader = _MockSignedUploader()..failNextUploads = 1;
      final syncManager = SyncManager(
        localDb: db,
        apiSource: scanApi,
        syncApiSource: _MockSyncApi(),
        apiConfig: const ApiConfig(baseUrl: 'https://api.example.test/api'),
        signedCloudinaryUploader: uploader,
        initialBackoff: const Duration(milliseconds: 5),
        maxBackoff: const Duration(milliseconds: 10),
      );

      // Scan baru user-a (butuh upload) + scan lama PHP + scan sudah di Cloudinary
      await db.saveScanResult(
        ScanRecordModel(
          id: 'scn-new',
          userId: 'user-a',
          diseaseName: 'Healthy',
          confidence: 0.99,
          localImagePath: photoFile.path,
          scannedAt: DateTime.utc(2026, 12, 6, 10),
        ),
      );
      await db.insertScan(
        ScanRecordModel(
          id: 'scn-legacy-php',
          userId: 'user-a',
          diseaseName: 'Healthy',
          confidence: 0.95,
          localImagePath: photoFile.path,
          cloudImageUrl: '/api/scans/scn-legacy-php/image',
          scannedAt: DateTime.utc(2026, 12, 5, 10),
          isSynced: true,
        ),
      );
      await db.insertScan(
        ScanRecordModel(
          id: 'scn-already-cld',
          userId: 'user-a',
          diseaseName: 'Healthy',
          confidence: 0.97,
          localImagePath: photoFile.path,
          cloudImageUrl: 'https://res.cloudinary.com/amoce42r/image/upload/v1/leafittome/scans/user-a/done.png',
          scannedAt: DateTime.utc(2026, 12, 5, 11),
          isSynced: true,
        ),
      );

      // User B tidak boleh menyinkronkan foto User A
      final resB = await syncManager.syncPendingRecords('user-b');
      expect(resB.photoUploadedCount, 0);
      expect(uploader.uploadCalls, 0);

      // First sync for User A: expired first signature -> requests 2nd signature; upload fails once -> retries & succeeds;
      // make confirm fail across all retries (maxRetries=3 => 4 attempts) so pendingConfirm is persisted!
      scanApi.failNextConfirms = 10;
      final resA1 = await syncManager.syncPendingRecords('user-a');
      expect(scanApi.signatureCalls, 2); // expired signature re-requested
      expect(uploader.uploadCalls, 2); // 1 failed + 1 retry succeeded
      expect(resA1.photoPendingCount, 1);
      expect(await photoFile.exists(), isTrue);

      // Second sync for User A with confirm now working: MUST confirm WITHOUT re-uploading to Cloudinary!
      scanApi.failNextConfirms = 0;
      final uploadsBeforeConfirmRetry = uploader.uploadCalls;
      final resA2 = await syncManager.syncPendingRecords('user-a');
      expect(resA2.photoUploadedCount, 1);
      expect(uploader.uploadCalls, uploadsBeforeConfirmRetry);

      // Third sync: already uploaded (Cloudinary + legacy PHP) -> skipped!
      final resA3 = await syncManager.syncPendingRecords('user-a');
      expect(resA3.photoUploadedCount, 0);
      expect(uploader.uploadCalls, uploadsBeforeConfirmRetry);
    } finally {
      await db.close();
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets('ScannedLeafImage memuat foto lama PHP melalui endpoint terautentikasi dan mendukung URL Cloudinary', (tester) async {
    final pngBytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    String? requestedScanId;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              ScannedLeafImage(
                cloudImageUrl: '/api/scans/scn-legacy-99/image',
                width: 48,
                height: 48,
                authenticatedBytesLoader: (scanId) async {
                  requestedScanId = scanId;
                  return Uint8List.fromList(pngBytes);
                },
              ),
              const ScannedLeafImage(
                cloudImageUrl: 'https://res.cloudinary.com/amoce42r/image/upload/v1/leafittome/scans/u/p.png',
                width: 48,
                height: 48,
              ),
            ],
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(requestedScanId, 'scn-legacy-99');
    expect(find.byType(Image), findsWidgets);
  });
}
