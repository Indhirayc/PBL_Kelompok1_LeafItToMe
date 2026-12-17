import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/network/api_config.dart';
import 'package:mobile_app/core/providers/database_providers.dart';
import 'package:mobile_app/core/providers/network_providers.dart';
import 'package:mobile_app/core/sync/sync_manager.dart';
import 'package:mobile_app/core/sync/sync_providers.dart';
import 'package:mobile_app/data/datasources/local/app_database.dart';
import 'package:mobile_app/data/datasources/remote/cloudinary_source.dart';
import 'package:mobile_app/data/datasources/remote/firestore_scan_source.dart';
import 'package:mobile_app/data/models/scan_record_model.dart';
import 'package:mobile_app/data/repositories/plant_repository.dart';
import 'package:mobile_app/features/plants/models/plant.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tempDirectory;
  late AppDatabase appDatabase;
  late PlantRepository plantRepository;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    tempDirectory = await Directory.systemTemp.createTemp('leafittome_sync_');
    appDatabase = AppDatabase.forTesting(
      databaseFactory: databaseFactoryFfi,
      databasePath: path.join(tempDirectory.path, 'test.db'),
    );
    plantRepository = PlantRepository(database: appDatabase);
  });

  tearDown(() async {
    await appDatabase.close();
    await tempDirectory.delete(recursive: true);
  });

  test('keeps failed scans pending and reports only confirmed syncs', () async {
    const plant = Plant(
      id: 'sync-plant',
      name: 'Tomato',
      location: 'Garden',
      plantedDate: '2026-10-01',
      lastInspectionDate: 'Belum ada pemeriksaan',
      status: 'Sehat',
      userId: 'user-1',
    );
    await plantRepository.create(plant);

    final scans = [
      _makeScan('scan-success', '/local/success.jpg'),
      _makeScan('scan-firestore-failure', ''),
      _makeScan('scan-upload-failure', '/local/missing.jpg'),
    ];
    for (final scan in scans) {
      await appDatabase.saveScanResult(scan);
    }

    final firestore = _FakeFirestoreWriter(failIds: {'scan-firestore-failure'});
    final uploader = _FakeImageUploader(failPaths: {'/local/missing.jpg'});
    final manager = SyncManager(
      localDb: appDatabase,
      firestoreSource: firestore,
      cloudinarySource: uploader,
    );

    final result = await manager.syncPendingRecords('user-1');

    expect(result.syncedIds, ['scan-success']);
    expect(
      result.failedIds,
      unorderedEquals(['scan-firestore-failure', 'scan-upload-failure']),
    );
    expect(result.errors, hasLength(2));
    expect(firestore.saved.map((scan) => scan.id), ['scan-success']);
    expect(
      uploader.uploadedPaths,
      unorderedEquals(['/local/success.jpg', '/local/missing.jpg']),
    );
    expect(
      (await appDatabase.getUnsyncedScans('user-1')).map((scan) => scan.id),
      unorderedEquals(['scan-firestore-failure', 'scan-upload-failure']),
    );
    final pendingQueue = await appDatabase.syncQueueDao.getPending();
    expect(
      pendingQueue.where((row) => row['entity_type'] == 'scan'),
      hasLength(2),
    );
  });

  test(
    'fails gracefully without calling unsigned Cloudinary upload when API_BASE_URL is unconfigured',
    () async {
      const plant = Plant(
        id: 'sync-plant',
        name: 'Tomato',
        location: 'Garden',
        plantedDate: '2026-10-01',
        lastInspectionDate: 'Belum ada pemeriksaan',
        status: 'Sehat',
        userId: 'user-1',
      );
      await plantRepository.create(plant);

      await appDatabase.saveScanResult(
        _makeScan('scan-unconfigured', '/local/leaf.jpg'),
      );

      final manager = SyncManager(
        localDb: appDatabase,
        apiConfig: const ApiConfig(baseUrl: ''),
      );

      final result = await manager.syncPendingRecords('user-1');

      expect(result.syncedIds, isEmpty);
      expect(result.failedIds, ['scan-unconfigured']);
      expect(result.errors, hasLength(1));
      expect(result.errors.first, contains('API_BASE_URL'));
      expect(result.errors.first, isNot(contains('Unsigned Cloudinary upload')));

      final stillPending = await appDatabase.getUnsyncedScans('user-1');
      expect(stillPending.map((scan) => scan.id), ['scan-unconfigured']);
    },
  );

  test(
    'scanRepositoryProvider injects configured syncManagerProvider instead of bare SyncManager()',
    () async {
      const plant = Plant(
        id: 'sync-plant-prov',
        name: 'Tomato',
        location: 'Garden',
        plantedDate: '2026-10-01',
        lastInspectionDate: 'Belum ada pemeriksaan',
        status: 'Sehat',
        userId: 'user-1',
      );
      await plantRepository.create(plant);
      await appDatabase.saveScanResult(
        _makeScan('scan-prov-1', '').copyWith(plantId: 'sync-plant-prov'),
      );

      final fakeSyncManager = SyncManager(
        localDb: appDatabase,
        apiConfig: const ApiConfig(
          baseUrl: 'https://mat-psi-assessed-via.trycloudflare.com/api',
        ),
        firestoreSource: _FakeFirestoreWriter(),
      );

      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(appDatabase),
          syncManagerProvider.overrideWithValue(fakeSyncManager),
          apiConfigProvider.overrideWithValue(
            const ApiConfig(
              baseUrl: 'https://mat-psi-assessed-via.trycloudflare.com/api',
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      // Verify scanRepositoryProvider delegates to syncManagerProvider rather than bare SyncManager().
      final repo = container.read(scanRepositoryProvider);
      final result = await repo.triggerSync('user-1');
      expect(result.syncedIds, ['scan-prov-1']);
      expect(result.failedIds, isEmpty);
    },
  );
}

ScanRecordModel _makeScan(String id, String localPath) => ScanRecordModel(
  id: id,
  userId: 'user-1',
  plantId: 'sync-plant',
  diseaseName: 'Late Blight',
  confidence: 0.9,
  localImagePath: localPath,
  scannedAt: DateTime.utc(2026, 11, 17),
);

class _FakeImageUploader implements ScanImageUploader {
  _FakeImageUploader({this.failPaths = const {}});

  final Set<String> failPaths;
  final List<String> uploadedPaths = [];

  @override
  Future<Map<String, String>> uploadScanImage({
    required String userId,
    required String localPath,
  }) async {
    uploadedPaths.add(localPath);
    if (failPaths.contains(localPath)) {
      throw StateError('Image upload failed');
    }
    return {'secure_url': 'https://example.com/${path.basename(localPath)}'};
  }
}

class _FakeFirestoreWriter implements FirestoreScanWriter {
  _FakeFirestoreWriter({this.failIds = const {}});

  final Set<String> failIds;
  final List<ScanRecordModel> saved = [];

  @override
  Future<void> saveScanRecord(ScanRecordModel record) async {
    if (failIds.contains(record.id)) {
      throw StateError('Firestore write failed');
    }
    saved.add(record);
  }
}
