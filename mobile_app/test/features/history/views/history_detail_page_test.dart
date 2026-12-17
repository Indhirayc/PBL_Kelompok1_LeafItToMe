import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/features/history/data/history_data.dart';
import 'package:mobile_app/features/history/views/history_detail_page.dart';

void main() {
  final healthyRecord = HistoryRecord(
    id: 'H-TEST-1',
    plantId: 'TMT-001',
    plantName: 'Tomat Pot Depan',
    plantLocation: 'Teras depan',
    diseaseName: 'Healthy',
    latinName: 'Solanum lycopersicum',
    date: DateTime(2026, 9, 28, 14, 30),
    accuracy: 96,
    isHealthy: true,
    note: 'Daun tampak hijau segar, tidak ditemukan bercak.',
  );

  final diseasedRecord = HistoryRecord(
    id: 'H-TEST-2',
    plantId: 'TMT-001',
    plantName: 'Tomat Pot Depan',
    plantLocation: 'Teras depan',
    diseaseName: 'Bacterial Spot',
    latinName: 'Xanthomonas spp.',
    date: DateTime(2026, 9, 18, 9, 15),
    accuracy: 89,
    isHealthy: false,
    note: 'Terdapat bercak cokelat pada beberapa daun.',
  );

  testWidgets('menampilkan rincian riwayat tanaman sehat', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: HistoryDetailPage(record: healthyRecord)),
    );

    expect(find.text('Detail Riwayat'), findsOneWidget);
    expect(find.text('Rincian hasil pemeriksaan tanaman.'), findsOneWidget);
    expect(find.text('Hasil Deteksi'), findsOneWidget);
    expect(find.text('Healthy'), findsOneWidget);
    expect(find.text('Solanum lycopersicum'), findsOneWidget);
    expect(find.text('Kondisi Sehat'), findsOneWidget);
    expect(find.text('Tomat Pot Depan'), findsWidgets);
    expect(find.textContaining('28 September 2026'), findsWidgets);

    await tester.scrollUntilVisible(
      find.text('Lihat Rekomendasi Penanganan'),
      300.0,
    );
    expect(find.text('Lihat Rekomendasi Penanganan'), findsOneWidget);
  });

  testWidgets('menampilkan status risiko untuk riwayat penyakit', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: HistoryDetailPage(record: diseasedRecord)),
    );

    expect(find.text('Bacterial Spot'), findsOneWidget);
    expect(find.text('Xanthomonas spp.'), findsOneWidget);
    expect(find.text('Risiko Sedang'), findsOneWidget);
  });
}
