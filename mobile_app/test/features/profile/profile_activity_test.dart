import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/providers/database_providers.dart';
import 'package:mobile_app/data/datasources/local/app_database.dart';
import 'package:mobile_app/data/models/scan_record_model.dart';
import 'package:mobile_app/features/plants/models/plant.dart';
import 'package:mobile_app/features/plants/providers/plant_provider.dart';
import 'package:mobile_app/features/profile/presentation/pages/profile_page.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakePlantNotifier extends PlantNotifier {
  _FakePlantNotifier(this._plants);

  final List<Plant> _plants;

  @override
  Future<List<Plant>> build() async => _plants;
}

class _MemoryStatsDatabase extends AppDatabase {
  _MemoryStatsDatabase(this.scans)
    : super.forTesting(
        databaseFactory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );

  final List<ScanRecordModel> scans;
  String? requestedUserId;

  @override
  Future<List<ScanRecordModel>> getActiveScansForStats(String userId) async {
    requestedUserId = userId;
    final sorted = List<ScanRecordModel>.from(scans)
      ..sort((a, b) => b.scannedAt.compareTo(a.scannedAt));
    return sorted;
  }
}

Plant _plant(
  String id,
  String name, {
  String status = 'Sehat',
  String lastInspectionDate = '25 Sep 2026',
}) => Plant(
  id: id,
  name: name,
  location: 'Balkon',
  plantedDate: '1 Sep 2026',
  lastInspectionDate: lastInspectionDate,
  status: status,
);

ScanRecordModel _scan(
  String id,
  String plantId,
  String diseaseName,
  DateTime scannedAt,
) => ScanRecordModel(
  id: id,
  userId: 'user-local',
  plantId: plantId,
  diseaseName: diseaseName,
  confidence: 0.9,
  localImagePath: '',
  scannedAt: scannedAt,
);

void main() {
  test(
    'activity stats count unique plants, use latest scan, and exclude uninspected plants from health counts',
    () async {
      // 4 tanaman:
      // - TMT-001: 5 scan, terbaru Sehat (P005)
      // - TMT-002: 3 scan, terbaru Bacterial Spot
      // - TMT-003: 2 scan, terbaru Sehat (P005)
      // - TMT-004: belum pernah diperiksa -> masuk Total Tanaman, bukan Sehat/Perhatian
      final plants = [
        _plant('TMT-001', 'Tomat A'),
        _plant('TMT-002', 'Tomat B'),
        _plant('TMT-003', 'Tomat C'),
        _plant(
          'TMT-004',
          'Tomat D',
          lastInspectionDate: 'Belum ada pemeriksaan',
        ),
      ];
      final scans = [
        for (var i = 1; i <= 4; i++)
          _scan('s1-$i', 'TMT-001', 'Late_Blight', DateTime(2026, 9, i)),
        _scan('s1-5', 'TMT-001', 'P005', DateTime(2026, 9, 10)),
        for (var i = 1; i <= 2; i++)
          _scan('s2-$i', 'TMT-002', 'P005', DateTime(2026, 9, i)),
        _scan('s2-3', 'TMT-002', 'Bacterial_Spot', DateTime(2026, 9, 10)),
        _scan('s3-1', 'TMT-003', 'Leaf_Mold', DateTime(2026, 9, 1)),
        _scan('s3-2', 'TMT-003', 'P005', DateTime(2026, 9, 10)),
      ];
      final fakeDb = _MemoryStatsDatabase(scans);
      final container = ProviderContainer(
        overrides: [
          plantProvider.overrideWith(() => _FakePlantNotifier(plants)),
          databaseProvider.overrideWithValue(fakeDb),
        ],
      );
      addTearDown(container.dispose);

      final stats = await container.read(plantActivityStatsProvider.future);

      expect(stats.totalPlants, 4);
      expect(stats.healthyCount, 2);
      expect(stats.attentionCount, 1);
      expect(fakeDb.requestedUserId, 'user-local');
    },
  );

  testWidgets('profile renders exactly 3 unified stat cards', (tester) async {
    final plants = [
      _plant('TMT-001', 'Tomat A'),
      _plant('TMT-002', 'Tomat B'),
      _plant(
        'TMT-003',
        'Tomat C',
        lastInspectionDate: 'Belum ada pemeriksaan',
      ),
    ];
    final scans = [
      _scan('s1', 'TMT-001', 'P005', DateTime(2026, 9, 5)),
      _scan('s2', 'TMT-001', 'P005', DateTime(2026, 9, 6)),
      _scan('s3', 'TMT-002', 'Bacterial_Spot', DateTime(2026, 9, 7)),
    ];
    final fakeDb = _MemoryStatsDatabase(scans);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          plantProvider.overrideWith(() => _FakePlantNotifier(plants)),
          databaseProvider.overrideWithValue(fakeDb),
        ],
        child: const MaterialApp(home: ProfilePage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Total Tanaman'), findsOneWidget);
    expect(find.text('Kondisi Sehat'), findsOneWidget);
    expect(find.text('Perlu Perhatian'), findsOneWidget);
    expect(find.text('Total Pemeriksaan'), findsNothing);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('1'), findsNWidgets(2));
  });
}
