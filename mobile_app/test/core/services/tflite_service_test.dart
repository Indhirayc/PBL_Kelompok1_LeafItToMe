import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:mobile_app/core/services/tflite_service.dart';

void main() {
  group('TfliteService & Two-Stage Validation Tests', () {
    test('PredictionResult memformat displayLabel dan confidencePercentage dengan benar', () {
      const result = PredictionResult(
        label: 'Bacterial_spot',
        confidence: 0.954,
        allScores: {
          'Bacterial_spot': 0.954,
          'Late_blight': 0.02,
          'Leaf_Mold': 0.01,
          'Tomato_Yellow_Leaf_Curl_Virus': 0.006,
          'healthy': 0.01,
        },
        leafConfidence: 0.99,
      );

      expect(result.displayLabel, 'Bacterial Spot');
      expect(result.confidencePercentage, closeTo(95.4, 0.01));
      expect(result.leafConfidence, 0.99);
    });

    test('displayLabel memetakan seluruh 5 kelas daun tomat secara tepat', () {
      final mapping = {
        'Bacterial_spot': 'Bacterial Spot',
        'Late_blight': 'Late Blight',
        'Leaf_Mold': 'Leaf Mold',
        'Tomato_Yellow_Leaf_Curl_Virus': 'Tomato Yellow Leaf Curl Virus',
        'healthy': 'Sehat',
      };

      for (final entry in mapping.entries) {
        final res = PredictionResult(
          label: entry.key,
          confidence: 0.9,
          allScores: {entry.key: 0.9},
        );
        expect(res.displayLabel, entry.value);
      }
    });

    test('InvalidPlantImageException menyimpan pesan penolakan gambar dengan benar', () {
      const msg = 'Gambar tidak terdeteksi sebagai daun tomat. '
          'Silakan ambil atau pilih foto daun tomat yang jelas.';
      const exception = InvalidPlantImageException(msg);

      expect(exception.message, msg);
      expect(exception.toString(), msg);
    });

    test('Konfigurasi ambang batas validasi Stage 1 dan keyakinan Stage 2 sesuai spesifikasi', () {
      expect(TfliteService.leafValidationThreshold, 0.70);
      expect(TfliteService.confidenceThreshold, 0.60);
      expect(TfliteService.minLaplacianVariance, 25.0);
      expect(TfliteService.enableValidationStage, isTrue);
      expect(TfliteService.normalizationMode, NormalizationMode.rawZeroTo255);
    });

    test('validateImageQuality menolak gambar polos dan sangat buram, tetapi menerima foto daun tajam', () {
      final flatImage = img.Image(width: 224, height: 224);
      img.fill(flatImage, color: img.ColorRgb8(120, 140, 120));
      expect(
        () => TfliteService.validateImageQuality(flatImage),
        throwsA(isA<InvalidPlantImageException>()),
      );

      final sharpLeafFile = File('assets/images/late_blight.jpg');
      expect(sharpLeafFile.existsSync(), isTrue);
      final sharpLeaf = img.decodeImage(sharpLeafFile.readAsBytesSync())!;
      expect(
        () => TfliteService.validateImageQuality(sharpLeaf),
        returnsNormally,
      );

      final blurredLeaf = img.gaussianBlur(sharpLeaf, radius: 12);
      expect(
        () => TfliteService.validateImageQuality(blurredLeaf),
        throwsA(isA<InvalidPlantImageException>()),
      );
    });

    test('letterboxResize menjaga aspect ratio dengan padding abu-abu netral (128, 128, 128)', () {
      final landscape = img.Image(width: 400, height: 200);
      img.fill(landscape, color: img.ColorRgb8(40, 180, 60));

      final letterboxed = TfliteService.letterboxResize(landscape);
      expect(letterboxed.width, 224);
      expect(letterboxed.height, 224);

      // Baris paling atas (y=0) adalah area padding karena 400x200 -> 224x112
      final topPixel = letterboxed.getPixel(112, 0);
      expect(topPixel.r, 128);
      expect(topPixel.g, 128);
      expect(topPixel.b, 128);

      // Tengah gambar adalah area isi daun
      final centerPixel = letterboxed.getPixel(112, 112);
      expect(centerPixel.g, 180);
    });

    test('directResize dan buildInputTensor menghasilkan tensor [1, 224, 224, 3] RGB 0..255', () {
      final source = img.Image(width: 320, height: 240);
      img.fill(source, color: img.ColorRgb8(10, 150, 200));

      final resized = TfliteService.directResize(source);
      expect(resized.width, 224);
      expect(resized.height, 224);

      final tensor = TfliteService.buildInputTensor(resized);
      expect(tensor.length, 1);
      expect(tensor[0].length, 224);
      expect(tensor[0][0].length, 224);
      expect(tensor[0][0][0], [10.0, 150.0, 200.0]);
    });

    test('evaluateValidatorScores menerima daun tomat >= 0.70 dan menolak non-daun < 0.70', () {
      expect(
        TfliteService.evaluateValidatorScores([0.05, 0.95]),
        closeTo(0.95, 1e-6),
      );
      expect(
        () => TfliteService.evaluateValidatorScores([0.35, 0.65]),
        throwsA(isA<InvalidPlantImageException>()),
      );
      expect(
        () => TfliteService.evaluateValidatorScores([0.99, 0.01]),
        throwsA(isA<InvalidPlantImageException>()),
      );
      // Urutan label kustom tetap dipetakan berdasarkan nama 'tomato_leaf'
      expect(
        TfliteService.evaluateValidatorScores(
          [0.92, 0.08],
          validatorLabels: const ['tomato_leaf', 'invalid_non_leaf'],
        ),
        closeTo(0.92, 1e-6),
      );
    });

    test('evaluateDiseaseScores memetakan 5 kelas dengan benar dan menolak confidence < 0.60', () {
      const labels = [
        'Bacterial_spot',
        'Late_blight',
        'Leaf_Mold',
        'Tomato_Yellow_Leaf_Curl_Virus',
        'healthy',
      ];

      final ok = TfliteService.evaluateDiseaseScores(
        [0.02, 0.88, 0.05, 0.03, 0.02],
        labels: labels,
        leafConfidence: 0.99,
      );
      expect(ok.label, 'Late_blight');
      expect(ok.displayLabel, 'Late Blight');
      expect(ok.confidence, closeTo(0.88, 1e-6));
      expect(ok.leafConfidence, closeTo(0.99, 1e-6));

      expect(
        () => TfliteService.evaluateDiseaseScores(
          [0.45, 0.25, 0.15, 0.10, 0.05],
          labels: labels,
        ),
        throwsA(isA<InvalidPlantImageException>()),
      );
    });
  });
}
