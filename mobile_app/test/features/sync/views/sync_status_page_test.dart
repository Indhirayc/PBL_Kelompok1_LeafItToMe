import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/providers/database_providers.dart';
import 'package:mobile_app/core/sync/sync_manager.dart';
import 'package:mobile_app/data/models/scan_record_model.dart';
import 'package:mobile_app/features/history/widgets/scanned_leaf_image.dart';
import 'package:mobile_app/features/sync/views/sync_status_page.dart';

import '../fake_scan_repository.dart';

class _TestUserIdNotifier extends CurrentUserIdNotifier {
  @override
  String build() => 'user-local';
}

class _MutableScanRepository extends FakeScanRepository {
  _MutableScanRepository({
    required List<ScanRecordModel> initialScans,
    required this.result,
    this.syncCompleter,
  }) : _pendingScans = List.of(initialScans),
       super(pendingScans: initialScans, syncResult: result);

  final List<ScanRecordModel> _pendingScans;
  final SyncBatchResult result;
  final Completer<SyncBatchResult>? syncCompleter;

  @override
  Future<List<ScanRecordModel>> getUnsyncedScans(String userId) async =>
      List.of(_pendingScans);

  @override
  Future<SyncBatchResult> triggerSync(String userId) async {
    syncCallCount++;
    final syncResult = syncCompleter == null
        ? result
        : await syncCompleter!.future;
    _pendingScans.removeWhere((scan) => syncResult.syncedIds.contains(scan.id));
    return syncResult;
  }
}

ScanRecordModel _scan({
  required String id,
  required String plantName,
  required String diseaseName,
  required DateTime scannedAt,
}) {
  return ScanRecordModel(
    id: id,
    userId: 'user-local',
    plantName: plantName,
    diseaseName: diseaseName,
    confidence: 0.9,
    localImagePath: '',
    scannedAt: scannedAt,
  );
}

void main() {
  testWidgets('menampilkan antrean tanpa kontrol simulasi', (tester) async {
    final repository = FakeScanRepository(
      pendingScans: [
        _scan(
          id: 'S-001',
          plantName: 'Tomat Pot Depan',
          diseaseName: 'Bacterial Spot',
          scannedAt: DateTime(2026, 9, 18),
        ),
        _scan(
          id: 'S-002',
          plantName: 'Tomat Kebun Belakang',
          diseaseName: 'Leaf Mold',
          scannedAt: DateTime(2026, 9, 26),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserIdProvider.overrideWith(_TestUserIdNotifier.new),
          scanRepositoryProvider.overrideWithValue(repository),
        ],
        child: const MaterialApp(home: SyncStatusPage()),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Sinkronisasi Data'), findsOneWidget);
    expect(find.text('Sinkronisasi Cloud'), findsOneWidget);
    expect(find.text('2 data belum disinkronkan'), findsOneWidget);
    expect(find.text('Tomat Pot Depan'), findsOneWidget);
    expect(find.text('Bacterial Spot  •  18 Sep 2026'), findsOneWidget);
    expect(find.byType(Switch), findsNothing);
    expect(find.text('Simulasikan sinkronisasi gagal'), findsNothing);
    expect(find.text('Sinkronkan Sekarang'), findsOneWidget);
  });

  testWidgets('memproses dan menampilkan hasil di halaman yang sama', (
    tester,
  ) async {
    final completer = Completer<SyncBatchResult>();
    final repository = _MutableScanRepository(
      initialScans: [
        _scan(
          id: 'S-001',
          plantName: 'Tomat Pot Depan',
          diseaseName: 'Bacterial Spot',
          scannedAt: DateTime(2026, 9, 18),
        ),
      ],
      result: const SyncBatchResult(syncedIds: ['S-001'], failedIds: []),
      syncCompleter: completer,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserIdProvider.overrideWith(_TestUserIdNotifier.new),
          scanRepositoryProvider.overrideWithValue(repository),
        ],
        child: const MaterialApp(home: SyncStatusPage()),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.byKey(const Key('syncNowButton')));
    await tester.pump();

    expect(find.text('Sinkronisasi sedang berlangsung...'), findsOneWidget);
    expect(find.text('Sinkronisasi Data'), findsOneWidget);
    expect(repository.syncCallCount, 1);

    completer.complete(repository.result);
    await tester.pumpAndSettle();

    expect(find.text('Sinkronisasi Berhasil'), findsOneWidget);
    expect(find.text('1 data berhasil disinkronkan.'), findsOneWidget);
    expect(find.text('0 data belum disinkronkan'), findsOneWidget);
    expect(find.text('Sinkronisasi Data'), findsOneWidget);
    expect(find.text('Menyinkronkan...'), findsNothing);
  });

  testWidgets('menampilkan detail jika sinkronisasi gagal', (tester) async {
    final repository = _MutableScanRepository(
      initialScans: [
        _scan(
          id: 'S-001',
          plantName: 'Tomat Pot Depan',
          diseaseName: 'Bacterial Spot',
          scannedAt: DateTime(2026, 9, 18),
        ),
      ],
      result: const SyncBatchResult(
        syncedIds: [],
        failedIds: ['S-001'],
        errors: ['S-001: permission-denied'],
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserIdProvider.overrideWith(_TestUserIdNotifier.new),
          scanRepositoryProvider.overrideWithValue(repository),
        ],
        child: const MaterialApp(home: SyncStatusPage()),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.byKey(const Key('syncNowButton')));
    await tester.pumpAndSettle();

    expect(find.text('Sinkronisasi Gagal'), findsOneWidget);
    expect(find.text('0 berhasil, 1 masih tertunda.'), findsOneWidget);
    expect(find.text('S-001: permission-denied'), findsOneWidget);
    expect(find.text('1 data belum disinkronkan'), findsOneWidget);
    expect(find.text('Sinkronkan Sekarang'), findsOneWidget);
    expect(find.text('Sinkronisasi Data'), findsOneWidget);
  });

  testWidgets('menampilkan foto daun pada item pending menggunakan ScannedLeafImage', (
    tester,
  ) async {
    final tempDir = Directory.systemTemp.createTempSync('sync_page_img_');
    addTearDown(() {
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
      if (tempDir.existsSync()) {
        try {
          tempDir.deleteSync(recursive: true);
        } catch (_) {}
      }
    });
    final imageFile = File('${tempDir.path}/leaf.png');
    imageFile.writeAsBytesSync(const [
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
      0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
      0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
      0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
      0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
      0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
      0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
      0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
      0x42, 0x60, 0x82,
    ]);

    final repository = FakeScanRepository(
      pendingScans: [
        ScanRecordModel(
          id: 'S-IMG-1',
          userId: 'user-local',
          plantName: 'Tomat Foto Lokal',
          diseaseName: 'Early Blight',
          confidence: 0.92,
          localImagePath: imageFile.path,
          cloudImageUrl: 'https://res.cloudinary.com/demo/image/private/v1/leaf.jpg',
          scannedAt: DateTime(2026, 10, 1),
        ),
        _scan(
          id: 'S-IMG-2',
          plantName: 'Tomat Tanpa Foto',
          diseaseName: 'Healthy',
          scannedAt: DateTime(2026, 10, 2),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserIdProvider.overrideWith(_TestUserIdNotifier.new),
          scanRepositoryProvider.overrideWithValue(repository),
        ],
        child: const MaterialApp(home: SyncStatusPage()),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final leafImages = tester
        .widgetList<ScannedLeafImage>(find.byType(ScannedLeafImage))
        .toList();
    expect(leafImages, hasLength(2));
    expect(leafImages[0].scanId, 'S-IMG-1');
    expect(leafImages[0].localPath, imageFile.path);
    expect(
      leafImages[0].cloudImageUrl,
      'https://res.cloudinary.com/demo/image/private/v1/leaf.jpg',
    );
    expect(leafImages[1].scanId, 'S-IMG-2');
    expect(find.byType(Image), findsOneWidget);
    expect(find.byIcon(Icons.eco_rounded), findsOneWidget);
  });
}
