import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/auth/auth_session_storage.dart';
import 'package:mobile_app/core/errors/exceptions.dart';
import 'package:mobile_app/core/network/api_client.dart';
import 'package:mobile_app/core/network/api_config.dart';
import 'package:mobile_app/data/datasources/local/app_database.dart';
import 'package:mobile_app/data/datasources/remote/plant_api_source.dart';
import 'package:mobile_app/data/datasources/remote/scan_api_source.dart';
import 'package:mobile_app/data/models/scan_record_model.dart';
import 'package:mobile_app/data/models/user_model.dart';
import 'package:mobile_app/data/repositories/plant_repository.dart';
import 'package:mobile_app/features/plants/models/plant.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _InMemoryStore implements SecureKeyValueStore {
  final Map<String, String> _map = {};

  @override
  Future<void> delete(String key) async => _map.remove(key);

  @override
  Future<String?> read(String key) async => _map[key];

  @override
  Future<void> write(String key, String value) async => _map[key] = value;
}

class _StubHttpAdapter implements HttpClientAdapter {
  _StubHttpAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) {
    return handler(options);
  }
}

void main() {
  sqfliteFfiInit();

  test('PlantApiSource & ScanApiSource mengirim Bearer token dan memetakan error server', () async {
    final store = _InMemoryStore();
    final sessionStorage = AuthSessionStorage(store: store);
    await sessionStorage.saveSession(
      user: UserModel(
        uid: 'usr_1',
        namaLengkap: 'Tester',
        email: 'tester@example.com',
        createdAt: DateTime.utc(2026, 12, 1),
        updatedAt: DateTime.utc(2026, 12, 1),
      ),
      accessToken: 'tok_secret_123',
      expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
    );

    const config = ApiConfig(baseUrl: 'https://api.example.test/api');
    String? capturedAuth;

    final dio = createApiClient(config: config);
    dio.httpClientAdapter = _StubHttpAdapter((options) async {
      capturedAuth = options.headers['Authorization'] as String?;
      if (options.path == '/plants' && options.method == 'GET') {
        return ResponseBody.fromString(
          jsonEncode({
            'plants': [
              {
                'id_tanaman': 'TMT-001',
                'id_pengguna': 'usr_1',
                'nama_tanaman': 'Tomat Roma',
                'lokasi': 'Pot A',
                'tanggal_tanam': '2026-12-01',
                'status': 'Sehat',
              },
            ],
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      }

      return ResponseBody.fromString(
        jsonEncode({'error': 'Akses ditolak.'}),
        403,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    });

    final plantApi = PlantApiSourceImpl(
      dio,
      apiConfig: config,
      sessionStorage: sessionStorage,
    );
    final scanApi = ScanApiSourceImpl(
      dio,
      apiConfig: config,
      sessionStorage: sessionStorage,
    );

    final plants = await plantApi.getPlants();
    expect(capturedAuth, 'Bearer tok_secret_123');
    expect(plants.length, 1);
    expect(plants.first.name, 'Tomat Roma');

    await expectLater(
      scanApi.getScans(),
      throwsA(
        isA<ServerException>()
            .having((e) => e.statusCode, 'statusCode', 403)
            .having((e) => e.message, 'message', 'Akses ditolak.'),
      ),
    );
  });

  test('Koneksi offline menghasilkan NetworkException dan data lokal SQLite tetap tersedia', () async {
    final store = _InMemoryStore();
    final sessionStorage = AuthSessionStorage(store: store);
    await sessionStorage.saveSession(
      user: UserModel(
        uid: 'usr_offline',
        namaLengkap: 'Offline User',
        email: 'offline@example.com',
        createdAt: DateTime.utc(2026, 12, 1),
        updatedAt: DateTime.utc(2026, 12, 1),
      ),
      accessToken: 'tok_offline',
      expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
    );

    const offlineConfig = ApiConfig(baseUrl: 'http://127.0.0.1:59998/api');
    final dio = createApiClient(config: offlineConfig);
    dio.httpClientAdapter = _StubHttpAdapter((options) async {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
        error: const SocketException('Connection refused'),
      );
    });

    final plantApi = PlantApiSourceImpl(
      dio,
      apiConfig: offlineConfig,
      sessionStorage: sessionStorage,
    );
    final scanApi = ScanApiSourceImpl(
      dio,
      apiConfig: offlineConfig,
      sessionStorage: sessionStorage,
    );

    await expectLater(plantApi.getPlants(), throwsA(isA<NetworkException>()));
    await expectLater(scanApi.getScans(), throwsA(isA<NetworkException>()));

    // Pastikan SQLite lokal tetap berfungsi saat API gagal
    final tempDir = await Directory.systemTemp.createTemp('leafittome_3b_sqlite_');
    try {
      final db = AppDatabase.forTesting(
        databaseFactory: databaseFactoryFfi,
        databasePath: '${tempDir.path}/test.db',
      );
      final localPlantRepo = PlantRepository(database: db);
      await localPlantRepo.create(
        const Plant(
          id: 'TMT-LOCAL-1',
          userId: 'usr_offline',
          name: 'Tomat Lokal',
          location: 'Halaman',
          plantedDate: '2026-12-01',
          lastInspectionDate: 'Belum ada pemeriksaan',
          status: 'Sehat',
        ),
      );
      await db.saveScanResult(
        ScanRecordModel(
          id: 'scn-local-1',
          userId: 'usr_offline',
          plantId: 'TMT-LOCAL-1',
          diseaseName: 'Healthy',
          confidence: 0.98,
          localImagePath: '/tmp/local.jpg',
          scannedAt: DateTime.utc(2026, 12, 6),
        ),
      );

      final localPlants = await localPlantRepo.getAll(userId: 'usr_offline');
      final localScans = await db.getScansByUser('usr_offline');
      expect(localPlants.length, 1);
      expect(localScans.length, 1);
      await (await db.database).close();
    } finally {
      await tempDir.delete(recursive: true);
    }
  });
}
