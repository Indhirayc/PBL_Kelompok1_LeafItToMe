import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/features/history/data/history_data.dart';
import 'package:mobile_app/features/history/views/history_page.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() {
    HistoryData.clearSessionCache();
  });

  tearDown(() {
    HistoryData.clearSessionCache();
  });

  testWidgets('menampilkan empty state bila belum ada tanaman', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          persistedHistoryProvider('user-local').overrideWith((ref) async {}),
        ],
        child: const MaterialApp(home: HistoryPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Belum ada tanaman di akun ini.'), findsOneWidget);
    expect(find.text('Tomat Pot Depan'), findsNothing);
    expect(find.text('TMT-001'), findsNothing);
  });

  testWidgets('menyaring riwayat sesuai tanaman yang dikirim tanpa menampilkan ID', (
    tester,
  ) async {
    const plantOne = HistoryPlant(
      id: 'TMT-001',
      name: 'Tomat Pot Depan',
      location: 'Teras depan',
    );
    const plantTwo = HistoryPlant(
      id: 'TMT-002',
      name: 'Tomat Kebun Belakang',
      location: 'Kebun belakang',
    );
    HistoryData.plants.addAll([plantOne, plantTwo]);
    HistoryData.records.addAll([
      HistoryRecord(
        id: 'H-1',
        plantId: 'TMT-001',
        diseaseName: 'Bacterial Spot',
        latinName: 'Xanthomonas spp.',
        date: DateTime(2026, 9, 18, 9, 15),
        accuracy: 89,
        isHealthy: false,
        note: 'Bercak cokelat.',
      ),
      HistoryRecord(
        id: 'H-2',
        plantId: 'TMT-002',
        diseaseName: 'Healthy',
        latinName: 'Solanum lycopersicum',
        date: DateTime(2026, 9, 25, 15, 0),
        accuracy: 95,
        isHealthy: true,
        note: 'Sehat.',
      ),
      HistoryRecord(
        id: 'H-3',
        plantId: 'TMT-002',
        diseaseName: 'Leaf Mold',
        latinName: 'Passalora fulva',
        date: DateTime(2026, 9, 10, 10, 30),
        accuracy: 88,
        isHealthy: false,
        note: 'Jamur daun.',
      ),
      HistoryRecord(
        id: 'H-4',
        plantId: 'TMT-002',
        diseaseName: 'Late Blight',
        latinName: 'Phytophthora infestans',
        date: DateTime(2026, 8, 22, 13, 40),
        accuracy: 90,
        isHealthy: false,
        note: 'Busuk daun.',
      ),
    ]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          persistedHistoryProvider('user-local').overrideWith((ref) async {}),
        ],
        child: const MaterialApp(home: HistoryPage(plant: plantTwo)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tomat Kebun Belakang'), findsOneWidget);
    expect(find.text('TMT-002'), findsNothing);
    expect(find.text('Healthy'), findsOneWidget);
    expect(find.text('Leaf Mold'), findsOneWidget);
    expect(find.text('Late Blight'), findsOneWidget);
    expect(find.text('Bacterial Spot'), findsNothing);
  });
}
