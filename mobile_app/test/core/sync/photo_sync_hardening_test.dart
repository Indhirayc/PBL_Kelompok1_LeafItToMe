import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/errors/exceptions.dart';
import 'package:mobile_app/core/network/api_config.dart';
import 'package:mobile_app/core/sync/sync_manager.dart';
import 'package:mobile_app/data/datasources/local/app_database.dart';
import 'package:mobile_app/data/datasources/remote/cloudinary_source.dart';
import 'package:mobile_app/data/datasources/remote/scan_api_source.dart';
import 'package:mobile_app/data/datasources/remote/sync_api_source.dart';
import 'package:mobile_app/data/models/scan_record_model.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _HardeningSyncApi implements SyncApiSource {
  _HardeningSyncApi({this.pulledScans = const []});

  final List<Map<String, dynamic>> pulledScans;

  @override
  Future<SyncPullResult> pullChanges({
    String? plantCursor,
    String? scanCursor,
    int limit = 50,
  }) async {
    return SyncPullResult(
      plants: const [],
      scans: pulledScans,
      nextPlantCursor: plantCursor,
      nextScanCursor: '2026-12-06T12:00:00Z',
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

class _HardeningScanApi implements ScanApiSource {
  int signatureCalls = 0;
  int confirmCalls = 0;
  bool failConfirmWith422 = false;

  @override
  Future<CloudinaryUploadSignature> requestImageUploadSignature(
    String scanId,
  ) async {
    signatureCalls++;
    return CloudinaryUploadSignature(
      cloudName: 'amoce42r',
      apiKey: 'pub_key',
      timestamp: 1765000000,
      signature: 'sig_hardening_$signatureCalls',
      publicId: '${scanId}_p',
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
    if (failConfirmWith422) {
      throw const ServerException(
        'Otorisasi upload Cloudinary telah kedaluwarsa.',
        statusCode: 422,
      );
    }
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
  Future<void> deleteScan(String scanId) async {}

  @override
  Future<Uint8List> fetchScanImageBytes(String scanId) async => Uint8List(0);

  @override
  Future<ScanRecordModel> getScanById(String scanId) =>
      throw UnimplementedError();

  @override
  Future<ScanImageUrlResult> getScanImageUrl(String scanId) async =>
      ScanImageUrlResult(
        imageUrl: 'https://api.cloudinary.com/v1_1/amoce42r/image/download?id=$scanId',
        expiresAt: DateTime.now().toUtc().add(const Duration(minutes: 5)),
        deliveryType: 'private',
      );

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

class _HardeningUploader implements SignedCloudinaryUploader {
  int uploadCalls = 0;

  @override
  Future<CloudinaryUploadResult> uploadSignedScanImage({
    required String localPath,
    required CloudinaryUploadSignature signature,
  }) async {
    uploadCalls++;
    return const CloudinaryUploadResult(
      secureUrl:
          'https://res.cloudinary.com/amoce42r/image/private/v1765000000/leafittome/scans/user-a/recovered.jpg',
      publicId: 'leafittome/scans/user-a/recovered',
      version: 1765000000,
      format: 'jpg',
      signature: 'sig_resp',
      resourceType: 'image',
    );
  }
}

void main() {
  sqfliteFfiInit();

  group('Stage F2C.6A — Photo Sync Compatibility & Recovery Hardening', () {
    test(
      'Dua perangkat dengan scan ID sama: Pull berjalan sebelum Photo Sync sehingga foto yang sudah ada di server tidak di-upload ulang dan foto lokal tetap terjaga',
      () async {
        final tempDir = await Directory.systemTemp.createTemp('leaf_f2c6a_1_');
        final photoFile = File('${tempDir.path}/device_b_leaf.png');
        await photoFile.writeAsBytes(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
          ),
        );

        final db = AppDatabase.forTesting(
          databaseFactory: databaseFactoryFfi,
          databasePath: '${tempDir.path}/two_device.db',
        );

        try {
          // Device B has scan_shared locally with local photo and cloudImageUrl == null
          await db.insertScan(
            ScanRecordModel(
              id: 'scan_shared',
              userId: 'user-a',
              diseaseName: 'Healthy',
              confidence: 0.96,
              localImagePath: photoFile.path,
              cloudImageUrl: null,
              scannedAt: DateTime.utc(2026, 12, 6, 10),
              isSynced: true,
            ),
          );

          // Server already has private cloud_image_url uploaded by Device A
          final syncApi = _HardeningSyncApi(
            pulledScans: [
              {
                'id_riwayat': 'scan_shared',
                'id_pengguna': 'user-a',
                'disease_label': 'Healthy',
                'confidence_score': 0.96,
                'cloud_image_url':
                    'https://res.cloudinary.com/amoce42r/image/private/v1765000000/leafittome/scans/user-a/scan_shared.jpg',
                'tanggal_pemeriksaan': '2026-12-06T10:00:00Z',
                'created_at': '2026-12-06T10:00:00Z',
                'updated_at': '2026-12-06T10:01:00Z',
                'deleted_at': null,
              },
            ],
          );
          final scanApi = _HardeningScanApi();
          final uploader = _HardeningUploader();

          final manager = SyncManager(
            localDb: db,
            apiSource: scanApi,
            syncApiSource: syncApi,
            apiConfig: const ApiConfig(baseUrl: 'https://api.example.test/api'),
            signedCloudinaryUploader: uploader,
          );

          final result = await manager.syncPendingRecords('user-a');
          expect(result.pulledCount, 1);
          expect(result.photoUploadedCount, 0);
          expect(scanApi.signatureCalls, 0);
          expect(uploader.uploadCalls, 0);

          final stored = (await db.getScansByUser('user-a'))
              .firstWhere((s) => s.id == 'scan_shared');
          expect(stored.cloudImageUrl, contains('/image/private/'));
          expect(stored.localImagePath, photoFile.path);
          expect(await photoFile.exists(), isTrue);
        } finally {
          await db.close();
          await tempDir.delete(recursive: true);
        }
      },
    );

    test(
      'Pending confirmation pulih tanpa upload ulang walau file foto lokal sudah hilang (TTL masih aktif)',
      () async {
        final tempDir = await Directory.systemTemp.createTemp('leaf_f2c6a_2_');
        final db = AppDatabase.forTesting(
          databaseFactory: databaseFactoryFfi,
          databasePath: '${tempDir.path}/orphan_ok.db',
        );

        try {
          await db.insertScan(
            ScanRecordModel(
              id: 'scan_orphan_ok',
              userId: 'user-a',
              diseaseName: 'Early Blight',
              confidence: 0.90,
              localImagePath: '${tempDir.path}/deleted_photo.jpg',
              cloudImageUrl: null,
              scannedAt: DateTime.utc(2026, 12, 6, 11),
              isSynced: true,
            ),
          );

          await db.savePendingCloudinaryConfirm('user-a', 'scan_orphan_ok', {
            'public_id': 'leafittome/scans/user-a/scan_orphan_ok',
            'secure_url':
                'https://res.cloudinary.com/amoce42r/image/private/v1765000000/leafittome/scans/user-a/scan_orphan_ok.jpg',
            'version': 1765000000,
            'format': 'jpg',
            'signature': 'sig_ok',
            'resource_type': 'image',
          });

          final scanApi = _HardeningScanApi();
          final uploader = _HardeningUploader();
          final manager = SyncManager(
            localDb: db,
            apiSource: scanApi,
            syncApiSource: _HardeningSyncApi(),
            apiConfig: const ApiConfig(baseUrl: 'https://api.example.test/api'),
            signedCloudinaryUploader: uploader,
          );

          // User B must not touch User A's pending confirm
          final resB = await manager.syncPendingRecords('user-b');
          expect(resB.photoUploadedCount, 0);
          expect(scanApi.confirmCalls, 0);

          final resA = await manager.syncPendingRecords('user-a');
          expect(resA.photoUploadedCount, 1);
          expect(scanApi.confirmCalls, 1);
          expect(uploader.uploadCalls, 0);
          expect(
            await db.getPendingCloudinaryConfirm('user-a', 'scan_orphan_ok'),
            isNull,
          );

          final stored = (await db.getScansByUser('user-a'))
              .firstWhere((s) => s.id == 'scan_orphan_ok');
          expect(stored.cloudImageUrl, contains('/image/private/'));
        } finally {
          await db.close();
          await tempDir.delete(recursive: true);
        }
      },
    );

    test(
      'Confirm gagal 422 setelah TTL kedaluwarsa dan foto lokal hilang: pending confirm dipertahankan di app_meta untuk audit tanpa crash atau upload ulang',
      () async {
        final tempDir = await Directory.systemTemp.createTemp('leaf_f2c6a_3_');
        final db = AppDatabase.forTesting(
          databaseFactory: databaseFactoryFfi,
          databasePath: '${tempDir.path}/orphan_422.db',
        );

        try {
          await db.insertScan(
            ScanRecordModel(
              id: 'scan_orphan_422',
              userId: 'user-a',
              diseaseName: 'Late Blight',
              confidence: 0.88,
              localImagePath: '${tempDir.path}/missing_local.jpg',
              cloudImageUrl: null,
              scannedAt: DateTime.utc(2026, 12, 6, 11),
              isSynced: true,
            ),
          );

          await db.savePendingCloudinaryConfirm('user-a', 'scan_orphan_422', {
            'public_id': 'leafittome/scans/user-a/scan_orphan_422',
            'secure_url':
                'https://res.cloudinary.com/amoce42r/image/private/v1765000000/leafittome/scans/user-a/scan_orphan_422.jpg',
            'version': 1765000000,
            'format': 'jpg',
            'signature': 'sig_expired',
            'resource_type': 'image',
          });

          final scanApi = _HardeningScanApi()..failConfirmWith422 = true;
          final uploader = _HardeningUploader();
          final manager = SyncManager(
            localDb: db,
            apiSource: scanApi,
            syncApiSource: _HardeningSyncApi(),
            apiConfig: const ApiConfig(baseUrl: 'https://api.example.test/api'),
            signedCloudinaryUploader: uploader,
            initialBackoff: const Duration(milliseconds: 5),
            maxBackoff: const Duration(milliseconds: 10),
          );

          final res = await manager.syncPendingRecords('user-a');
          expect(res.photoUploadedCount, 0);
          expect(res.photoPendingCount, 1);
          expect(uploader.uploadCalls, 0);
          expect(
            res.errors.any((e) => e.contains('scan_orphan_422:photo')),
            isTrue,
          );

          // Pending confirmation MUST remain preserved in app_meta for audit
          final stillPending =
              await db.getPendingCloudinaryConfirm('user-a', 'scan_orphan_422');
          expect(stillPending, isNotNull);
          expect(
            stillPending?['public_id'],
            'leafittome/scans/user-a/scan_orphan_422',
          );
        } finally {
          await db.close();
          await tempDir.delete(recursive: true);
        }
      },
    );
  });
}
