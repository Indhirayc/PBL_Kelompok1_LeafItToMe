import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_app/core/providers/database_providers.dart';
import 'package:mobile_app/core/services/tflite_service.dart';
import 'package:mobile_app/core/sync/sync_manager.dart';
import 'package:mobile_app/data/models/scan_record_model.dart';
import 'package:mobile_app/data/repositories/scan_repository.dart';
import 'package:mobile_app/features/detection/presentation/pages/data_inspection_page.dart';
import 'package:mobile_app/features/detection/presentation/pages/detection_result_page.dart';
import 'package:mobile_app/features/detection/presentation/pages/photo_preview_page.dart';
import 'package:mobile_app/features/history/data/history_data.dart';
import 'package:mobile_app/features/history/views/history_page.dart';
import 'package:mobile_app/features/history/views/treatment_recommendation_page.dart';

class _InMemoryScanRepository implements ScanRepository {
  final List<ScanRecordModel> saved = [];

  @override
  Future<void> saveScanResult(ScanRecordModel record) async {
    saved.add(record);
  }

  @override
  Future<List<ScanRecordModel>> getUserHistory(String userId) async =>
      saved.where((s) => s.userId == userId).toList();

  @override
  Future<List<ScanRecordModel>> getScansByPlantId(
    String plantId,
    String userId,
  ) async =>
      saved.where((s) => s.plantId == plantId && s.userId == userId).toList();

  @override
  Future<List<ScanRecordModel>> getUnsyncedScans(String userId) async =>
      saved.where((s) => s.userId == userId && !s.isSynced).toList();

  @override
  Future<void> restoreCloudScans(String userId) async {}

  @override
  Future<bool> restoreCloudScansWithResult(String userId) async => true;

  @override
  Future<SyncBatchResult> triggerSync(String userId) async =>
      const SyncBatchResult(syncedIds: [], failedIds: []);

  @override
  Future<void> deleteScan(String id) async {
    saved.removeWhere((s) => s.id == id);
  }

  @override
  Future<int> deleteScanLocally(String id, {String? userId}) async {
    final before = saved.length;
    saved.removeWhere((s) => s.id == id);
    return before - saved.length;
  }

  @override
  Future<int> deleteScanPermanently(String id, {String? userId}) =>
      deleteScanLocally(id, userId: userId);
}

void main() {
  testWidgets('alur hasil deteksi ke rekomendasi penanganan dan riwayat', (
    tester,
  ) async {
    final scanRepo = _InMemoryScanRepository();
    final draft = InspectionDraft(
      plant: const InspectionPlant(
        name: 'Tomat Kebun Belakang',
        id: 'TMT-002',
        location: 'Kebun belakang',
      ),
      inspectionDate: DateTime(2026, 10, 10, 14, 30),
      note: 'Ada bercak pada daun.',
    );
    final selection = InspectionPhotoSelection(
      draft: draft,
      source: 'Galeri',
      predictionResult: const PredictionResult(
        label: 'Bacterial_spot',
        confidence: 0.94,
        allScores: {'Bacterial_spot': 0.94},
      ),
    );

    final router = GoRouter(
      initialLocation: '/result',
      routes: [
        GoRoute(
          path: '/result',
          name: 'detection-result',
          builder: (context, state) =>
              DetectionResultPage(selection: selection),
        ),
        GoRoute(
          path: '/treatment',
          name: 'treatment-recommendation',
          builder: (context, state) => TreatmentRecommendationPage(
            record: state.extra! as HistoryRecord,
          ),
        ),
        GoRoute(
          path: '/history',
          name: 'history',
          builder: (context, state) =>
              HistoryPage(plant: state.extra! as HistoryPlant),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [scanRepositoryProvider.overrideWithValue(scanRepo)],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Hasil Deteksi'), findsOneWidget);
    expect(find.text('Tomat Kebun Belakang'), findsOneWidget);
    expect(find.textContaining('Kebun belakang'), findsOneWidget);
    expect(find.text('Bacterial Spot (Bercak Bakteri)'), findsOneWidget);
    expect(scanRepo.saved.length, 1);
    expect(scanRepo.saved.first.diseaseName, 'Bacterial Spot');
    expect(scanRepo.saved.first.plantId, 'TMT-002');

    await tester.ensureVisible(find.byKey(const Key('treatmentButton')));
    await tester.tap(find.byKey(const Key('treatmentButton')));
    await tester.pumpAndSettle();

    expect(find.text('Rekomendasi Penanganan'), findsOneWidget);
    expect(find.text('Bacterial Spot'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.byKey(const Key('finishAndViewHistoryButton')),
      300,
    );
    await tester.ensureVisible(
      find.byKey(const Key('finishAndViewHistoryButton')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('finishAndViewHistoryButton')));
    await tester.pumpAndSettle();

    final historyPage = tester.widget<HistoryPage>(find.byType(HistoryPage));
    expect(historyPage.plant?.id, 'TMT-002');
    expect(find.text('Belum tersinkronisasi'), findsOneWidget);
  });
}
