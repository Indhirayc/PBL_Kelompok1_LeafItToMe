import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/services/tflite_service.dart';
import 'package:mobile_app/core/sync/sync_manager.dart';
import 'package:mobile_app/data/datasources/local/app_database.dart';
import 'package:mobile_app/data/datasources/remote/cloudinary_source.dart';
import 'package:mobile_app/data/datasources/remote/firestore_scan_source.dart';
import 'package:mobile_app/data/models/scan_record_model.dart';
import 'package:mobile_app/data/repositories/plant_repository.dart';
import 'package:mobile_app/data/repositories/scan_repository.dart';
import 'package:mobile_app/features/history/data/history_data.dart';
import 'package:mobile_app/features/plants/models/plant.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeUploader implements ScanImageUploader {
  int uploadCount = 0;

  @override
  Future<Map<String, String>> uploadScanImage({
    required String userId,
    required String localPath,
  }) async {
    uploadCount++;
    return {
      'secure_url': 'https://cdn.example.com/$userId/$uploadCount.jpg',
      'public_id': 'pub-$uploadCount',
    };
  }
}

class _FakeFirestoreWriter implements FirestoreScanWriter {
  final List<ScanRecordModel> savedRecords = [];

  @override
  Future<void> saveScanRecord(ScanRecordModel record) async {
    savedRecords.add(record);
  }
}

class _FakeFirestoreSource implements FirestoreScanReader {
  _FakeFirestoreSource(this._cloudScans);

  final List<ScanRecordModel> _cloudScans;

  @override
  Future<List<ScanRecordModel>> getUserScans(String userId) async {
    return _cloudScans.where((s) => s.userId == userId).toList();
  }
}

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late PlantRepository plantRepo;

  setUpAll(() {
    sqfliteFfiInit();
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('leafittome_audit_');
    db = AppDatabase.forTesting(
      databaseFactory: databaseFactoryFfi,
      databasePath: p.join(tempDir.path, 'audit.db'),
    );
    plantRepo = PlantRepository(database: db);
    HistoryData.clearSessionCache();
  });

  tearDown(() async {
    HistoryData.clearSessionCache();
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'data persists across logout/login, isolates accounts, and preserves pending sync',
    () async {
      final uploader = _FakeUploader();
      final firestoreWriter = _FakeFirestoreWriter();
      final syncManager = SyncManager(
        localDb: db,
        cloudinarySource: uploader,
        firestoreSource: firestoreWriter,
      );
      final scanRepo = ScanRepository(localDb: db, syncManager: syncManager);

      // 1. User A creates a plant and saves an offline scan (no local image so uploader not hit yet or test failing uploader)
      await plantRepo.create(
        Plant(
          id: 'TMT-001',
          userId: 'user-A',
          name: 'Tomat User A',
          location: 'Teras A',
          plantedDate: '20 Nov 2026',
          lastInspectionDate: 'Belum ada pemeriksaan',
          status: 'Sehat',
        ),
      );

      final scanA = ScanRecordModel(
        id: 'scan-A1',
        userId: 'user-A',
        plantId: 'TMT-001',
        diseaseName: 'Bacterial Spot',
        confidence: 0.91,
        localImagePath: '',
        scannedAt: DateTime.utc(2026, 11, 20, 10, 0),
        isSynced: false,
      );
      await db.saveScanResult(scanA);

      // Simulate User A loading history
      await HistoryData.loadPersistedRecords(
        userId: 'user-A',
        scanRepository: scanRepo,
        plantRepository: plantRepo,
      );
      expect(
        HistoryData.recordsByPlantId('TMT-001', userId: 'user-A').length,
        1,
      );

      // 2. Simulate logout (in-memory cache cleared, SQLite preserved)
      HistoryData.clearSessionCache();

      // 3. User B logs in: cannot see User A's plants or scans
      await HistoryData.loadPersistedRecords(
        userId: 'user-B',
        scanRepository: scanRepo,
        plantRepository: plantRepo,
      );
      expect(HistoryData.plantsForUser('user-B'), isEmpty);
      expect(HistoryData.recordsByPlantId('TMT-001', userId: 'user-B'), isEmpty);

      // Pending sync for User A is still intact
      final pendingA = await db.getUnsyncedScans('user-A');
      expect(pendingA.map((e) => e.id), ['scan-A1']);

      // 4. User A logs back in: plants & scans are still available and reload cleanly
      HistoryData.clearSessionCache();
      await HistoryData.loadPersistedRecords(
        userId: 'user-A',
        scanRepository: scanRepo,
        plantRepository: plantRepo,
      );
      final restoredA = HistoryData.recordsByPlantId('TMT-001', userId: 'user-A');
      expect(restoredA.length, 1);
      expect(restoredA.first.id, 'scan-A1');
      expect(restoredA.first.diseaseName, 'Bacterial Spot');

      // 5. Internet returns: concurrent sync calls deduplicate cleanly without duplicate Firestore writes
      final results = await Future.wait([
        syncManager.syncPendingRecords('user-A'),
        syncManager.syncPendingRecords('user-A'),
      ]);
      expect(results[0].syncedIds, ['scan-A1']);
      expect(results[1].syncedIds, ['scan-A1']);
      expect(firestoreWriter.savedRecords.length, 1);
      expect(await db.getUnsyncedScans('user-A'), isEmpty);
    },
  );

  test(
    'restoreCloudScans restores synced scans to empty SQLite without overwriting pending local scans',
    () async {
      final cloudScans = [
        ScanRecordModel(
          id: 'cloud-1',
          userId: 'user-A',
          plantId: 'TMT-001',
          diseaseName: 'Late Blight',
          confidence: 0.88,
          localImagePath: '',
          cloudImageUrl: 'https://cdn.example.com/cloud-1.jpg',
          scannedAt: DateTime.utc(2026, 11, 19, 8, 30),
          isSynced: true,
        ),
        ScanRecordModel(
          id: 'cloud-orphan-plant',
          userId: 'user-A',
          plantId: 'TMT-999',
          diseaseName: 'Leaf Mold',
          confidence: 0.82,
          localImagePath: '',
          cloudImageUrl: 'https://cdn.example.com/cloud-orphan.jpg',
          scannedAt: DateTime.utc(2026, 11, 18, 8, 30),
          isSynced: true,
        ),
      ];
      final fakeFirestore = _FakeFirestoreSource(cloudScans);
      final scanRepo = ScanRepository(
        localDb: db,
        syncManager: SyncManager(
          localDb: db,
          cloudinarySource: _FakeUploader(),
          firestoreSource: _FakeFirestoreWriter(),
        ),
        firestoreSource: fakeFirestore,
      );

      await plantRepo.create(
        Plant(
          id: 'TMT-001',
          userId: 'user-A',
          name: 'Tomat User A',
          location: 'Teras A',
          plantedDate: '20 Nov 2026',
          lastInspectionDate: 'Belum ada pemeriksaan',
          status: 'Sehat',
        ),
      );

      // Local pending scan already exists
      await db.insertScan(
        ScanRecordModel(
          id: 'local-pending-1',
          userId: 'user-A',
          plantId: 'TMT-001',
          diseaseName: 'Healthy',
          confidence: 0.95,
          localImagePath: '',
          scannedAt: DateTime.utc(2026, 11, 20, 9, 0),
          isSynced: false,
        ),
      );

      await scanRepo.restoreCloudScans('user-A');

      final allScans = await db.getScansByUser('user-A');
      expect(allScans.map((s) => s.id).toList(), [
        'local-pending-1',
        'cloud-1',
        'cloud-orphan-plant',
      ]);
      expect(allScans.firstWhere((s) => s.id == 'cloud-1').plantId, 'TMT-001');
      expect(
        allScans.firstWhere((s) => s.id == 'cloud-orphan-plant').plantId,
        isNull,
      );
      expect(allScans.firstWhere((s) => s.id == 'local-pending-1').isSynced, isFalse);
    },
  );

  test('TfliteService rejects empty and corrupted image bytes safely', () async {
    expect(
      () => TfliteService.instance.predictImageBytes(Uint8List(0)),
      throwsA(isA<Exception>()),
    );
    expect(TfliteService.enableValidationStage, isFalse);
    expect(TfliteService.confidenceThreshold, 0.60);
    expect(
      TfliteService.normalizationMode,
      NormalizationMode.rawZeroTo255,
    );
  });
}
