import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/auth/auth_session_storage.dart';
import 'package:mobile_app/core/network/api_client.dart';
import 'package:mobile_app/core/network/api_config.dart';
import 'package:mobile_app/core/sync/sync_manager.dart';
import 'package:mobile_app/data/datasources/local/app_database.dart';
import 'package:mobile_app/data/datasources/remote/auth_api_source.dart';
import 'package:mobile_app/data/datasources/remote/scan_api_source.dart';
import 'package:mobile_app/data/datasources/remote/sync_api_source.dart';
import 'package:mobile_app/data/models/scan_record_model.dart';
import 'package:mobile_app/data/repositories/plant_repository.dart';
import 'package:mobile_app/data/repositories/user_repository.dart';
import 'package:mobile_app/features/plants/models/plant.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  final liveBaseUrl =
      const String.fromEnvironment('LEAFITTOME_LIVE_API_URL').isNotEmpty
      ? const String.fromEnvironment('LEAFITTOME_LIVE_API_URL')
      : (Platform.environment['LEAFITTOME_LIVE_API_URL'] ?? '');

  test('Flutter Two-Way Sync E2E against Live PHP + MySQL', () async {
    if (liveBaseUrl.trim().isEmpty) {
      return;
    }

    HttpOverrides.global = null;
    FlutterSecureStorage.setMockInitialValues({});

    final tempDir = await Directory.systemTemp.createTemp('leafittome_3c_e2e_');
    final photoFile = File('${tempDir.path}/e2e_leaf.png');
    await photoFile.writeAsBytes(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      ),
    );

    final db = AppDatabase.forTesting(
      databaseFactory: databaseFactoryFfi,
      databasePath: '${tempDir.path}/e2e_sync.db',
    );

    try {
      final apiConfig = ApiConfig(baseUrl: liveBaseUrl);
      final dio = createApiClient(config: apiConfig);
      final sessionStorage = AuthSessionStorage(
        store: FlutterSecureKeyValueStore(),
      );
      final userRepo = UserRepository(
        authApiSource: AuthApiSourceImpl(dio, apiConfig: apiConfig),
        sessionStorage: sessionStorage,
        apiConfig: apiConfig,
      );

      final suffix = DateTime.now().microsecondsSinceEpoch;
      final user = await userRepo.register(
        'sync.e2e.$suffix@example.com',
        'Password123!',
        'Sync E2E User',
      );

      final plantRepo = PlantRepository(database: db);
      final syncManager = SyncManager(
        localDb: db,
        apiSource: ScanApiSourceImpl(
          dio,
          apiConfig: apiConfig,
          sessionStorage: sessionStorage,
        ),
        syncApiSource: SyncApiSourceImpl(
          dio,
          apiConfig: apiConfig,
          sessionStorage: sessionStorage,
        ),
        apiConfig: apiConfig,
      );

      final plantId = 'TMT-SYNC-E2E-$suffix';
      final scanId = 'scn-sync-e2e-$suffix';

      await plantRepo.create(
        Plant(
          id: plantId,
          userId: user.uid,
          name: 'Tomat Sync E2E',
          location: 'Lahan Timur',
          plantedDate: '2026-12-01',
          lastInspectionDate: 'Belum ada pemeriksaan',
          status: 'Sehat',
        ),
      );
      await db.saveScanResult(
        ScanRecordModel(
          id: scanId,
          userId: user.uid,
          plantId: plantId,
          diseaseName: 'Healthy',
          confidence: 0.97,
          localImagePath: photoFile.path,
          scannedAt: DateTime.utc(2026, 12, 6, 14, 0, 0),
        ),
      );

      final syncResult = await syncManager.syncPendingRecords(user.uid);
      expect(syncResult.hasFailures, isFalse);
      expect(syncResult.syncedIds, containsAll([plantId, scanId]));

      // Foto lokal tetap tersedia & cloud_image_url terisi
      expect(await photoFile.exists(), isTrue);
      final scans = await db.getScansByUser(user.uid);
      expect(scans.single.isSynced, isTrue);
      expect(scans.single.cloudImageUrl, '/api/scans/$scanId/image');
    } finally {
      await db.close();
      await tempDir.delete(recursive: true);
    }
  });
}
