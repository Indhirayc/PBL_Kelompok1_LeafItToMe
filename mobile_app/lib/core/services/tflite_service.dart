import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';

import '../utils/disease_label_mapper.dart';

/// Menyimpan hasil prediksi model daun tomat.
class PredictionResult {
  final String label;
  final double confidence;
  final Map<String, double> allScores;
  final double? leafConfidence;

  const PredictionResult({
    required this.label,
    required this.confidence,
    required this.allScores,
    this.leafConfidence,
  });

  double get confidencePercentage => confidence * 100;

  /// Nama kelas untuk ditampilkan di UI.
  /// Label asli tetap dipertahankan untuk pencocokan data.
  String get displayLabel => DiseaseLabelMapper.displayName(label);
}

/// Mode normalisasi input.
enum NormalizationMode {
  zeroToOne,
  minusOneToOne,
  rawZeroTo255,
}

/// Error untuk gambar yang tidak lolos validasi Stage 1 atau pemeriksaan confidence.
class InvalidPlantImageException implements Exception {
  final String message;

  const InvalidPlantImageException(this.message);

  @override
  String toString() => message;
}

class TfliteService {
  TfliteService._internal();

  static final TfliteService instance = TfliteService._internal();

  // Model Stage 2 (Penyakit - 5 Kelas Asli)
  static const String _modelPath =
      'assets/models/leafittome_mobilenetv2.tflite';
  static const String _labelsPath = 'assets/models/labels.txt';

  // Model Stage 1 (Validator - Biner: Non-Leaf vs Tomato Leaf)
  static const String _validatorModelPath =
      'assets/models/leafittome_validator_mobilenetv2.tflite';
  static const String _validatorLabelsPath =
      'assets/models/leafittome_validator_labels.txt';

  static const int _inputSize = 224;

  /// Sakelar pengaman rollback: jika diatur false, sistem langsung
  /// menggunakan model penyakit tanpa melewati validator Stage 1.
  static const bool enableValidationStage = false;

  /// Ambang batas terkalibrasi untuk penerimaan daun tomat pada Stage 1.
  /// Berdasarkan optimasi cost-sensitive (w_FA = 3.5, w_FR = 1.0).
  static const double leafValidationThreshold = 0.70;

  /// Ambang batas keyakinan minimal untuk klasifikasi penyakit Stage 2.
  static const double confidenceThreshold = 0.60;

  Interpreter? _interpreter;
  Interpreter? _validatorInterpreter;
  List<String> _labels = [];
  List<String> _validatorLabels = [];
  bool _isInitialized = false;
  Future<void>? _initFuture;

  /// Model memiliki preprocess_input di dalam arsitekturnya.
  /// Karena itu input diberikan sebagai RGB float32 0–255.
  static const NormalizationMode normalizationMode =
      NormalizationMode.rawZeroTo255;

  bool get isInitialized => _isInitialized;

  List<String> get labels => List.unmodifiable(_labels);
  List<String> get validatorLabels => List.unmodifiable(_validatorLabels);

  Future<void> initModel() {
    if (_isInitialized && _interpreter != null) return Future.value();
    final existing = _initFuture;
    if (existing != null) return existing;

    final future = _performInitModel();
    _initFuture = future;
    return future.whenComplete(() {
      if (identical(_initFuture, future)) {
        _initFuture = null;
      }
    });
  }

  Future<void> _performInitModel() async {
    if (_isInitialized && _interpreter != null) return;

    Interpreter? loadedInterpreter;
    Interpreter? loadedValidatorInterpreter;

    try {
      // 1. Muat Model Penyakit (Stage 2)
      loadedInterpreter = await Interpreter.fromAsset(_modelPath);

      final rawLabels = await rootBundle.loadString(_labelsPath);
      final labels = rawLabels
          .split(RegExp(r'\r?\n'))
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty)
          .toList();

      if (labels.isEmpty) {
        throw Exception('File labels.txt tidak berisi label kelas.');
      }

      final inputTensor = loadedInterpreter.getInputTensor(0);
      final outputTensor = loadedInterpreter.getOutputTensor(0);

      final inputShape = inputTensor.shape;
      final outputShape = outputTensor.shape;

      if (inputTensor.type != TensorType.float32) {
        throw Exception(
          'Tipe input model ${inputTensor.type} tidak sesuai '
          'dengan preprocessing float32 pada service ini.',
        );
      }

      if (outputTensor.type != TensorType.float32) {
        throw Exception(
          'Tipe output model ${outputTensor.type} tidak didukung '
          'oleh service ini.',
        );
      }

      if (inputShape.length != 4 ||
          inputShape[0] != 1 ||
          inputShape[1] != _inputSize ||
          inputShape[2] != _inputSize ||
          inputShape[3] != 3) {
        throw Exception(
          'Bentuk input yang diharapkan [1, 224, 224, 3], '
          'tetapi didapat $inputShape.',
        );
      }

      if (outputShape.length != 2 ||
          outputShape[0] != 1 ||
          outputShape[1] <= 0) {
        throw Exception(
          'Bentuk output model tidak didukung: $outputShape.',
        );
      }

      if (labels.length != outputShape[1]) {
        throw Exception(
          'Jumlah label (${labels.length}) tidak sesuai '
          'dengan jumlah kelas output (${outputShape[1]}).',
        );
      }

      // 2. Muat Model Validator (Stage 1) jika diaktifkan
      List<String> validatorLabels = [];
      if (enableValidationStage) {
        try {
          loadedValidatorInterpreter =
              await Interpreter.fromAsset(_validatorModelPath);

          final rawValidatorLabels =
              await rootBundle.loadString(_validatorLabelsPath);
          validatorLabels = rawValidatorLabels
              .split(RegExp(r'\r?\n'))
              .map((line) => line.trim())
              .where((line) => line.isNotEmpty)
              .toList();

          if (kDebugMode) {
            debugPrint('=== Validator Stage 1 berhasil dimuat ===');
            debugPrint('Validator labels: $validatorLabels');
          }
        } catch (e) {
          if (kDebugMode) {
            debugPrint('Peringatan: Gagal memuat model validator Stage 1: $e');
            debugPrint('Sistem akan berjalan dengan mode fallback (Stage 2 saja).');
          }
        }
      }

      _interpreter = loadedInterpreter;
      _validatorInterpreter = loadedValidatorInterpreter;
      _labels = labels;
      _validatorLabels = validatorLabels;
      _isInitialized = true;

      if (kDebugMode) {
        debugPrint('=== Model LeafItToMe Two-Stage berhasil dimuat ===');
        debugPrint('Input shape: $inputShape');
        debugPrint('Input type: ${inputTensor.type}');
        debugPrint('Disease Output shape: $outputShape');
        debugPrint('Normalisasi input: $normalizationMode');
        debugPrint('Leaf Validation threshold: $leafValidationThreshold');
        debugPrint('Disease Confidence threshold: $confidenceThreshold');
        debugPrint('Labels: $_labels');
      }
    } catch (e, stackTrace) {
      loadedInterpreter?.close();
      loadedValidatorInterpreter?.close();
      _interpreter?.close();
      _validatorInterpreter?.close();

      _interpreter = null;
      _validatorInterpreter = null;
      _labels = [];
      _validatorLabels = [];
      _isInitialized = false;

      if (kDebugMode) {
        debugPrint('Gagal memuat model TFLite: $e');
        debugPrint('$stackTrace');
      }

      rethrow;
    }
  }

  Future<PredictionResult> predictImageFile(File imageFile) async {
    if (!await imageFile.exists()) {
      throw Exception('File gambar tidak ditemukan.');
    }

    final bytes = await imageFile.readAsBytes();
    return predictImageBytes(bytes);
  }

  Future<PredictionResult> predictImageBytes(
    Uint8List imageBytes,
  ) async {
    if (imageBytes.isEmpty) {
      throw Exception('File gambar kosong.');
    }

    if (!_isInitialized || _interpreter == null) {
      await initModel();
    }

    final img.Image orientedImage;
    try {
      final decodedImage = img.decodeImage(imageBytes);
      if (decodedImage == null) {
        throw const InvalidPlantImageException(
          'Gagal membaca gambar. Gunakan format gambar JPG/PNG yang valid.',
        );
      }
      orientedImage = img.bakeOrientation(decodedImage);
    } on InvalidPlantImageException {
      rethrow;
    } catch (_) {
      throw const InvalidPlantImageException(
        'Gagal memproses gambar. Pastikan file gambar tidak rusak atau korup.',
      );
    }

    double leafScore = 1.0;

    // --- STAGE 1: TOMATO LEAF VALIDATOR ---
    // Preprocessing Stage 1: Letterbox Padding to Square (menjaga aspect ratio untuk validasi morfologi daun)
    if (enableValidationStage && _validatorInterpreter != null) {
      final letterboxedImage = _letterboxResize(orientedImage);
      final validatorInputTensor = _buildInputTensor(letterboxedImage);

      final validatorOutputShape =
          _validatorInterpreter!.getOutputTensor(0).shape;
      final numValidatorClasses = validatorOutputShape[1];

      final validatorOutput = <List<double>>[
        List<double>.filled(numValidatorClasses, 0.0),
      ];

      _validatorInterpreter!.run(validatorInputTensor, validatorOutput);

      final valScores = validatorOutput[0];
      if (kDebugMode) {
        debugPrint('=== Stage 1: Leaf Validator Output ===');
        debugPrint('Skor validasi: $valScores');
      }

      // Output index 1 adalah tomato_leaf, index 0 adalah invalid_non_leaf
      if (numValidatorClasses >= 2) {
        leafScore = valScores[1];
        final nonLeafScore = valScores[0];

        if (leafScore < leafValidationThreshold || nonLeafScore >= 0.50) {
          if (kDebugMode) {
            debugPrint(
              'Stage 1 REJECTED: leafScore=$leafScore < $leafValidationThreshold (nonLeafScore=$nonLeafScore)',
            );
          }
          throw const InvalidPlantImageException(
            'Gambar tidak terdeteksi sebagai daun tomat. '
            'Silakan ambil atau pilih foto daun tomat yang jelas.',
          );
        }
      }
    }

    // --- STAGE 2: DISEASE CLASSIFIER ---
    // Preprocessing Stage 2: Direct Bilinear Resize (sesuai format pelatihan model penyakit asli di PlantVillage)
    final directResizedImage = img.copyResize(
      orientedImage,
      width: _inputSize,
      height: _inputSize,
      interpolation: img.Interpolation.linear,
    );
    final diseaseInputTensor = _buildInputTensor(directResizedImage);

    final interpreter = _interpreter!;
    final outputShape = interpreter.getOutputTensor(0).shape;
    final numClasses = outputShape[1];

    final outputTensor = <List<double>>[
      List<double>.filled(numClasses, 0.0),
    ];

    interpreter.run(diseaseInputTensor, outputTensor);

    final scores = outputTensor[0];

    if (scores.isEmpty || scores.any((score) => !score.isFinite)) {
      throw Exception(
        'Model menghasilkan skor prediksi yang tidak valid.',
      );
    }

    if (scores.any((score) => score < 0.0 || score > 1.0)) {
      throw Exception(
        'Output model berada di luar rentang probabilitas 0–1. '
        'Periksa kembali output model TFLite.',
      );
    }

    if (scores.length != _labels.length) {
      throw Exception(
        'Jumlah skor prediksi tidak sesuai dengan jumlah label.',
      );
    }

    final totalProbability = scores.fold<double>(
      0.0,
      (sum, score) => sum + score,
    );

    if (totalProbability < 0.98 || totalProbability > 1.02) {
      throw Exception(
        'Output model tidak menyerupai distribusi softmax '
        '(jumlah skor: $totalProbability).',
      );
    }

    var bestIndex = 0;
    var maxScore = scores[0];

    final allScores = <String, double>{};

    for (var i = 0; i < scores.length; i++) {
      allScores[_labels[i]] = scores[i];

      if (scores[i] > maxScore) {
        maxScore = scores[i];
        bestIndex = i;
      }
    }

    if (kDebugMode) {
      debugPrint('=== Prediksi LeafItToMe (Stage 2) ===');
      debugPrint('Leaf Confidence (Stage 1): ${(leafScore * 100).toStringAsFixed(2)}%');
      debugPrint('Skor mentah output: $scores');
      debugPrint('Semua skor: $allScores');
      debugPrint('Label asli: ${_labels[bestIndex]}');
      debugPrint(
        'Nama tampilan: '
        '${PredictionResult(
          label: _labels[bestIndex],
          confidence: maxScore,
          allScores: allScores,
        ).displayLabel}',
      );
      debugPrint(
        'Confidence: ${(maxScore * 100).toStringAsFixed(2)}%',
      );
    }

    if (maxScore < confidenceThreshold) {
      throw const InvalidPlantImageException(
        'Hasil prediksi kurang meyakinkan. '
        'Silakan gunakan foto daun tomat yang lebih jelas.',
      );
    }

    return PredictionResult(
      label: _labels[bestIndex],
      confidence: maxScore,
      allScores: allScores,
      leafConfidence: leafScore,
    );
  }

  /// Letterbox resize: menjaga aspect ratio asli dan memberi padding abu-abu netral (128, 128, 128)
  img.Image _letterboxResize(img.Image source) {
    final srcW = source.width;
    final srcH = source.height;

    final scale = math.min(_inputSize / srcW, _inputSize / srcH);
    final targetW = (srcW * scale).round();
    final targetH = (srcH * scale).round();

    final resized = img.copyResize(
      source,
      width: targetW,
      height: targetH,
      interpolation: img.Interpolation.linear,
    );

    final canvas = img.Image(
      width: _inputSize,
      height: _inputSize,
      numChannels: 3,
    );

    // Isi background dengan warna abu-abu netral (128, 128, 128)
    img.fill(canvas, color: img.ColorRgb8(128, 128, 128));

    final offsetX = (_inputSize - targetW) ~/ 2;
    final offsetY = (_inputSize - targetH) ~/ 2;

    img.compositeImage(
      canvas,
      resized,
      dstX: offsetX,
      dstY: offsetY,
    );

    return canvas;
  }

  /// Membentuk tensor RGB float32 dengan bentuk [1, 224, 224, 3].
  List<List<List<List<double>>>> _buildInputTensor(img.Image image) {
    return [
      List.generate(_inputSize, (y) {
        return List.generate(_inputSize, (x) {
          final pixel = image.getPixel(x, y);

          final r = pixel.r.toDouble();
          final g = pixel.g.toDouble();
          final b = pixel.b.toDouble();

          switch (normalizationMode) {
            case NormalizationMode.zeroToOne:
              return [r / 255.0, g / 255.0, b / 255.0];

            case NormalizationMode.minusOneToOne:
              return [
                (r / 127.5) - 1.0,
                (g / 127.5) - 1.0,
                (b / 127.5) - 1.0,
              ];

            case NormalizationMode.rawZeroTo255:
              return [r, g, b];
          }
        });
      }),
    ];
  }

  void dispose() {
    _interpreter?.close();
    _validatorInterpreter?.close();
    _interpreter = null;
    _validatorInterpreter = null;
    _labels = [];
    _validatorLabels = [];
    _isInitialized = false;
  }
}
