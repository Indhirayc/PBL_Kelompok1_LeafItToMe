import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/auth/auth_session_storage.dart';
import 'package:mobile_app/core/network/api_config.dart';
import 'package:mobile_app/core/providers/database_providers.dart';
import 'package:mobile_app/core/providers/network_providers.dart';
import 'package:mobile_app/core/sync/sync_manager.dart';
import 'package:mobile_app/core/sync/sync_providers.dart';
import 'package:mobile_app/data/datasources/local/app_database.dart';
import 'package:mobile_app/data/datasources/remote/auth_api_source.dart';
import 'package:mobile_app/data/datasources/remote/sync_api_source.dart';
import 'package:mobile_app/data/models/scan_record_model.dart';
import 'package:mobile_app/data/models/user_model.dart';
import 'package:mobile_app/data/repositories/user_repository.dart';
import 'package:mobile_app/features/history/data/history_data.dart';
import 'package:mobile_app/features/plants/providers/plant_provider.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _InMemorySecureStore implements SecureKeyValueStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

class _FakeAuthApi implements AuthApiSource {
  _FakeAuthApi(this.usersByEmail);

  final Map<String, UserModel> usersByEmail;
  String activeEmail = 'indhira@example.com';

  @override
  Future<AuthApiResult> login({
    required String email,
    required String password,
  }) async {
    activeEmail = email;
    final user = usersByEmail[email]!;
    return AuthApiResult(
      user: user,
      accessToken: 'tok_${user.uid}'.padRight(64, 'x'),
      expiresAt: DateTime.now().toUtc().add(const Duration(days: 7)),
    );
  }

  @override
  Future<AuthApiResult> register({
    required String nama,
    required String email,
    required String password,
  }) => throw UnimplementedError();

  @override
  Future<void> logout(String accessToken) async {}

  @override
  Future<UserModel> me(String accessToken) async => usersByEmail[activeEmail]!;

  @override
  Future<UserModel> getProfile(String accessToken) async =>
      usersByEmail[activeEmail]!;

  @override
  Future<UserModel> updateProfile(
    String accessToken, {
    required String nama,
    required String email,
    String? noTelepon,
    String? fotoProfil,
  }) async => usersByEmail[activeEmail]!;

  @override
  Future<void> changePassword(
    String accessToken, {
    required String currentPassword,
    required String newPassword,
  }) async {}
}

class _FakeSyncApi implements SyncApiSource {
  _FakeSyncApi({
    required this.currentUserIdGetter,
    required this.serverPlantsByUser,
    required this.serverScansByUser,
  });

  final String Function() currentUserIdGetter;
  final Map<String, List<Map<String, dynamic>>> serverPlantsByUser;
  final Map<String, List<Map<String, dynamic>>> serverScansByUser;
  int pullCalls = 0;

  @override
  Future<SyncPullResult> pullChanges({
    String? plantCursor,
    String? scanCursor,
    int limit = 50,
  }) async {
    pullCalls++;
    final uid = currentUserIdGetter();
    final plants = plantCursor == null
        ? (serverPlantsByUser[uid] ?? const [])
        : const <Map<String, dynamic>>[];
    final scans = scanCursor == null
        ? (serverScansByUser[uid] ?? const [])
        : const <Map<String, dynamic>>[];
    return SyncPullResult(
      plants: plants,
      scans: scans,
      nextPlantCursor: plants.isNotEmpty
          ? '2026-12-06 14:51:43|${plants.last['id_tanaman']}'
          : plantCursor,
      nextScanCursor: scans.isNotEmpty
          ? '2026-12-06 14:51:43|${scans.last['id_riwayat']}'
          : scanCursor,
      hasMore: false,
      serverTime: '2026-12-06T15:00:00Z',
    );
  }

  @override
  Future<SyncPushResult> pushBatch({
    List<Map<String, dynamic>> plants = const [],
    List<Map<String, dynamic>> scans = const [],
  }) async {
    return const SyncPushResult(
      plants: [],
      scans: [],
      serverTime: '2026-12-06T15:00:00Z',
    );
  }
}

class _OnlineConnectivity implements Connectivity {
  @override
  Future<List<ConnectivityResult>> checkConnectivity() async => [
    ConnectivityResult.wifi,
  ];

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      const Stream.empty();
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  const apiConfig = ApiConfig(baseUrl: 'https://api.example.test/api');

  test(
    'Fresh install restores profile, Cloudinary photo, plants, and scan history after login without duplication or cross-user leakage',
    () async {
      final tempDir = Directory.systemTemp.createTempSync('leafittome_reinstall_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      final db = AppDatabase.forTesting(
        databaseFactory: databaseFactoryFfi,
        databasePath: path.join(tempDir.path, 'fresh_install.db'),
      );
      addTearDown(db.close);
      HistoryData.clearSessionCache();

      const uidIndhira = 'usr_759a14502f647702620779caed8c09fd';
      const uidNewUser = 'usr_new_empty_001';
      const profileUrl =
          'https://res.cloudinary.com/amoce42r/image/upload/v1/leafittome/profiles/$uidIndhira/avatar_1.jpg';
      const scanCloudUrl =
          'https://res.cloudinary.com/amoce42r/image/private/v1796566499/leafittome/scans/$uidIndhira/DET-1_abc.jpg';

      final usersByEmail = {
        'indhira@example.com': UserModel(
          uid: uidIndhira,
          namaLengkap: 'Indhira',
          email: 'indhira@example.com',
          fotoProfil: profileUrl,
          createdAt: DateTime.utc(2026, 12, 6),
          updatedAt: DateTime.utc(2026, 12, 6),
        ),
        'baru@example.com': UserModel(
          uid: uidNewUser,
          namaLengkap: 'Pengguna Baru',
          email: 'baru@example.com',
          fotoProfil: '',
          createdAt: DateTime.utc(2026, 12, 6),
          updatedAt: DateTime.utc(2026, 12, 6),
        ),
      };

      final authApi = _FakeAuthApi(usersByEmail);
      final userRepo = UserRepository(
        authApiSource: authApi,
        sessionStorage: AuthSessionStorage(store: _InMemorySecureStore()),
        apiConfig: apiConfig,
      );

      final syncApi = _FakeSyncApi(
        currentUserIdGetter: () => userRepo.currentUserId ?? 'user-local',
        serverPlantsByUser: {
          uidIndhira: [
            {
              'id_tanaman': 'TMT-002',
              'id_pengguna': uidIndhira,
              'nama_tanaman': 'Tomat',
              'lokasi': 'Depan rumah',
              'tanggal_tanam': '2026-12-06',
              'status': 'Sehat',
              'last_inspection_at': '2026-12-06 14:49:50',
              'catatan': null,
              'image_path': null,
              'status_sinkronisasi': 'synced',
              'created_at': '2026-12-06 14:13:32',
              'updated_at': '2026-12-06 14:51:43',
              'deleted_at': null,
            },
          ],
          uidNewUser: const [],
        },
        serverScansByUser: {
          uidIndhira: [
            {
              'id_riwayat': 'DET-1',
              'id_pengguna': uidIndhira,
              'id_tanaman': 'TMT-002',
              'nama_penyakit': 'Bercak Bakteri',
              'tingkat_kepercayaan': 0.92,
              'tanggal_pemeriksaan': '2026-12-06 14:49:50',
              'catatan': 'Pulihkan dari server',
              'cloud_image_url': scanCloudUrl,
              'status_sinkronisasi': 'synced',
              'created_at': '2026-12-06 14:49:50',
              'updated_at': '2026-12-06 14:51:43',
              'deleted_at': null,
            },
          ],
          uidNewUser: const [],
        },
      );

      final syncManager = SyncManager(
        localDb: db,
        syncApiSource: syncApi,
        apiConfig: apiConfig,
      );

      final container = ProviderContainer(
        overrides: [
          apiConfigProvider.overrideWithValue(apiConfig),
          databaseProvider.overrideWithValue(db),
          userRepositoryProvider.overrideWithValue(userRepo),
          syncManagerProvider.overrideWithValue(syncManager),
          connectivityProvider.overrideWithValue(_OnlineConnectivity()),
        ],
      );
      addTearDown(container.dispose);

      // Aktifkan autoSyncCoordinatorProvider sebagaimana di MyApp.build()
      container.listen(autoSyncCoordinatorProvider, (_, _) {});
      final firstSyncDone = Completer<void>();
      container.listen(syncRevisionProvider, (_, next) {
        if (next >= 1 && !firstSyncDone.isCompleted) {
          firstSyncDone.complete();
        }
      });

      // 1 & 2. Login pada instalasi baru (SQLite kosong)
      await userRepo.login('indhira@example.com', 'Password123');
      await firstSyncDone.future.timeout(const Duration(seconds: 5));

      // 3. Profil dan foto profil Cloudinary pulih
      expect(userRepo.currentSession?.user.namaLengkap, 'Indhira');
      expect(userRepo.currentSession?.user.fotoProfil, profileUrl);

      // 4. Histori deteksi pulih ke SQLite dan HistoryData dengan cloudImageUrl utuh
      final localScans = await db.getScansByUser(uidIndhira);
      expect(localScans.length, 1);
      expect(localScans.first.id, 'DET-1');
      expect(localScans.first.cloudImageUrl, scanCloudUrl);
      expect(localScans.first.isSynced, isTrue);

      final historyRecords = HistoryData.recordsByPlantId(
        'TMT-002',
        userId: uidIndhira,
      );
      expect(historyRecords.length, 1);
      expect(historyRecords.first.cloudImageUrl, scanCloudUrl);

      // 5. Data tanaman pulih via plantProvider secara otomatis
      final plants = await container.read(plantProvider.future);
      expect(plants.length, 1);
      expect(plants.first.id, 'TMT-002');
      expect(plants.first.name, 'Tomat');

      // 6. Sinkronisasi berulang tidak menduplikasi data
      await syncManager.syncPendingRecords(uidIndhira);
      await HistoryData.loadPersistedRecords(
        userId: uidIndhira,
        scanRepository: container.read(scanRepositoryProvider),
        plantRepository: container.read(plantRepositoryProvider),
      );
      expect((await db.getScansByUser(uidIndhira)).length, 1);
      expect(
        (await container
                .read(plantRepositoryProvider)
                .getAll(userId: uidIndhira))
            .length,
        1,
      );

      // 9. Data lokal pending tidak tertimpa saat restore/pull berjalan
      await db.insertScan(
        ScanRecordModel(
          id: 'DET-LOCAL-PENDING',
          userId: uidIndhira,
          plantId: 'TMT-002',
          diseaseName: 'Sehat',
          confidence: 0.99,
          scannedAt: DateTime.utc(2026, 12, 6, 16),
          localImagePath: '/tmp/local_pending.jpg',
          isSynced: false,
        ),
      );
      await container.read(scanRepositoryProvider).restoreCloudScans(uidIndhira);
      final scansWithPending = await db.getScansByUser(uidIndhira);
      expect(scansWithPending.map((s) => s.id), contains('DET-LOCAL-PENDING'));

      // 7 & 8. Isolasi antar-user & pengguna baru tanpa data server
      await userRepo.logout();
      HistoryData.clearSessionCache();
      await userRepo.login('baru@example.com', 'Password123');
      // Tunggu syncManager menyelesaikan sync pengguna baru (0 pulled/pushed)
      await syncManager.syncPendingRecords(uidNewUser);

      expect(await db.getScansByUser(uidNewUser), isEmpty);
      expect(await container.read(plantProvider.future), isEmpty);
      final newUserSummary = await db.getSyncSummary(uidNewUser);
      expect(newUserSummary?['pulled_count'], 0);
      expect(newUserSummary?['pushed_count'], 0);
    },
  );
}
