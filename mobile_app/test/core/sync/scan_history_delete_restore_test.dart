import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/network/api_config.dart';
import 'package:mobile_app/core/providers/database_providers.dart';
import 'package:mobile_app/core/sync/sync_manager.dart';
import 'package:mobile_app/data/datasources/local/app_database.dart';
import 'package:mobile_app/data/datasources/remote/cloudinary_source.dart';
import 'package:mobile_app/data/datasources/remote/scan_api_source.dart';
import 'package:mobile_app/data/datasources/remote/sync_api_source.dart';
import 'package:mobile_app/data/models/scan_record_model.dart';
import 'package:mobile_app/data/repositories/scan_repository.dart';
import 'package:mobile_app/features/history/data/history_data.dart';
import 'package:mobile_app/features/history/views/history_detail_page.dart';
import 'package:mobile_app/features/plants/views/history_detail_page.dart'
    as plants_history_detail;
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _InMemoryServerSyncApi implements SyncApiSource {
  bool offline = false;
  final Map<String, Map<String, dynamic>> serverScans = {};
  final List<String> pushedDeleteIds = [];

  @override
  Future<SyncPushResult> pushBatch({
    List<Map<String, dynamic>> plants = const [],
    List<Map<String, dynamic>> scans = const [],
  }) async {
    if (offline) throw const SocketException('Offline');
    final scanResults = <SyncPushItemResult>[];
    for (final s in scans) {
      final id = (s['id_riwayat'] ?? s['id'] ?? '') as String;
      final op = (s['operation'] ?? 'upsert') as String;
      if (op == 'delete') {
        pushedDeleteIds.add(id);
        final existing = serverScans[id];
        if (existing != null) {
          existing['deleted_at'] =
              s['deleted_at'] ?? '2026-12-07T00:00:00Z';
          existing['updated_at'] =
              s['updated_at'] ?? '2026-12-07T00:00:00Z';
        }
        scanResults.add(
          SyncPushItemResult(id: id, status: 'synced', record: existing),
        );
      } else {
        final stored = <String, dynamic>{
          'id_riwayat': id,
          'id_pengguna': s['user_id'] ?? 'usr_a',
          'id_tanaman': s['plant_id'],
          'disease_label': s['disease_label'] ?? 'Sehat',
          'nama_penyakit': s['disease_label'] ?? 'Sehat',
          'confidence_score': s['confidence'] ?? 0.9,
          'tanggal_pemeriksaan': s['scanned_at'] ?? '2026-12-06T12:00:00Z',
          'catatan': s['notes'],
          'cloud_image_url':
              s['cloud_image_url'] ??
              'https://res.cloudinary.com/demo/image/upload/v1/$id.jpg',
          'created_at': s['created_at'] ?? '2026-12-06T12:00:00Z',
          'updated_at': s['updated_at'] ?? '2026-12-06T12:00:00Z',
          'deleted_at': null,
        };
        serverScans[id] = stored;
        scanResults.add(
          SyncPushItemResult(id: id, status: 'synced', record: stored),
        );
      }
    }
    return SyncPushResult(
      plants: const [],
      scans: scanResults,
      serverTime: '2026-12-07T00:00:00Z',
    );
  }

  @override
  Future<SyncPullResult> pullChanges({
    String? plantCursor,
    String? scanCursor,
    int limit = 50,
  }) async {
    if (offline) throw const SocketException('Offline');
    final parts = scanCursor?.split('|') ?? const <String>[];
    final cursorTs = parts.isNotEmpty ? parts[0] : null;
    final cursorId = parts.length > 1 ? parts[1] : null;
    final matching = serverScans.values.where((row) {
      if (cursorTs == null || cursorTs.isEmpty) return true;
      final updatedAt = (row['updated_at'] as String?) ?? '';
      final id = (row['id_riwayat'] as String?) ?? '';
      final cmp = updatedAt.compareTo(cursorTs);
      if (cmp > 0) return true;
      if (cmp == 0 && cursorId != null && cursorId.isNotEmpty) {
        return id.compareTo(cursorId) > 0;
      }
      return false;
    }).toList()
      ..sort((a, b) {
        final tsCmp = ((a['updated_at'] as String?) ?? '').compareTo(
          (b['updated_at'] as String?) ?? '',
        );
        if (tsCmp != 0) return tsCmp;
        return ((a['id_riwayat'] as String?) ?? '').compareTo(
          (b['id_riwayat'] as String?) ?? '',
        );
      });

    final hasMore = matching.length > limit;
    final page = hasMore ? matching.sublist(0, limit) : matching;
    final nextScanCursor = page.isNotEmpty
        ? '${page.last['updated_at']}|${page.last['id_riwayat']}'
        : scanCursor;

    return SyncPullResult(
      plants: const [],
      scans: page,
      nextPlantCursor: plantCursor,
      nextScanCursor: nextScanCursor,
      hasMore: hasMore,
      serverTime: '2026-12-07T00:00:00Z',
    );
  }
}

class _NoopScanApiSource implements ScanApiSource {
  @override
  Future<void> deleteScan(String scanId) async {}
  @override
  Future<Uint8List> fetchScanImageBytes(String scanId) async => Uint8List(0);
  @override
  Future<ScanImageUrlResult> getScanImageUrl(String scanId) =>
      throw UnimplementedError();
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
  Future<String?> uploadScanImage(String scanId, String localPath) async =>
      null;
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;
  late AppDatabase db;
  late _InMemoryServerSyncApi syncApi;
  late SyncManager syncManager;
  late ScanRepository scanRepo;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('leaf_scan_del_restore_');
    db = AppDatabase.forTesting(
      databaseFactory: databaseFactoryFfi,
      databasePath: path.join(tempDir.path, 'test.db'),
    );
    syncApi = _InMemoryServerSyncApi();
    syncManager = SyncManager(
      localDb: db,
      apiSource: _NoopScanApiSource(),
      syncApiSource: syncApi,
      apiConfig: const ApiConfig(baseUrl: 'http://127.0.0.1:8000/api'),
    );
    scanRepo = ScanRepository(localDb: db, syncManager: syncManager);
  });

  tearDown(() async {
    await db.close();
    HistoryData.clearSessionCache();
    try {
      tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  test(
    '1 & 2 & 4 & 6. Local delete -> offline scan -> logout -> re-login restores old synced server scan, keeps offline scan, and never duplicates',
    () async {
      // Seed Account A with 1 old synced scan on server and local SQLite.
      syncApi.serverScans['scn_old_1'] = {
        'id_riwayat': 'scn_old_1',
        'id_pengguna': 'usr_a',
        'id_tanaman': null,
        'disease_label': 'Bercak Bakteri',
        'nama_penyakit': 'Bercak Bakteri',
        'confidence_score': 0.91,
        'tanggal_pemeriksaan': '2026-12-01T08:00:00Z',
        'catatan': 'Scan lama',
        'cloud_image_url':
            'https://res.cloudinary.com/demo/image/upload/v1/scn_old_1.jpg',
        'created_at': '2026-12-01T08:00:00Z',
        'updated_at': '2026-12-01T08:00:00Z',
        'deleted_at': null,
      };

      // Initial online sync pulls scn_old_1 and advances sync_scan_cursor:usr_a.
      await scanRepo.restoreCloudScans('usr_a');
      var scans = await scanRepo.getUserHistory('usr_a');
      expect(scans.map((s) => s.id), ['scn_old_1']);

      // User deletes old scan locally (NOT permanently on server).
      await scanRepo.deleteScanLocally('scn_old_1', userId: 'usr_a');
      expect(syncApi.pushedDeleteIds, isEmpty);
      expect(await scanRepo.getUserHistory('usr_a'), isEmpty);

      // Even if a mid-session sync happens before logout, local delete stays hidden locally.
      await syncManager.syncPendingRecords('usr_a');
      expect(await scanRepo.getUserHistory('usr_a'), isEmpty);
      expect(syncApi.serverScans['scn_old_1']?['deleted_at'], isNull);

      // User goes offline and performs a new scan (pending).
      syncApi.offline = true;
      final offlineScan = ScanRecordModel(
        id: 'scn_offline_1',
        userId: 'usr_a',
        diseaseName: 'Sehat',
        confidence: 0.95,
        localImagePath: '/tmp/offline.jpg',
        scannedAt: DateTime.utc(2026, 12, 6, 15, 0),
        isSynced: false,
      );
      await db.insertScan(offlineScan);

      scans = await scanRepo.getUserHistory('usr_a');
      expect(scans.map((s) => s.id), ['scn_offline_1']);

      // User logs out (resets scan cursor if local resync flag was set), then logs back in online.
      await db.resetScanCursorIfResyncNeeded('usr_a');
      HistoryData.clearSessionCache();
      syncApi.offline = false;

      // Re-login triggers restoreCloudScans -> pulls scn_old_1 AND pushes scn_offline_1.
      await scanRepo.restoreCloudScans('usr_a');
      scans = await scanRepo.getUserHistory('usr_a');
      expect(
        scans.map((s) => s.id).toSet(),
        {'scn_old_1', 'scn_offline_1'},
      );

      // Re-running restoreCloudScans / re-login again causes zero duplication.
      await scanRepo.restoreCloudScans('usr_a');
      scans = await scanRepo.getUserHistory('usr_a');
      expect(scans.length, 2);
    },
  );

  test(
    '3. Permanent delete removes from device AND server consistently across re-login',
    () async {
      syncApi.serverScans['scn_perm_1'] = {
        'id_riwayat': 'scn_perm_1',
        'id_pengguna': 'usr_a',
        'id_tanaman': null,
        'disease_label': 'Hawar Daun',
        'nama_penyakit': 'Hawar Daun',
        'confidence_score': 0.88,
        'tanggal_pemeriksaan': '2026-12-01T09:00:00Z',
        'cloud_image_url':
            'https://res.cloudinary.com/demo/image/upload/v1/scn_perm_1.jpg',
        'created_at': '2026-12-01T09:00:00Z',
        'updated_at': '2026-12-01T09:00:00Z',
        'deleted_at': null,
      };

      await scanRepo.restoreCloudScans('usr_a');
      expect((await scanRepo.getUserHistory('usr_a')).length, 1);

      // Permanent delete while offline queues delete; once online it soft-deletes on server.
      syncApi.offline = true;
      await scanRepo.deleteScanPermanently('scn_perm_1', userId: 'usr_a');
      expect(await scanRepo.getUserHistory('usr_a'), isEmpty);

      // Re-login online pushes the permanent delete and keeps it deleted.
      syncApi.offline = false;
      await scanRepo.restoreCloudScans('usr_a');
      expect(syncApi.pushedDeleteIds, contains('scn_perm_1'));
      expect(syncApi.serverScans['scn_perm_1']?['deleted_at'], isNotNull);
      expect(await scanRepo.getUserHistory('usr_a'), isEmpty);
    },
  );

  test(
    '5. Pull synchronization never overwrites or deletes pending local offline scan',
    () async {
      final pendingOffline = ScanRecordModel(
        id: 'scn_pending_1',
        userId: 'usr_a',
        diseaseName: 'Jamur Daun',
        confidence: 0.87,
        localImagePath: '/tmp/local_leaf.jpg',
        notes: 'Catatan offline terbaru',
        scannedAt: DateTime.utc(2026, 12, 6, 18, 0),
        isSynced: false,
      );
      await db.insertScan(pendingOffline);

      // Server sends an older/same-id record without deleting local pending changes.
      await db.applyPulledScan({
        'id_riwayat': 'scn_pending_1',
        'id_pengguna': 'usr_a',
        'disease_label': 'Sehat',
        'confidence_score': 0.50,
        'tanggal_pemeriksaan': '2026-12-06T17:00:00Z',
        'catatan': 'Lama',
        'updated_at': '2026-12-06T17:00:00Z',
        'deleted_at': null,
      }, 'usr_a');

      final scans = await db.getScansByUser('usr_a');
      expect(scans.length, 1);
      expect(scans.first.diseaseName, 'Jamur Daun');
      expect(scans.first.notes, 'Catatan offline terbaru');
      expect(scans.first.localImagePath, '/tmp/local_leaf.jpg');
      expect(scans.first.isSynced, isFalse);

      // Account B isolation: Account B scans are strictly separate.
      await db.applyPulledScan({
        'id_riwayat': 'scn_user_b',
        'id_pengguna': 'usr_b',
        'disease_label': 'Sehat',
        'confidence_score': 0.99,
        'tanggal_pemeriksaan': '2026-12-06T18:00:00Z',
        'updated_at': '2026-12-06T18:00:00Z',
        'deleted_at': null,
      }, 'usr_b');

      expect((await db.getScansByUser('usr_a')).map((s) => s.id), ['scn_pending_1']);
      expect((await db.getScansByUser('usr_b')).map((s) => s.id), ['scn_user_b']);
    },
  );

  testWidgets(
    'UI HistoryDetailPage membedakan Hapus Lokal dan Hapus Permanen',
    (tester) async {
      await tester.runAsync(() async {
        await db.insertScan(
          ScanRecordModel(
            id: 'scn_ui_1',
            userId: 'usr_a',
            diseaseName: 'Sehat',
            confidence: 0.95,
            localImagePath: '',
            scannedAt: DateTime.utc(2026, 12, 6, 10, 0),
            isSynced: true,
          ),
        );
      });

      final record = HistoryRecord(
        id: 'scn_ui_1',
        plantId: '',
        diseaseName: 'Sehat',
        latinName: '',
        date: DateTime.utc(2026, 12, 6, 10, 0),
        accuracy: 95,
        isHealthy: true,
        note: '',
        isSynced: true,
        userId: 'usr_a',
      );
      HistoryData.records.add(record);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            scanRepositoryProvider.overrideWithValue(scanRepo),
          ],
          child: MaterialApp(home: HistoryDetailPage(record: record)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('deleteScanHistoryButton')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('deleteLocalOnlyButton')), findsOneWidget);
      expect(find.byKey(const Key('deletePermanentButton')), findsOneWidget);

      await tester.tap(find.byKey(const Key('deleteLocalOnlyButton')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pumpAndSettle();

      expect(syncApi.pushedDeleteIds, isEmpty);
      final remaining = await tester.runAsync(() => db.getScansByUser('usr_a'));
      expect(remaining, isEmpty);
    },
  );

  test(
    '6. Full resync mengambil seluruh histori aktif meski lebih dari 1 halaman pagination',
    () async {
      // Seed 55 scans on server (> default page limit 50) so pull must paginate across 2 pages.
      for (var i = 1; i <= 55; i++) {
        final id = 'scn_page_${i.toString().padLeft(2, '0')}';
        syncApi.serverScans[id] = {
          'id_riwayat': id,
          'id_pengguna': 'usr_a',
          'id_tanaman': null,
          'disease_label': 'Sehat',
          'nama_penyakit': 'Sehat',
          'confidence_score': 0.9,
          'tanggal_pemeriksaan': '2026-12-01T08:00:00Z',
          'created_at': '2026-12-01T08:00:00Z',
          'updated_at': '2026-12-01T08:00:00Z',
          'deleted_at': null,
        };
      }

      await scanRepo.restoreCloudScans('usr_a');
      final scans = await scanRepo.getUserHistory('usr_a');
      expect(scans.length, 55);
    },
  );

  testWidgets(
    'UI plants/views/HistoryDetailPage (dipakai AppRouter) menampilkan tombol Hapus Riwayat Scan dan membedakan Lokal vs Permanen',
    (tester) async {
      await tester.runAsync(() async {
        await db.insertScan(
          ScanRecordModel(
            id: 'scn_router_1',
            userId: 'usr_a',
            diseaseName: 'Bercak Bakteri',
            confidence: 0.92,
            localImagePath: '',
            scannedAt: DateTime.utc(2026, 12, 6, 11, 0),
            isSynced: true,
          ),
        );
      });

      final routerRecord = plants_history_detail.HistoryRecord(
        scanId: 'scn_router_1',
        plantId: '',
        plantName: 'Tomat Kebun',
        disease: 'Bercak Bakteri',
        date: '6 Des 2026',
        accuracy: '92%',
        userId: 'usr_a',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            scanRepositoryProvider.overrideWithValue(scanRepo),
          ],
          child: MaterialApp(
            home: plants_history_detail.HistoryDetailPage(record: routerRecord),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.drag(find.byType(ListView), const Offset(0, -500));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('deleteScanHistoryButton')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('deleteLocalOnlyButton')), findsOneWidget);
      expect(find.byKey(const Key('deletePermanentButton')), findsOneWidget);

      await tester.tap(find.byKey(const Key('deletePermanentButton')));
      for (var i = 0; i < 40 && syncApi.pushedDeleteIds.isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 25));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
      }
      await tester.pumpAndSettle();

      expect(syncApi.pushedDeleteIds, contains('scn_router_1'));
      final remaining = await tester.runAsync(() => db.getScansByUser('usr_a'));
      expect(remaining, isEmpty);
    },
  );

  test(
    '7. Pull gagal di tengah pagination tetap mempertahankan flag resync dan berhasil pulih saat retry',
    () async {
      for (var i = 1; i <= 55; i++) {
        final id = 'scn_retry_${i.toString().padLeft(2, '0')}';
        syncApi.serverScans[id] = {
          'id_riwayat': id,
          'id_pengguna': 'usr_a',
          'id_tanaman': null,
          'disease_label': 'Sehat',
          'nama_penyakit': 'Sehat',
          'confidence_score': 0.9,
          'tanggal_pemeriksaan': '2026-12-01T08:00:00Z',
          'created_at': '2026-12-01T08:00:00Z',
          'updated_at': '2026-12-01T08:00:00Z',
          'deleted_at': null,
        };
      }

      // First pull fails midway (offline after page 1 or before pull).
      await db.insertScan(
        ScanRecordModel(
          id: 'scn_retry_01',
          userId: 'usr_a',
          diseaseName: 'Sehat',
          confidence: 0.9,
          localImagePath: '',
          scannedAt: DateTime.utc(2026, 12, 1, 8),
          isSynced: true,
        ),
      );
      await scanRepo.deleteScanLocally('scn_retry_01', userId: 'usr_a');
      expect(
        await db.getMetaValue('scan_resync_on_login:usr_a'),
        '1',
      );

      syncApi.offline = true;
      final firstOk = await scanRepo.restoreCloudScansWithResult('usr_a');
      expect(firstOk, isFalse);
      // Flag must NOT be cleared before pull finishes all pages.
      expect(
        await db.getMetaValue('scan_resync_on_login:usr_a'),
        '1',
      );

      // Retry online -> all 55 scans pulled and flag cleared.
      syncApi.offline = false;
      final secondOk = await scanRepo.restoreCloudScansWithResult('usr_a');
      expect(secondOk, isTrue);
      expect(await db.getMetaValue('scan_resync_on_login:usr_a'), isNull);
      expect((await scanRepo.getUserHistory('usr_a')).length, 55);
    },
  );
}
