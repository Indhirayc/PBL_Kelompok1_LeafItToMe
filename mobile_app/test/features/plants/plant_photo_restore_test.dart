import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/cache/cached_network_image_view.dart';
import 'package:mobile_app/core/network/api_config.dart';
import 'package:mobile_app/core/providers/database_providers.dart';
import 'package:mobile_app/core/sync/sync_manager.dart';
import 'package:mobile_app/data/datasources/local/app_database.dart';
import 'package:mobile_app/data/datasources/remote/plant_api_source.dart';
import 'package:mobile_app/data/datasources/remote/sync_api_source.dart';
import 'package:mobile_app/data/repositories/plant_repository.dart';
import 'package:mobile_app/features/dashboard/presentation/pages/dashboard_page.dart';
import 'package:mobile_app/features/plants/models/plant.dart';
import 'package:mobile_app/features/plants/widgets/plant_card.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakePlantPhotoApi implements PlantApiSource, PlantPhotoApiSource {
  String? uploadedPlantId;
  String? uploadedFilePath;
  static const String cloudUrl =
      'https://res.cloudinary.com/amoce42r/image/upload/v1/leafittome/plants/usr_1/plant_abc.jpg';

  @override
  Future<String?> uploadPlantPhoto(String plantId, String filePath) async {
    uploadedPlantId = plantId;
    uploadedFilePath = filePath;
    return cloudUrl;
  }

  @override
  Future<Plant> createPlant(Plant plant) async => plant;

  @override
  Future<void> deletePlant(String plantId) async {}

  @override
  Future<Plant> getPlantById(String plantId) async => throw UnimplementedError();

  @override
  Future<List<Plant>> getPlants() async => const [];

  @override
  Future<Plant> updatePlant(Plant plant) async => plant;
}

class _FakeSyncApi implements SyncApiSource {
  _FakeSyncApi(this.serverPlants);

  final List<Map<String, dynamic>> serverPlants;

  @override
  Future<SyncPullResult> pullChanges({
    String? plantCursor,
    String? scanCursor,
    int limit = 50,
  }) async {
    final plants = plantCursor == null ? serverPlants : const <Map<String, dynamic>>[];
    return SyncPullResult(
      plants: plants,
      scans: const [],
      nextPlantCursor: plants.isNotEmpty
          ? '2026-12-06 15:00:00|${plants.last['id_tanaman']}'
          : plantCursor,
      nextScanCursor: scanCursor,
      hasMore: false,
      serverTime: '2026-12-06T15:00:00Z',
    );
  }

  @override
  Future<SyncPushResult> pushBatch({
    List<Map<String, dynamic>> plants = const [],
    List<Map<String, dynamic>> scans = const [],
  }) async {
    return SyncPushResult(
      plants: [
        for (final p in plants)
          SyncPushItemResult(
            id: p['id_tanaman'] as String,
            status: 'synced',
          ),
      ],
      scans: const [],
      serverTime: '2026-12-06T15:00:00Z',
    );
  }
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test('Sync uploads local plant photo to Cloudinary URL and persists across reopen/pull',
      () async {
    final tempDir = Directory.systemTemp.createTempSync('leafittome_plant_photo_');
    addTearDown(() => tempDir.deleteSync(recursive: true));

    final localPhoto = File('${tempDir.path}/plant.jpg');
    localPhoto.writeAsBytesSync(const [0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]);

    final db = AppDatabase.forTesting(
      databaseFactory: databaseFactoryFfi,
      databasePath: path.join(tempDir.path, 'plant_photo.db'),
    );
    addTearDown(db.close);

    final plantRepo = PlantRepository(database: db);
    await plantRepo.create(
      Plant(
        id: 'TMT-010',
        userId: 'usr_1',
        name: 'Tomat Ceri',
        location: 'Halaman',
        plantedDate: '6 Des 2026',
        lastInspectionDate: 'Belum ada pemeriksaan',
        status: 'Sehat',
        imagePath: localPhoto.path,
      ),
    );

    final plantPhotoApi = _FakePlantPhotoApi();
    final syncManager = SyncManager(
      localDb: db,
      plantApiSource: plantPhotoApi,
      syncApiSource: _FakeSyncApi(const []),
      apiConfig: const ApiConfig(baseUrl: 'https://api.example.test/api'),
    );

    final res = await syncManager.syncPendingRecords('usr_1');
    expect(res.photoUploadedCount, 1);
    expect(plantPhotoApi.uploadedPlantId, 'TMT-010');

    final updated = await plantRepo.getById('TMT-010', userId: 'usr_1');
    expect(updated?.imagePath, _FakePlantPhotoApi.cloudUrl);

    // Simulasi reinstall: DB baru menarik tanaman dengan URL Cloudinary dari server
    final freshDb = AppDatabase.forTesting(
      databaseFactory: databaseFactoryFfi,
      databasePath: path.join(tempDir.path, 'reinstalled.db'),
    );
    addTearDown(freshDb.close);

    final freshSync = SyncManager(
      localDb: freshDb,
      plantApiSource: plantPhotoApi,
      syncApiSource: _FakeSyncApi([
        {
          'id_tanaman': 'TMT-010',
          'id_pengguna': 'usr_1',
          'nama_tanaman': 'Tomat Ceri',
          'lokasi': 'Halaman',
          'tanggal_tanam': '2026-12-06',
          'status': 'Sehat',
          'image_path': _FakePlantPhotoApi.cloudUrl,
          'status_sinkronisasi': 'synced',
          'created_at': '2026-12-06 15:00:00',
          'updated_at': '2026-12-06 15:00:00',
          'deleted_at': null,
        },
      ]),
      apiConfig: const ApiConfig(baseUrl: 'https://api.example.test/api'),
    );

    await freshSync.syncPendingRecords('usr_1');
    final restored = await PlantRepository(database: freshDb)
        .getById('TMT-010', userId: 'usr_1');
    expect(restored?.imagePath, _FakePlantPhotoApi.cloudUrl);
  });

  testWidgets('PlantCard merender URL jaringan dan fallback aman jika tanpa foto atau cache hilang',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              PlantCard(
                onTapDetail: () {},
                plant: const Plant(
                  id: 'TMT-URL',
                  userId: 'usr_1',
                  name: 'Tomat URL',
                  location: 'Kebun',
                  plantedDate: '6 Des 2026',
                  lastInspectionDate: 'Belum ada pemeriksaan',
                  status: 'Sehat',
                  imagePath:
                      'https://res.cloudinary.com/amoce42r/image/upload/v1/leafittome/plants/usr_1/plant_abc.jpg',
                ),
              ),
              PlantCard(
                onTapDetail: () {},
                plant: const Plant(
                  id: 'TMT-EMPTY',
                  userId: 'usr_1',
                  name: 'Tomat Kosong',
                  location: 'Kebun',
                  plantedDate: '6 Des 2026',
                  lastInspectionDate: 'Belum ada pemeriksaan',
                  status: 'Sehat',
                  imagePath: '/data/user/0/missing/cache/gone.jpg',
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byWidgetPredicate(
        (w) =>
            w is CachedNetworkImageView &&
            w.imageUrl ==
                'https://res.cloudinary.com/amoce42r/image/upload/v1/leafittome/plants/usr_1/plant_abc.jpg',
      ),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.eco_rounded), findsNWidgets(2));
  });

  testWidgets('DashboardPage merender foto tanaman dari URL Cloudinary setelah pemulihan',
      (tester) async {
    final tempDir = Directory.systemTemp.createTempSync('leafittome_dash_photo_');
    addTearDown(() => tempDir.deleteSync(recursive: true));

    final db = AppDatabase.forTesting(
      databaseFactory: databaseFactoryFfi,
      databasePath: path.join(tempDir.path, 'dash_photo.db'),
    );
    addTearDown(() => tester.runAsync(db.close));

    await tester.runAsync(() async {
      await db.applyPulledPlant({
        'id_tanaman': 'TMT-002',
        'id_pengguna': 'user-local',
        'nama_tanaman': 'Tomat',
        'lokasi': 'Depan rumah',
        'tanggal_tanam': '2026-12-06',
        'status': 'Sehat',
        'image_path': _FakePlantPhotoApi.cloudUrl,
        'status_sinkronisasi': 'synced',
        'created_at': '2026-12-06 15:00:00',
        'updated_at': '2026-12-06 15:00:00',
        'deleted_at': null,
      }, 'user-local');
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
        ],
        child: const MaterialApp(
          home: DashboardPage(),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    await tester.pump();

    expect(find.text('Tomat'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is CachedNetworkImageView &&
            w.imageUrl == _FakePlantPhotoApi.cloudUrl,
      ),
      findsOneWidget,
    );
  });
}
