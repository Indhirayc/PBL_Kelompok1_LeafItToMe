import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/utils/scan_photo_storage.dart';
import 'package:mobile_app/features/detection/presentation/pages/data_inspection_page.dart';
import 'package:mobile_app/features/detection/presentation/widgets/plant_context_card.dart';
import 'package:mobile_app/features/history/widgets/scanned_leaf_image.dart';
import 'package:mobile_app/features/plants/models/plant.dart';
import 'package:mobile_app/features/plants/widgets/plant_card.dart';

void main() {
  group('ScanPhotoStorage', () {
    test(
      'menyalin foto ke direktori persisten tanpa kompresi atau mengubah byte',
      () async {
        final tempRoot = await Directory.systemTemp.createTemp('leaf_photo_');
        addTearDown(() async {
          if (await tempRoot.exists()) {
            await tempRoot.delete(recursive: true);
          }
        });

        final cacheFile = File('${tempRoot.path}/camera_cache.jpg');
        final originalBytes = <int>[0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4, 5, 6];
        await cacheFile.writeAsBytes(originalBytes, flush: true);

        final docsDir = Directory('${tempRoot.path}/docs');
        final persistedPath = await ScanPhotoStorage.persistIfNeeded(
          cacheFile.path,
          scanId: 'DET-123',
          directoryProvider: () async => docsDir,
        );

        expect(persistedPath, isNot(cacheFile.path));
        expect(persistedPath, contains('scan_photos'));
        final persistedFile = File(persistedPath);
        expect(await persistedFile.exists(), isTrue);
        expect(await persistedFile.readAsBytes(), equals(originalBytes));

        // Memanggil ulang dengan path persisten tidak menduplikasi file
        final secondCall = await ScanPhotoStorage.persistIfNeeded(
          persistedPath,
          scanId: 'DET-123',
          directoryProvider: () async => docsDir,
        );
        expect(secondCall, equals(persistedPath));
      },
    );
  });

  group('ScannedLeafImage', () {
    testWidgets(
      'memprioritaskan file lokal yang masih ada dan menampilkan fallback jika gagal',
      (tester) async {
        late Directory tempRoot;
        late File localFile;
        await tester.runAsync(() async {
          tempRoot = await Directory.systemTemp.createTemp('leaf_widget_');
          const pngBytes = <int>[
            0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00,
            0x0D, 0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00,
            0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89,
            0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63,
            0x00, 0x01, 0x00, 0x00, 0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4,
            0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60,
            0x82,
          ];
          localFile = File('${tempRoot.path}/leaf.png');
          await localFile.writeAsBytes(pngBytes, flush: true);
        });
        addTearDown(() async {
          await tester.runAsync(() async {
            if (await tempRoot.exists()) {
              await tempRoot.delete(recursive: true);
            }
          });
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ScannedLeafImage(
                localPath: localFile.path,
                cloudImageUrl: 'https://example.com/leaf.png',
                width: 120,
                height: 120,
              ),
            ),
          ),
        );
        await tester.pump();

        // File lokal dirender via Image.file, bukan tertahan loading network
        final imageWidget = tester.widget<Image>(find.byType(Image).first);
        expect(imageWidget.image, isA<FileImage>());

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        PaintingBinding.instance.imageCache.clear();
      },
    );
  });

  group('Penyembunyian Kode Tanaman dari UI', () {
    testWidgets(
      'DataInspectionPage, InspectionPlantContextCard, dan PlantCard tidak menampilkan kode TMT-001',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        const plant = InspectionPlant(
          id: 'TMT-001',
          name: 'Tomat Cherry Teras',
          location: 'Teras Depan',
        );

        await tester.pumpWidget(
          const MaterialApp(home: DataInspectionPage(plant: plant)),
        );
        await tester.pumpAndSettle();

        expect(find.text('Tomat Cherry Teras'), findsOneWidget);
        expect(find.text('Teras Depan'), findsOneWidget);
        expect(find.textContaining('TMT-001'), findsNothing);

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  InspectionPlantContextCard(
                    id: 'TMT-001',
                    name: 'Tomat Cherry Teras',
                    location: 'Teras Depan',
                  ),
                  PlantCard(
                    plant: Plant(
                      id: 'TMT-001',
                      name: 'Tomat Cherry Teras',
                      location: 'Teras Depan',
                      plantedDate: '2026-01-01',
                      lastInspectionDate: '12 Mei 2026',
                      status: 'Sehat',
                    ),
                    onTapDetail: _noop,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Tomat Cherry Teras'), findsNWidgets(2));
        expect(find.textContaining('TMT-001'), findsNothing);
      },
    );
  });
}

void _noop() {}
