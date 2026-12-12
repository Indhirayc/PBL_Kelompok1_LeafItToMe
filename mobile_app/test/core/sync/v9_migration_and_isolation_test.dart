import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/database/database_schema.dart';
import 'package:mobile_app/core/network/api_config.dart';
import 'package:mobile_app/core/sync/sync_manager.dart';
import 'package:mobile_app/data/datasources/local/app_database.dart';
import 'package:mobile_app/data/datasources/remote/sync_api_source.dart';
import 'package:mobile_app/data/models/scan_record_model.dart';
import 'package:mobile_app/data/repositories/plant_repository.dart';
import 'package:mobile_app/features/plants/models/plant.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _RecordingSyncApi implements SyncApiSource {
  final List<Map<String, dynamic>> pushedPlants = [];
  final List<Map<String, dynamic>> pushedScans = [];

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
      serverTime: '2026-12-06T14:30:00Z',
    );
  }

  @override
  Future<SyncPushResult> pushBatch({
    required List<Map<String, dynamic>> plants,
    required List<Map<String, dynamic>> scans,
  }) async {
    pushedPlants.addAll(plants);
    pushedScans.addAll(scans);
    return SyncPushResult(
      plants: plants
          .map(
            (p) => SyncPushItemResult(
              id: (p['id_tanaman'] ?? '') as String,
              status: 'synced',
              record: p,
            ),
          )
          .toList(),
      scans: scans
          .map(
            (s) => SyncPushItemResult(
              id: (s['id_riwayat'] ?? '') as String,
              status: 'synced',
              record: s,
            ),
          )
          .toList(),
      serverTime: '2026-12-06T14:30:00Z',
    );
  }
}

void main() {
  sqfliteFfiInit();

  test('SQLite migrates safely from v8 to v9 preserving data and backfilling sync_queue.user_id', () async {
    expect(kLeafItToMeDatabaseVersion, 9);

    final tempDir = await Directory.systemTemp.createTemp('leafittome_v8_v9_');
    final dbPath = '${tempDir.path}/v8_to_v9.db';

    try {
      // Create synthetic v8 database
      final v8 = await databaseFactoryFfi.openDatabase(
        dbPath,
        options: OpenDatabaseOptions(
          version: 8,
          onCreate: (db, version) async {
            await db.execute('''
              CREATE TABLE plants (
                id TEXT PRIMARY KEY,
                user_id TEXT NOT NULL DEFAULT 'user-local',
                name TEXT NOT NULL,
                location TEXT NOT NULL,
                planted_at TEXT NOT NULL,
                last_inspection_at TEXT,
                status TEXT NOT NULL,
                note TEXT,
                image_path TEXT,
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL,
                deleted_at TEXT
              )
            ''');
            await db.execute('''
              CREATE TABLE scans (
                id TEXT PRIMARY KEY,
                user_id TEXT NOT NULL,
                plant_id TEXT,
                disease_label TEXT NOT NULL,
                confidence REAL NOT NULL,
                local_image_path TEXT NOT NULL,
                cloud_image_url TEXT,
                notes TEXT,
                scanned_at TEXT NOT NULL,
                sync_status TEXT NOT NULL DEFAULT 'pending'
              )
            ''');
            await db.execute('''
              CREATE TABLE sync_queue (
                id TEXT PRIMARY KEY,
                entity_type TEXT NOT NULL,
                entity_id TEXT NOT NULL,
                operation TEXT NOT NULL,
                payload TEXT NOT NULL,
                created_at TEXT NOT NULL,
                attempts INTEGER NOT NULL DEFAULT 0,
                last_error TEXT,
                UNIQUE (entity_type, entity_id, operation)
              )
            ''');
            await db.execute('''
              CREATE TABLE app_meta (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL,
                updated_at TEXT NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE guides (
                id TEXT PRIMARY KEY,
                title TEXT NOT NULL,
                description TEXT,
                content TEXT NOT NULL,
                category TEXT,
                video_url TEXT,
                updated_at TEXT NOT NULL
              )
            ''');
            await db.insert('plants', {
              'id': 'TMT-V8-1',
              'user_id': 'user-a',
              'name': 'Tomat v8',
              'location': 'Pot 8',
              'planted_at': '2026-11-01T00:00:00Z',
              'status': 'Sehat',
              'created_at': '2026-11-01T00:00:00Z',
              'updated_at': '2026-11-01T00:00:00Z',
            });
            await db.insert('scans', {
              'id': 'scn-v8-1',
              'user_id': 'user-a',
              'plant_id': 'TMT-V8-1',
              'disease_label': 'Healthy',
              'confidence': 0.95,
              'local_image_path': '',
              'scanned_at': '2026-11-02T00:00:00Z',
              'sync_status': 'pending',
            });
            await db.insert('sync_queue', {
              'id': 'scan:scn-v8-1:upsert',
              'entity_type': 'scan',
              'entity_id': 'scn-v8-1',
              'operation': 'upsert',
              'payload': jsonEncode({'id': 'scn-v8-1', 'user_id': 'user-a'}),
              'created_at': '2026-11-02T00:00:00Z',
              'attempts': 0,
            });
          },
        ),
      );
      await v8.close();

      // Open with AppDatabase v9
      final appDb = AppDatabase.forTesting(
        databaseFactory: databaseFactoryFfi,
        databasePath: dbPath,
      );
      final rawDb = await appDb.database;

      final plantCols = (await rawDb.rawQuery('PRAGMA table_info(plants)'))
          .map((r) => r['name'])
          .toSet();
      expect(plantCols, contains('sync_status'));

      final scanCols = (await rawDb.rawQuery('PRAGMA table_info(scans)'))
          .map((r) => r['name'])
          .toSet();
      expect(scanCols, containsAll(['created_at', 'updated_at', 'deleted_at']));

      final queueCols = (await rawDb.rawQuery('PRAGMA table_info(sync_queue)'))
          .map((r) => r['name'])
          .toSet();
      expect(queueCols, contains('user_id'));

      // Verify existing data & backfilled user_id
      final queueA = await appDb.getPendingQueueForUser('user-a');
      expect(queueA, hasLength(1));
      expect(queueA.single['user_id'], 'user-a');

      final scans = await rawDb.query('scans', where: 'id = ?', whereArgs: ['scn-v8-1']);
      expect(scans.single['created_at'], '2026-11-02T00:00:00Z');

      await appDb.close();
    } finally {
      await tempDir.delete(recursive: true);
    }
  });

  test('Legacy queue without user_id or with corrupt JSON is quarantined without deletion and can be claimed safely', () async {
    final tempDir = await Directory.systemTemp.createTemp('leafittome_quarantine_');
    final dbPath = '${tempDir.path}/v8_legacy_quarantine.db';

    try {
      final v8 = await databaseFactoryFfi.openDatabase(
        dbPath,
        options: OpenDatabaseOptions(
          version: 8,
          onCreate: (db, version) async {
            await db.execute('''
              CREATE TABLE plants (
                id TEXT PRIMARY KEY,
                user_id TEXT NOT NULL DEFAULT 'user-local',
                name TEXT NOT NULL,
                location TEXT NOT NULL,
                planted_at TEXT NOT NULL,
                last_inspection_at TEXT,
                status TEXT NOT NULL,
                note TEXT,
                image_path TEXT,
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL,
                deleted_at TEXT
              )
            ''');
            await db.execute('''
              CREATE TABLE scans (
                id TEXT PRIMARY KEY,
                user_id TEXT NOT NULL,
                plant_id TEXT,
                disease_label TEXT NOT NULL,
                confidence REAL NOT NULL,
                local_image_path TEXT NOT NULL,
                cloud_image_url TEXT,
                notes TEXT,
                scanned_at TEXT NOT NULL,
                sync_status TEXT NOT NULL DEFAULT 'pending'
              )
            ''');
            await db.execute('''
              CREATE TABLE sync_queue (
                id TEXT PRIMARY KEY,
                entity_type TEXT NOT NULL,
                entity_id TEXT NOT NULL,
                operation TEXT NOT NULL,
                payload TEXT NOT NULL,
                created_at TEXT NOT NULL,
                attempts INTEGER NOT NULL DEFAULT 0,
                last_error TEXT,
                UNIQUE (entity_type, entity_id, operation)
              )
            ''');
            await db.execute('''
              CREATE TABLE app_meta (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL,
                updated_at TEXT NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE guides (
                id TEXT PRIMARY KEY,
                title TEXT NOT NULL,
                description TEXT,
                content TEXT NOT NULL,
                category TEXT,
                video_url TEXT,
                updated_at TEXT NOT NULL
              )
            ''');
            // Legacy row without payload.user_id
            await db.insert('sync_queue', {
              'id': 'plant:TMT-LEGACY:upsert',
              'entity_type': 'plant',
              'entity_id': 'TMT-LEGACY',
              'operation': 'upsert',
              'payload': jsonEncode({'id_tanaman': 'TMT-LEGACY', 'nama_tanaman': 'Tomat Lama'}),
              'created_at': '2026-10-01T00:00:00Z',
              'attempts': 0,
            });
            // Legacy row with corrupt JSON
            await db.insert('sync_queue', {
              'id': 'scan:CORRUPT-LEGACY:upsert',
              'entity_type': 'scan',
              'entity_id': 'CORRUPT-LEGACY',
              'operation': 'upsert',
              'payload': '{BAD_JSON',
              'created_at': '2026-10-01T00:00:00Z',
              'attempts': 0,
            });
          },
        ),
      );
      await v8.close();

      final appDb = AppDatabase.forTesting(
        databaseFactory: databaseFactoryFfi,
        databasePath: dbPath,
      );

      // Both unidentifiable rows must be quarantined (not deleted, not assigned to user-local or user-a)
      final quarantined = await appDb.getQuarantinedQueue();
      expect(quarantined, hasLength(2));
      expect(await appDb.getPendingQueueForUser('user-local'), isEmpty);
      expect(await appDb.getPendingQueueForUser('user-a'), isEmpty);

      // Claiming valid legacy plant for verified owner moves it to user-a safely
      final claimed = await appDb.claimQuarantinedQueueItem(
        'plant:TMT-LEGACY:upsert',
        'user-a',
      );
      expect(claimed, 1);
      expect(await appDb.getPendingQueueForUser('user-a'), hasLength(1));
      // Corrupt JSON cannot be claimed and remains safely quarantined
      expect(
        await appDb.claimQuarantinedQueueItem('scan:CORRUPT-LEGACY:upsert', 'user-a'),
        0,
      );
      expect(await appDb.getQuarantinedQueue(), hasLength(1));

      await appDb.close();
    } finally {
      await tempDir.delete(recursive: true);
    }
  });

  test('Multi-account isolation: Account A queue never leaks to Account B, corrupt/mismatched payload blocked, Account A recovers on re-login', () async {
    final tempDir = await Directory.systemTemp.createTemp('leafittome_iso_');
    final db = AppDatabase.forTesting(
      databaseFactory: databaseFactoryFfi,
      databasePath: '${tempDir.path}/isolation.db',
    );

    try {
      final plantRepo = PlantRepository(database: db);
      final syncApi = _RecordingSyncApi();
      final syncManager = SyncManager(
        localDb: db,
        syncApiSource: syncApi,
        apiConfig: const ApiConfig(baseUrl: 'https://api.example.test/api'),
      );

      // 1. Account A creates plant & scan offline
      await plantRepo.create(
        const Plant(
          id: 'TMT-A-OFF',
          userId: 'user-a',
          name: 'Tomat Offline A',
          location: 'Kebun A',
          plantedDate: '2026-12-01',
          lastInspectionDate: 'Belum ada pemeriksaan',
          status: 'Sehat',
        ),
      );
      await db.saveScanResult(
        ScanRecordModel(
          id: 'scn-a-off',
          userId: 'user-a',
          plantId: 'TMT-A-OFF',
          diseaseName: 'Healthy',
          confidence: 0.96,
          localImagePath: '',
          scannedAt: DateTime.utc(2026, 12, 6, 10),
        ),
      );

      // Inject a corrupt payload & a mismatched user_id row under user-b to verify defense-in-depth
      final rawDb = await db.database;
      await rawDb.insert('sync_queue', {
        'id': 'plant:corrupt:upsert',
        'user_id': 'user-b',
        'entity_type': 'plant',
        'entity_id': 'corrupt',
        'operation': 'upsert',
        'payload': '{NOT_VALID_JSON',
        'created_at': DateTime.now().toUtc().toIso8601String(),
        'attempts': 0,
      });
      await rawDb.insert('sync_queue', {
        'id': 'plant:mismatch:upsert',
        'user_id': 'user-b',
        'entity_type': 'plant',
        'entity_id': 'mismatch',
        'operation': 'upsert',
        'payload': jsonEncode({'id_tanaman': 'mismatch', 'user_id': 'user-a'}),
        'created_at': DateTime.now().toUtc().toIso8601String(),
        'attempts': 0,
      });

      // 2. Account B logs in and syncs -> Account A's queue is NOT sent, corrupt/mismatched items fail safely
      final resB = await syncManager.syncPendingRecords('user-b');
      expect(syncApi.pushedPlants, isEmpty);
      expect(syncApi.pushedScans, isEmpty);
      expect(resB.failedIds, containsAll(['corrupt', 'mismatch']));

      // 3. Account A logs back in -> Account A's pending items are still intact and sync cleanly!
      final queueA = await db.getPendingQueueForUser('user-a');
      expect(queueA, hasLength(2));

      final resA = await syncManager.syncPendingRecords('user-a');
      expect(resA.hasFailures, isFalse);
      expect(resA.syncedIds, containsAll(['TMT-A-OFF', 'scn-a-off']));
      expect(syncApi.pushedPlants.single['id_tanaman'], 'TMT-A-OFF');
      expect(syncApi.pushedScans.single['id_riwayat'], 'scn-a-off');
    } finally {
      await db.close();
      await tempDir.delete(recursive: true);
    }
  });
}
