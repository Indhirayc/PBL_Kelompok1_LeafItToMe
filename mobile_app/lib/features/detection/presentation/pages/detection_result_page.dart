import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/widgets/app_content_layout.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_detail_app_bar.dart';
import '../../../../core/utils/disease_label_mapper.dart';
import '../../../../core/utils/scan_photo_storage.dart';
import '../../../../core/providers/database_providers.dart';
import '../../../../data/models/scan_record_model.dart';
import 'photo_preview_page.dart';
import '../../../history/data/history_data.dart';
import '../../../plants/providers/plant_provider.dart';
import '../widgets/plant_context_card.dart';

class DetectionResultPage extends ConsumerStatefulWidget {
  const DetectionResultPage({super.key, required this.selection});

  final InspectionPhotoSelection selection;

  @override
  ConsumerState<DetectionResultPage> createState() =>
      _DetectionResultPageState();
}

class _DetectionResultPageState extends ConsumerState<DetectionResultPage> {
  HistoryRecord? _detectionRecord;

  bool get _hasPrediction => widget.selection.predictionResult != null;

  @override
  void initState() {
    super.initState();

    // Jangan membuat riwayat atau hasil palsu jika prediksi tidak tersedia.
    final prediction = widget.selection.predictionResult;

    if (prediction == null) {
      return;
    }

    final draft = widget.selection.draft;
    final diseaseLabel = prediction.label;
    final isHealthyClass = DiseaseLabelMapper.isHealthy(diseaseLabel);

    final confidenceScore = prediction.confidencePercentage.round().clamp(
      0,
      100,
    );

    _detectionRecord = HistoryRecord(
      id: 'DET-${DateTime.now().microsecondsSinceEpoch}',
      plantId: draft.plant.id,
      diseaseName: DiseaseLabelMapper.canonicalName(diseaseLabel),
      latinName: DiseaseLabelMapper.latinName(diseaseLabel),
      date: draft.inspectionDate,
      accuracy: confidenceScore,
      isHealthy: isHealthyClass,
      note: draft.note,
      isSynced: false,
      plantName: draft.plant.name,
      plantLocation: draft.plant.location,
      userId: ref.read(currentUserIdProvider),
      photoAssetPath:
          widget.selection.imageFile?.path ??
          InspectionPhotoSelection.sampleImageAsset,
      photoSource: widget.selection.source,
    );

    // Hindari menambahkan record ketika prediksi tidak tersedia.
    HistoryData.records.add(_detectionRecord!);
    unawaited(_persistDetection());
  }

  Future<void> _persistDetection() async {
    final prediction = widget.selection.predictionResult;
    final record = _detectionRecord;
    if (prediction == null || record == null) {
      return;
    }

    try {
      final draft = widget.selection.draft;
      final rawPath = widget.selection.imageFile?.path ?? '';
      final persistedPath = rawPath.isEmpty
          ? ''
          : await ScanPhotoStorage.persistIfNeeded(
              rawPath,
              scanId: record.id,
            );
      if (persistedPath.isNotEmpty && persistedPath != record.photoAssetPath) {
        final updatedRecord = HistoryRecord(
          id: record.id,
          plantId: record.plantId,
          diseaseName: record.diseaseName,
          latinName: record.latinName,
          date: record.date,
          accuracy: record.accuracy,
          isHealthy: record.isHealthy,
          note: record.note,
          isSynced: record.isSynced,
          plantName: record.plantName,
          plantLocation: record.plantLocation,
          userId: record.userId,
          photoAssetPath: persistedPath,
          cloudImageUrl: record.cloudImageUrl,
          photoSource: record.photoSource,
        );
        final idx = HistoryData.records.indexWhere((r) => r.id == record.id);
        if (idx != -1) {
          HistoryData.records[idx] = updatedRecord;
        }
        _detectionRecord = updatedRecord;
      }

      await ref
          .read(scanRepositoryProvider)
          .saveScanResult(
            ScanRecordModel(
              id: record.id,
              userId: record.userId,
              diseaseName: DiseaseLabelMapper.canonicalName(prediction.label),
              confidence: prediction.confidence,
              localImagePath: persistedPath,
              notes: draft.note.isEmpty ? null : draft.note,
              scannedAt: draft.inspectionDate,
              isSynced: false,
              plantId: draft.plant.id,
              plantName: draft.plant.name,
              plantLocation: draft.plant.location,
            ),
          );
      if (mounted) {
        ref.invalidate(plantScanHistoryProvider(draft.plant.id));
        ref.invalidate(plantProvider);
        ref.invalidate(plantActivityStatsProvider);
      }
    } catch (_) {
      // Offline atau penyimpanan belum siap: riwayat sesi tetap tersedia.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_hasPrediction || _detectionRecord == null) {
      return _buildMissingPredictionPage(context);
    }

    final prediction = widget.selection.predictionResult!;
    final diseaseLabel = prediction.label;

    final isHealthyClass = DiseaseLabelMapper.isHealthy(diseaseLabel);

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppDetailAppBar(
        title: 'Hasil Deteksi',
        onBack: () => context.pop(),
      ),
      body: AppContentLayout(
        alignment: Alignment.topCenter,
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: Column(
                    children: [
                      _buildResultPhoto(),
                      const SizedBox(height: 20),
                      InspectionPlantContextCard(
                        name: widget.selection.draft.plant.name,
                        location: widget.selection.draft.plant.location,
                        dateTime: widget.selection.draft.inspectionDate,
                      ),
                      const SizedBox(height: 18),
                      _buildDiseaseCard(diseaseLabel, isHealthyClass),
                      const SizedBox(height: 12),
                      AppButton(
                        key: const Key('treatmentButton'),
                        label: isHealthyClass
                            ? 'Lihat Panduan Perawatan ›'
                            : 'Lihat Penanganan ›',
                        onPressed: () => context.pushNamed(
                          'treatment-recommendation',
                          extra: _detectionRecord!,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Prediksi diproses secara lokal. Hasil merupakan '
                        'estimasi model, bukan diagnosis profesional.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: colorScheme.onSurfaceVariant,
                          fontSize: 10,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

  /// Halaman pengaman jika hasil model belum tersedia.
  Widget _buildMissingPredictionPage(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppDetailAppBar(
        title: 'Hasil Deteksi',
        onBack: () => context.pop(),
      ),
      body: AppContentLayout(
        child: SafeArea(
          top: false,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          size: 56,
                          color: isDark
                              ? const Color(0xFFFFB74D)
                              : const Color(0xFFB7791F),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Hasil prediksi belum tersedia',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: colorScheme.onSurface,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Silakan kembali dan jalankan deteksi '
                          'pada gambar daun tomat terlebih dahulu.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: colorScheme.onSurfaceVariant,
                            fontSize: 13,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 20),
                        AppButton(
                          label: 'Kembali',
                          onPressed: () => context.pop(),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        }

  Widget _buildResultPhoto() {
    final imageFile = widget.selection.imageFile;

    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: imageFile != null
          ? Image.file(
              imageFile,
              height: 280,
              width: double.infinity,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) {
                return _buildImageError();
              },
            )
          : Image.asset(
              InspectionPhotoSelection.sampleImageAsset,
              height: 280,
              width: double.infinity,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) {
                return _buildImageError();
              },
            ),
    );
  }

  Widget _buildImageError() {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      height: 280,
      width: double.infinity,
      color: isDark ? colorScheme.surface : const Color(0xFFEEF6E8),
      alignment: Alignment.center,
      child: Icon(
        Icons.broken_image_outlined,
        size: 48,
        color: colorScheme.onSurfaceVariant,
      ),
    );
  }

  Widget _buildDiseaseCard(String diseaseName, bool isHealthy) {
    final displayName = _getDisplayName(diseaseName);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final statusColor = isHealthy ? colorScheme.primary : colorScheme.error;

    final statusBackground = isHealthy
        ? (isDark
            ? colorScheme.primary.withValues(alpha: 0.2)
            : const Color(0xFFEEF6E8))
        : (isDark
            ? colorScheme.error.withValues(alpha: 0.2)
            : const Color(0xFFFFE6E2));

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: statusBackground,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isHealthy
                      ? Icons.check_circle_outline
                      : Icons.warning_amber_rounded,
                  color: statusColor,
                  size: 15,
                ),
                const SizedBox(width: 6),
                Text(
                  isHealthy ? 'Daun Sehat' : 'Penyakit Terdeteksi',
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            displayName,
            style: TextStyle(
              color: colorScheme.onSurface,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isDark
                  ? colorScheme.primary.withValues(alpha: 0.14)
                  : const Color(0xFFEEF6E8),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Catatan Model',
                  style: TextStyle(
                    color: colorScheme.onSurface,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                _SymptomItem(
                  text: isHealthy
                      ? 'Model mengklasifikasikan gambar sebagai daun sehat.'
                      : 'Model mengklasifikasikan gambar sebagai $displayName.',
                ),
                const SizedBox(height: 4),
                const _SymptomItem(
                  text:
                      'Hasil merupakan prediksi model dan perlu '
                      'diperiksa kembali jika gejala tidak sesuai.',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _getDisplayName(String label) {
    return DiseaseLabelMapper.detectionDisplayName(label);
  }
}

class _SymptomItem extends StatelessWidget {
  const _SymptomItem({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final itemColor = theme.brightness == Brightness.dark
        ? theme.colorScheme.onSurfaceVariant
        : const Color(0xFF477254);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '• ',
          style: TextStyle(color: itemColor, fontSize: 11),
        ),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              color: itemColor,
              fontSize: 10,
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }
}
