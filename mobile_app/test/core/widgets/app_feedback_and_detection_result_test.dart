import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/services/tflite_service.dart';
import 'package:mobile_app/core/widgets/app_feedback.dart';
import 'package:mobile_app/features/detection/presentation/pages/data_inspection_page.dart';
import 'package:mobile_app/features/detection/presentation/pages/detection_result_page.dart';
import 'package:mobile_app/features/detection/presentation/pages/photo_preview_page.dart';

void main() {
  testWidgets(
    'DetectionResultPage tidak menampilkan Catatan Model namun tetap menampilkan hasil deteksi dan tombol penanganan',
    (tester) async {
      final selection = InspectionPhotoSelection(
        draft: InspectionDraft(
          plant: const InspectionPlant(
            id: 'TMT-001',
            name: 'Tomat Halaman',
            location: 'Kebun',
          ),
          inspectionDate: DateTime(2026, 12, 8, 10, 0),
          note: '',
        ),
        source: 'Galeri',
        predictionResult: const PredictionResult(
          label: 'Bacterial_spot',
          confidence: 0.92,
          allScores: {'Bacterial_spot': 0.92},
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(home: DetectionResultPage(selection: selection)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Catatan Model'), findsNothing);
      expect(find.textContaining('Model mengklasifikasikan'), findsNothing);
      expect(find.text('Bacterial Spot (Bercak Bakteri)'), findsOneWidget);
      expect(find.byKey(const Key('treatmentButton')), findsOneWidget);
    },
  );

  testWidgets(
    'AppFeedback menampilkan 5 kategori notifikasi secara konsisten (success, error, warning, info, loading)',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  ElevatedButton(
                    onPressed: () => AppFeedback.showSuccess(
                      context,
                      'Data berhasil disimpan.',
                    ),
                    child: const Text('Success'),
                  ),
                  ElevatedButton(
                    onPressed: () => AppFeedback.showError(
                      context,
                      'Operasi gagal.',
                    ),
                    child: const Text('Error'),
                  ),
                  ElevatedButton(
                    onPressed: () => AppFeedback.showWarning(
                      context,
                      'Perlu perhatian.',
                    ),
                    child: const Text('Warning'),
                  ),
                  ElevatedButton(
                    onPressed: () => AppFeedback.showInfo(
                      context,
                      'Informasi umum.',
                    ),
                    child: const Text('Info'),
                  ),
                  ElevatedButton(
                    onPressed: () => AppFeedback.showLoading(
                      context,
                      'Sedang menganalisis gambar...',
                    ),
                    child: const Text('Loading'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Success'));
      await tester.pump();
      expect(find.text('Data berhasil disimpan.'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);

      await tester.tap(find.text('Error'));
      await tester.pump();
      expect(find.text('Operasi gagal.'), findsOneWidget);
      expect(find.byIcon(Icons.error_outline_rounded), findsOneWidget);

      await tester.tap(find.text('Warning'));
      await tester.pump();
      expect(find.text('Perlu perhatian.'), findsOneWidget);
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);

      await tester.tap(find.text('Info'));
      await tester.pump();
      expect(find.text('Informasi umum.'), findsOneWidget);
      expect(find.byIcon(Icons.info_outline_rounded), findsOneWidget);

      await tester.tap(find.text('Loading'));
      await tester.pump();
      expect(find.text('Sedang menganalisis gambar...'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    },
  );
}
