import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/auth/auth_session_storage.dart';
import 'package:mobile_app/core/network/api_client.dart';
import 'package:mobile_app/core/network/api_config.dart';
import 'package:mobile_app/core/sync/sync_manager.dart';
import 'package:mobile_app/data/datasources/local/app_database.dart';
import 'package:mobile_app/data/datasources/remote/auth_api_source.dart';
import 'package:mobile_app/data/datasources/remote/cloudinary_source.dart';
import 'package:mobile_app/data/datasources/remote/scan_api_source.dart';
import 'package:mobile_app/data/datasources/remote/sync_api_source.dart';
import 'package:mobile_app/data/models/scan_record_model.dart';
import 'package:mobile_app/data/repositories/user_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  final liveBaseUrl =
      const String.fromEnvironment('LEAFITTOME_LIVE_API_URL').isNotEmpty
      ? const String.fromEnvironment('LEAFITTOME_LIVE_API_URL')
      : (Platform.environment['LEAFITTOME_LIVE_API_URL'] ?? '');

  test('Stage F2C.3 Tahap D: Flutter SyncManager live signature -> Cloudinary upload -> confirm -> no re-upload', () async {
    if (liveBaseUrl.trim().isEmpty) {
      return;
    }

    HttpOverrides.global = null;
    FlutterSecureStorage.setMockInitialValues({});

    final sourceJpg = File('assets/images/bacterial_spot.jpg');
    expect(await sourceJpg.exists(), isTrue);

    final tempDir = await Directory.systemTemp.createTemp('leafittome_f2c3_flutter_');
    final localPhoto = File('${tempDir.path}/scan_bacterial_spot.jpg');
    await sourceJpg.copy(localPhoto.path);

    final db = AppDatabase.forTesting(
      databaseFactory: databaseFactoryFfi,
      databasePath: '${tempDir.path}/f2c3_live.db',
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
        'f2c3.flutter.$suffix@example.com',
        'Password123!',
        'Flutter F2C3 Live',
      );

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
        signedCloudinaryUploader: CloudinarySource(),
      );

      final scanId = 'scn-f2c3-fl-$suffix';
      await db.saveScanResult(
        ScanRecordModel(
          id: scanId,
          userId: user.uid,
          diseaseName: 'Bacterial Spot',
          confidence: 0.93,
          localImagePath: localPhoto.path,
          scannedAt: DateTime.utc(2026, 12, 6, 15, 0, 0),
        ),
      );

      // 1. Sync pertama: push scan -> request signature -> upload Cloudinary -> confirm PHP
      final res1 = await syncManager.syncPendingRecords(user.uid);
      expect(res1.hasFailures, isFalse);
      expect(res1.syncedIds, contains(scanId));
      expect(res1.photoUploadedCount, 1);

      // 2. URL Cloudinary tersimpan di SQLite & foto lokal tetap tersedia
      final savedScans = await db.getScansByUser(user.uid);
      expect(savedScans, hasLength(1));
      final syncedScan = savedScans.single;
      expect(syncedScan.isSynced, isTrue);
      expect(
        syncedScan.cloudImageUrl,
        startsWith('https://res.cloudinary.com/amoce42r/image/upload/'),
      );
      expect(await localPhoto.exists(), isTrue);

      // 3. Sinkronisasi ulang: tidak boleh mengunggah ulang foto yang sudah di Cloudinary
      final res2 = await syncManager.syncPendingRecords(user.uid);
      expect(res2.hasFailures, isFalse);
      expect(res2.photoUploadedCount, 0);

      final scansAfterSecondSync = await db.getScansByUser(user.uid);
      expect(scansAfterSecondSync.single.cloudImageUrl, syncedScan.cloudImageUrl);
    } finally {
      await db.close();
      await tempDir.delete(recursive: true);
    }
  });
}
