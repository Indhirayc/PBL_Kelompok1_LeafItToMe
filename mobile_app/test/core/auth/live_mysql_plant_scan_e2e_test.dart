import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/auth/auth_session_storage.dart';
import 'package:mobile_app/core/errors/exceptions.dart';
import 'package:mobile_app/core/network/api_client.dart';
import 'package:mobile_app/core/network/api_config.dart';
import 'package:mobile_app/data/datasources/remote/auth_api_source.dart';
import 'package:mobile_app/data/datasources/remote/plant_api_source.dart';
import 'package:mobile_app/data/datasources/remote/scan_api_source.dart';
import 'package:mobile_app/data/models/scan_record_model.dart';
import 'package:mobile_app/data/repositories/user_repository.dart';
import 'package:mobile_app/features/plants/models/plant.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final liveBaseUrl =
      const String.fromEnvironment('LEAFITTOME_LIVE_API_URL').isNotEmpty
      ? const String.fromEnvironment('LEAFITTOME_LIVE_API_URL')
      : (Platform.environment['LEAFITTOME_LIVE_API_URL'] ?? '');

  test('Flutter E2E Plant, Scan, and Photo API against Live PHP + MySQL', () async {
    if (liveBaseUrl.trim().isEmpty) {
      return;
    }

    HttpOverrides.global = null;
    FlutterSecureStorage.setMockInitialValues({});

    final apiConfig = ApiConfig(baseUrl: liveBaseUrl);
    final dio = createApiClient(config: apiConfig);

    // Account A
    final storeA = AuthSessionStorage(store: FlutterSecureKeyValueStore());
    final userRepoA = UserRepository(
      authApiSource: AuthApiSourceImpl(dio, apiConfig: apiConfig),
      sessionStorage: storeA,
      apiConfig: apiConfig,
    );
    final plantApiA = PlantApiSourceImpl(
      dio,
      apiConfig: apiConfig,
      sessionStorage: storeA,
    );
    final scanApiA = ScanApiSourceImpl(
      dio,
      apiConfig: apiConfig,
      sessionStorage: storeA,
    );

    final suffix = DateTime.now().microsecondsSinceEpoch;
    final userA = await userRepoA.register(
      'plant.a.$suffix@example.com',
      'Password123!',
      'Petani Plant A',
    );

    // 1. Plant CRUD
    final plantId = 'TMT-E2E-$suffix';
    final createdPlant = await plantApiA.createPlant(
      Plant(
        id: plantId,
        userId: userA.uid,
        name: 'Tomat E2E',
        location: 'Lahan Utara',
        plantedDate: '2026-11-15',
        lastInspectionDate: 'Belum ada pemeriksaan',
        status: 'Sehat',
        note: 'Catatan awal',
      ),
    );
    expect(createdPlant.id, plantId);
    expect(createdPlant.name, 'Tomat E2E');

    final listA = await plantApiA.getPlants();
    expect(listA.any((p) => p.id == plantId), isTrue);

    final fetchedPlant = await plantApiA.getPlantById(plantId);
    expect(fetchedPlant.location, 'Lahan Utara');

    final updatedPlant = await plantApiA.updatePlant(
      createdPlant.copyWith(name: 'Tomat E2E Updated', status: 'Perlu Perhatian'),
    );
    expect(updatedPlant.name, 'Tomat E2E Updated');
    expect(updatedPlant.status, 'Perlu Perhatian');

    // 2. Scan CRUD + Multipart Photo Upload + Authenticated Photo Fetch
    final tempDir = await Directory.systemTemp.createTemp('leafittome_e2e_photo_');
    final photoFile = File('${tempDir.path}/leaf_sample.png');
    final pngBytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    await photoFile.writeAsBytes(pngBytes);

    try {
      final scanId = 'scn-e2e-$suffix';
      await scanApiA.saveScan(
        ScanRecordModel(
          id: scanId,
          userId: userA.uid,
          plantId: plantId,
          diseaseName: 'Late Blight',
          confidence: 0.9125,
          localImagePath: photoFile.path,
          notes: 'Scan E2E awal',
          scannedAt: DateTime.utc(2026, 12, 6, 12, 0, 0),
        ),
      );

      final scansA = await scanApiA.getScans();
      expect(scansA.any((s) => s.id == scanId), isTrue);

      final cloudUrl = await scanApiA.uploadScanImage(scanId, photoFile.path);
      expect(cloudUrl, '/api/scans/$scanId/image');
      // Foto lokal pada perangkat tetap dipertahankan setelah upload
      expect(await photoFile.exists(), isTrue);

      final fetchedBytes = await scanApiA.fetchScanImageBytes(scanId);
      expect(fetchedBytes, pngBytes);

      final updatedScan = await scanApiA.updateScan(
        ScanRecordModel(
          id: scanId,
          userId: userA.uid,
          plantId: plantId,
          diseaseName: 'Late Blight',
          confidence: 0.95,
          localImagePath: photoFile.path,
          notes: 'Catatan diupdate',
          scannedAt: DateTime.utc(2026, 12, 6, 12, 0, 0),
        ),
      );
      expect(updatedScan.notes, 'Catatan diupdate');

      // 3. Cross-account isolation: User B cannot access User A's plant, scan, or photo
      final storeB = AuthSessionStorage(store: FlutterSecureKeyValueStore());
      // Use separate in-memory key-value map for Account B so Account A token isn't overwritten
      final mapB = <String, String>{};
      final isolatedStoreB = AuthSessionStorage(
        store: _MapStore(mapB),
      );
      final userRepoB = UserRepository(
        authApiSource: AuthApiSourceImpl(dio, apiConfig: apiConfig),
        sessionStorage: isolatedStoreB,
        apiConfig: apiConfig,
      );
      await userRepoB.register(
        'plant.b.$suffix@example.com',
        'Password123!',
        'Petani Plant B',
      );
      final plantApiB = PlantApiSourceImpl(
        dio,
        apiConfig: apiConfig,
        sessionStorage: isolatedStoreB,
      );
      final scanApiB = ScanApiSourceImpl(
        dio,
        apiConfig: apiConfig,
        sessionStorage: isolatedStoreB,
      );

      await expectLater(
        plantApiB.getPlantById(plantId),
        throwsA(isA<ServerException>().having((e) => e.statusCode, 'statusCode', 403)),
      );
      await expectLater(
        scanApiB.getScanById(scanId),
        throwsA(isA<ServerException>().having((e) => e.statusCode, 'statusCode', 403)),
      );
      await expectLater(
        scanApiB.fetchScanImageBytes(scanId),
        throwsA(isA<ServerException>().having((e) => e.statusCode, 'statusCode', 403)),
      );
      expect(storeB, isNotNull);

      // 4. Soft delete scan & plant
      await scanApiA.deleteScan(scanId);
      final scansAfterDelete = await scanApiA.getScans();
      expect(scansAfterDelete.any((s) => s.id == scanId), isFalse);

      await plantApiA.deletePlant(plantId);
      final plantsAfterDelete = await plantApiA.getPlants();
      expect(plantsAfterDelete.any((p) => p.id == plantId), isFalse);
    } finally {
      await tempDir.delete(recursive: true);
    }
  });
}

class _MapStore implements SecureKeyValueStore {
  _MapStore(this.values);
  final Map<String, String> values;

  @override
  Future<void> delete(String key) async => values.remove(key);

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;
}
