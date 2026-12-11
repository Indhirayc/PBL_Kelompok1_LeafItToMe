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
import 'package:mobile_app/data/repositories/plant_repository.dart';
import 'package:mobile_app/features/plants/models/plant.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeSyncApiSource implements SyncApiSource {
  int pushCalls = 0;
  int failNextPushes = 0;
  final List<Map<String, dynamic>> pushedPlants = [];
  final List<Map<String, dynamic>> pushedScans = [];

  List<Map<String, dynamic>> pullPlants = [];
  List<Map<String, dynamic>> pullScans = [];
  String? conflictPlantName;

  @override
  Future<SyncPushResult> pushBatch({
    required List<Map<String, dynamic>> plants,
    required List<Map<String, dynamic>> scans,
  }) async {
    pushCalls++;
    if (failNextPushes > 0) {
      failNextPushes--;
      throw const NetworkException('Temporary network error');
    }

    pushedPlants.addAll(plants);
    pushedScans.addAll(scans);

    return SyncPushResult(
      plants: plants.map((p) {
        final id = (p['id_tanaman'] ?? '') as String;
        if (conflictPlantName != null && id == 'TMT-CONFLICT') {
          return SyncPushItemResult(
            id: id,
            status: 'conflict_server_wins',
            record: {
              'id_tanaman': id,
              'nama_tanaman': conflictPlantName,
              'lokasi': 'Server Garden',
              'tanggal_tanam': '2026-12-01',
              'status': 'Sehat',
              'created_at': '2026-12-01 00:00:00',
              'updated_at': '2099-01-01 00:00:00',
              'deleted_at': null,
            },
          );
        }
        return SyncPushItemResult(id: id, status: 'synced', record: p);
      }).toList(),
      scans: scans
          .map(
            (s) => SyncPushItemResult(
              id: (s['id_riwayat'] ?? '') as String,
              status: 'synced',
              record: s,
            ),
          )
          .toList(),
      serverTime: '2026-12-06T14:00:00Z',
    );
  }

  @override
  Future<SyncPullResult> pullChanges({
    String? plantCursor,
    String? scanCursor,
    int limit = 50,
  }) async {
    return SyncPullResult(
      plants: pullPlants,
      scans: pullScans,
      nextPlantCursor: '2026-12-06 14:00:00|TMT-PULL-1',
      nextScanCursor: '2026-12-06 14:00:00|scn-pull-1',
      hasMore: false,
      serverTime: '2026-12-06T14:00:00Z',
    );
  }
}

class _FakeScanApiSource implements ScanApiSource {
  int uploadCount = 0;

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
  Future<CloudinaryUploadSignature> requestImageUploadSignature(String scanId) =>
      throw UnimplementedError();

  @override
  Future<CloudinaryConfirmResult> confirmImageUpload(
    String scanId,
    CloudinaryUploadResult uploadResult,
  ) => throw UnimplementedError();

  @override
  Future<String?> uploadScanImage(String scanId, String localPath) async {
    uploadCount++;
    return '/api/scans/$scanId/image';
  }
}

void main() {
  sqfliteFfiInit();

  test(
    'Two-way sync: queue, retry backoff, pull, crash recovery, account isolation, photo sync, dan conflict',
    () async {
      final tempDir = await Directory.systemTemp.createTemp('leafittome_3c_');
      final photoFile = File('${tempDir.path}/leaf.png');
      await photoFile.writeAsBytes(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
        ),
      );

      final db = AppDatabase.forTesting(
        databaseFactory: databaseFactoryFfi,
        databasePath: '${tempDir.path}/sync_test.db',
      );

      try {
        final plantRepo = PlantRepository(database: db);
        final syncApi = _FakeSyncApiSource()
          ..failNextPushes = 2
          ..conflictPlantName = 'Server Authoritative Name';
        final scanApi = _FakeScanApiSource();
        final syncManager = SyncManager(
          localDb: db,
          apiSource: scanApi,
          syncApiSource: syncApi,
          apiConfig: const ApiConfig(baseUrl: 'https://api.example.test/api'),
          initialBackoff: const Duration(milliseconds: 5),
          maxBackoff: const Duration(milliseconds: 20),
        );

        // User A creates plant + conflict plant + scan
        await plantRepo.create(
          const Plant(
            id: 'TMT-A1',
            userId: 'user-a',
            name: 'Tomat A',
            location: 'Pot 1',
            plantedDate: '2026-12-01',
            lastInspectionDate: 'Belum ada pemeriksaan',
            status: 'Sehat',
          ),
        );
        await plantRepo.create(
          const Plant(
            id: 'TMT-CONFLICT',
            userId: 'user-a',
            name: 'Local Stale Name',
            location: 'Pot 2',
            plantedDate: '2026-12-01',
            lastInspectionDate: 'Belum ada pemeriksaan',
            status: 'Sehat',
          ),
        );
        await db.saveScanResult(
          ScanRecordModel(
            id: 'scn-a1',
            userId: 'user-a',
            plantId: 'TMT-A1',
            diseaseName: 'Healthy',
            confidence: 0.99,
            localImagePath: photoFile.path,
            scannedAt: DateTime.utc(2026, 12, 6, 10),
          ),
        );

        // Simulasikan aplikasi tertutup sebelum sync: hapus sync_queue untuk scn-crash-recov, sisakan scan pending
        await db.insertScan(
          ScanRecordModel(
            id: 'scn-crash-recov',
            userId: 'user-a',
            plantId: 'TMT-A1',
            diseaseName: 'Late Blight',
            confidence: 0.88,
            localImagePath: '',
            scannedAt: DateTime.utc(2026, 12, 6, 11),
            isSynced: false,
          ),
        );

        // User B syncs first -> MUST NOT push User A's queue!
        final resultB = await syncManager.syncPendingRecords('user-b');
        expect(resultB.syncedCount, 0);
        expect(syncApi.pushedPlants, isEmpty);
        expect(syncApi.pushedScans, isEmpty);

        // Pull setup for User A (1 new plant + 1 tombstone)
        syncApi.pullPlants = [
          {
            'id_tanaman': 'TMT-PULL-1',
            'nama_tanaman': 'Tomat Dari Server',
            'lokasi': 'Kebun Server',
            'tanggal_tanam': '2026-12-05',
            'status': 'Sehat',
            'created_at': '2026-12-05 00:00:00',
            'updated_at': '2026-12-06 14:00:00',
            'deleted_at': null,
          },
        ];

        // User A syncs: fails twice (NetworkException), succeeds on 3rd try via exponential backoff!
        final resultA = await syncManager.syncPendingRecords('user-a');
        expect(syncApi.pushCalls, 3);
        expect(resultA.hasFailures, isFalse);
        expect(resultA.syncedIds, containsAll(['TMT-A1', 'TMT-CONFLICT', 'scn-a1', 'scn-crash-recov']));
        expect(resultA.pulledCount, 1);

        // Conflict resolution updated local plant to server authoritative name
        final conflictPlant = await plantRepo.getById('TMT-CONFLICT', userId: 'user-a');
        expect(conflictPlant?.name, 'Server Authoritative Name');

        // Pulled plant saved locally
        final pulledPlant = await plantRepo.getById('TMT-PULL-1', userId: 'user-a');
        expect(pulledPlant?.name, 'Tomat Dari Server');

        // Photo uploaded once AND local photo still exists
        expect(scanApi.uploadCount, 1);
        expect(await photoFile.exists(), isTrue);

        // Re-running sync does NOT re-upload already synced photo or duplicate records
        await syncManager.syncPendingRecords('user-a');
        expect(scanApi.uploadCount, 1);
      } finally {
        await db.close();
        await tempDir.delete(recursive: true);
      }
    },
  );
}
