import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_breakpoints.dart';
import '../../../../core/widgets/app_content_layout.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/main_bottom_navigation.dart';
import '../../detection/presentation/pages/data_inspection_page.dart';
import '../../history/data/history_data.dart' hide HistoryRecord;
import '../../history/widgets/scanned_leaf_image.dart';
import '../../../../data/models/scan_record_model.dart';
import '../models/plant.dart';
import '../providers/plant_provider.dart';
import 'history_detail_page.dart';

class _HistoryPreview {
  const _HistoryPreview({
    required this.id,
    required this.disease,
    required this.scannedAt,
    required this.formattedDate,
    required this.note,
    required this.isHealthy,
    this.photoAssetPath,
    this.cloudImageUrl,
  });

  final String id;
  final String disease;
  final DateTime scannedAt;
  final String formattedDate;
  final String note;
  final bool isHealthy;
  final String? photoAssetPath;
  final String? cloudImageUrl;
}

class PlantDetailPage extends ConsumerWidget {
  const PlantDetailPage({super.key, required this.plantId});

  final String plantId;

  List<_HistoryPreview> _historiesFor(List<ScanRecordModel> scans) {
    final sortedScans = List<ScanRecordModel>.from(scans)
      ..sort((a, b) => b.scannedAt.compareTo(a.scannedAt));

    return sortedScans
        .map(
          (scan) => _HistoryPreview(
            id: scan.id,
            disease: scan.diseaseName,
            scannedAt: scan.scannedAt,
            formattedDate: formatHistoryDateTime(scan.scannedAt),
            note: scan.notes ?? 'Tidak ada catatan tambahan.',
            isHealthy: HistoryData.isHealthyName(scan.diseaseName),
            photoAssetPath: scan.localImagePath,
            cloudImageUrl: scan.cloudImageUrl,
          ),
        )
        .toList();
  }

  void _showDeleteDialog(BuildContext context, WidgetRef ref, Plant plant) {
    final colorScheme = Theme.of(context).colorScheme;
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: colorScheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Text(
            'Hapus Tanaman',
            style: TextStyle(
              color: colorScheme.onSurface,
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          content: Text(
            "Apakah Anda yakin ingin menghapus '${plant.name}'?",
            style: TextStyle(
              color: colorScheme.onSurfaceVariant,
              fontSize: 14,
              height: 1.5,
            ),
          ),
          actions: [
            AppButton(
              label: 'Batal',
              width: null,
              height: 50,
              variant: AppButtonVariant.secondary,
              onPressed: () {
                Navigator.pop(dialogContext);
              },
            ),
            AppButton(
              label: 'Hapus',
              width: null,
              height: 50,
              variant: AppButtonVariant.destructive,
              onPressed: () async {
                Navigator.pop(dialogContext);
                await ref.read(plantProvider.notifier).deletePlant(plant.id);
                if (context.mounted) {
                  context.goNamed('plants');
                }
              },
            ),
          ],
        );
      },
    );
  }

  Widget _buildPlantAvatar(
    BuildContext context,
    Plant plant, {
    double size = 58,
  }) {
    if (plant.imagePath != null && File(plant.imagePath!).existsSync()) {
      return Container(
        width: size,
        height: size,
        clipBehavior: Clip.antiAlias,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
        ),
        child: Image.file(
          File(plant.imagePath!),
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) =>
              _buildDefaultPlantAvatar(context, size: size),
        ),
      );
    }
    return _buildDefaultPlantAvatar(context, size: size);
  }

  Widget _buildDefaultPlantAvatar(BuildContext context, {double size = 58}) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: isDark
            ? colorScheme.primary.withValues(alpha: 0.18)
            : const Color(0xFFDCEFD9),
        shape: BoxShape.circle,
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(
            Icons.eco_rounded,
            color: colorScheme.primary,
            size: size * 0.55,
          ),
          Positioned(
            right: size * 0.28,
            bottom: size * 0.25,
            child: Container(
              width: size * 0.18,
              height: size * 0.18,
              decoration: BoxDecoration(
                color: colorScheme.error,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHistoryItem(
    BuildContext context, {
    String? scanId,
    required String title,
    required String date,
    required bool isHealthy,
    required VoidCallback onTap,
    String? photoAssetPath,
    String? cloudImageUrl,
  }) {
    final colorScheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          splashColor: colorScheme.primary.withValues(alpha: 0.08),
          highlightColor: colorScheme.primary.withValues(alpha: 0.04),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colorScheme.outlineVariant),
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: ScannedLeafImage(
                      scanId: scanId,
                      cloudImageUrl: cloudImageUrl,
                      localPath: photoAssetPath,
                      width: 48,
                      height: 48,
                      fit: BoxFit.cover,
                      isHealthy: isHealthy,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        date,
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  color: colorScheme.onSurfaceVariant,
                  size: 22,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyHistory(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        children: [
          Icon(
            Icons.history_rounded,
            color: colorScheme.onSurfaceVariant,
            size: 38,
          ),
          const SizedBox(height: 10),
          Text(
            'Belum ada riwayat pemeriksaan',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colorScheme.onSurface,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            'Lakukan scan daun untuk menambahkan riwayat pemeriksaan.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colorScheme.onSurfaceVariant,
              fontSize: 11,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  void _openHistoryDetail(
    BuildContext context, {
    required Plant plant,
    required _HistoryPreview history,
  }) {
    context.pushNamed(
      'history-detail',
      extra: HistoryRecord(
        scanId: history.id,
        plantId: plant.id,
        plantName: plant.name,
        disease: history.disease,
        date: history.formattedDate,
        accuracy: '',
        note: history.note,
        userId: plant.userId,
        photoAssetPath: history.photoAssetPath,
        cloudImageUrl: history.cloudImageUrl,
      ),
    );
  }

  void _openAllHistory(BuildContext context, Plant plant) {
    context.pushNamed(
      'history',
      extra: HistoryPlant(
        id: plant.id,
        name: plant.name,
        location: plant.location,
        userId: plant.userId,
        imagePath: plant.imagePath,
      ),
    );
  }

  void _openInspectionForm(BuildContext context, Plant plant) {
    context.pushNamed(
      'data-inspection',
      extra: InspectionPlant(
        name: plant.name,
        id: plant.id,
        location: plant.location,
        imagePath: plant.imagePath,
      ),
    );
  }

  Widget _buildPlantInformationCard(BuildContext context, Plant plant) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      key: const Key('plantInformationCard'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? colorScheme.surface : const Color(0xFFE8F5E9),
        borderRadius: BorderRadius.circular(20),
        border: isDark ? Border.all(color: colorScheme.outlineVariant) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildPlantAvatar(context, plant, size: 60),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      plant.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      plant.location,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? colorScheme.primary.withValues(alpha: 0.18)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        plant.status,
                        style: TextStyle(
                          color: colorScheme.primary,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Material(
                color: colorScheme.surface,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  key: const Key('editProfileCardButton'),
                  onTap: () {
                    context.pushNamed(
                      'edit-plant',
                      pathParameters: {'plantId': plant.id},
                    );
                  },
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isDark
                            ? colorScheme.outlineVariant
                            : const Color(0xFFC8E6C9),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.edit_outlined,
                          size: 14,
                          color: colorScheme.primary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Edit',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            'Ditanam ${plant.plantedDate}',
            style: TextStyle(
              fontSize: 12,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          AppButton(
            key: const Key('scanPlantButton'),
            label: 'Scan Daun',
            height: 48,
            onPressed: () => _openInspectionForm(context, plant),
          ),
        ],
      ),
    );
  }

  Widget _buildHistorySection(
    BuildContext context, {
    required WidgetRef ref,
    required Plant plant,
    required AsyncValue<List<_HistoryPreview>> historiesAsync,
  }) {
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Riwayat Pemeriksaan',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: colorScheme.onSurface,
                ),
              ),
            ),
            if (historiesAsync.value?.isNotEmpty ?? false)
              TextButton(
                key: const Key('viewAllHistoryButton'),
                onPressed: () => _openAllHistory(context, plant),
                style: TextButton.styleFrom(
                  foregroundColor: colorScheme.primary,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  minimumSize: const Size(0, 36),
                  tapTargetSize: MaterialTapTargetSize.padded,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
                child: const Text(
                  'Lihat Semua',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        historiesAsync.when(
          data: (histories) {
            final recentHistories = histories.take(3);
            if (histories.isEmpty) {
              return _buildEmptyHistory(context);
            }
            return Column(
              children: recentHistories.map((history) {
                return _buildHistoryItem(
                  context,
                  scanId: history.id,
                  title: history.disease,
                  date: history.formattedDate,
                  isHealthy: history.isHealthy,
                  photoAssetPath: history.photoAssetPath,
                  cloudImageUrl: history.cloudImageUrl,
                  onTap: () => _openHistoryDetail(
                    context,
                    plant: plant,
                    history: history,
                  ),
                );
              }).toList(),
            );
          },
          loading: () => const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(),
            ),
          ),
          error: (error, stackTrace) => Column(
            children: [
              const Text('Riwayat pemeriksaan belum dapat dimuat.'),
              TextButton(
                onPressed: () =>
                    ref.invalidate(plantScanHistoryProvider(plant.id)),
                child: const Text('Coba Lagi'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plantsAsync = ref.watch(plantProvider);
    return plantsAsync.when(
      loading: () => _buildUnavailablePage(
        context,
        message: 'Memuat data tanaman...',
        loading: true,
      ),
      error: (error, stackTrace) => _buildUnavailablePage(
        context,
        message: 'Data tanaman belum dapat dimuat.',
        onRetry: () => ref.read(plantProvider.notifier).refreshPlants(),
      ),
      data: (plants) {
        final plant = ref.watch(plantByIdProvider(plantId));
        if (plant == null) {
          return _buildUnavailablePage(
            context,
            message: 'Data tanaman tidak ditemukan',
            onBack: () => context.goNamed('plants'),
          );
        }

        final historiesAsync = ref
            .watch(plantScanHistoryProvider(plant.id))
            .whenData(_historiesFor);
        return _buildPlantDetail(context, ref, plant, historiesAsync);
      },
    );
  }

  Widget _buildUnavailablePage(
    BuildContext context, {
    required String message,
    bool loading = false,
    VoidCallback? onRetry,
    VoidCallback? onBack,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        toolbarHeight: 56,
        leading: IconButton(
          tooltip: 'Kembali',
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.goNamed('plants');
            }
          },
          icon: Icon(
            Icons.arrow_back_ios_new_rounded,
            color: colorScheme.onSurface,
            size: 20,
          ),
        ),
        title: Text(
          'Detail Tanaman',
          style: TextStyle(
            color: colorScheme.onSurface,
            fontWeight: FontWeight.bold,
            fontSize: 20,
          ),
        ),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (loading)
                CircularProgressIndicator(color: colorScheme.primary)
              else
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: colorScheme.onSurfaceVariant,
                    fontSize: 14,
                  ),
                ),
              if (loading) ...[
                const SizedBox(height: 16),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: colorScheme.onSurfaceVariant,
                    fontSize: 14,
                  ),
                ),
              ],
              if (onRetry != null) ...[
                const SizedBox(height: 12),
                TextButton(onPressed: onRetry, child: const Text('Coba Lagi')),
              ],
              if (onBack != null) ...[
                const SizedBox(height: 16),
                AppButton(
                  label: 'Kembali ke Tanamanku',
                  onPressed: onBack,
                  width: 220,
                ),
              ],
            ],
          ),
        ),
      ),
      bottomNavigationBar: const MainBottomNavigation(currentIndex: 2),
    );
  }

  Widget _buildPlantDetail(
    BuildContext context,
    WidgetRef ref,
    Plant plant,
    AsyncValue<List<_HistoryPreview>> historiesAsync,
  ) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        toolbarHeight: 56,
        leading: IconButton(
          tooltip: 'Kembali',
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.goNamed('plants');
            }
          },
          icon: Icon(
            Icons.arrow_back_ios_new_rounded,
            color: colorScheme.onSurface,
            size: 20,
          ),
        ),
        title: Text(
          'Detail Tanaman',
          style: TextStyle(
            color: colorScheme.onSurface,
            fontWeight: FontWeight.bold,
            fontSize: 20,
          ),
        ),
        centerTitle: false,
        titleSpacing: 0,
        actions: [
          IconButton(
            key: const Key('editPlantButton'),
            tooltip: 'Edit Profil Tanaman',
            onPressed: () {
              context.pushNamed(
                'edit-plant',
                pathParameters: {'plantId': plant.id},
              );
            },
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            splashRadius: 22,
            color: colorScheme.primary,
            icon: const Icon(Icons.edit_outlined, size: 22),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: IconButton(
              tooltip: 'Hapus Tanaman',
              onPressed: () {
                _showDeleteDialog(context, ref, plant);
              },
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              splashRadius: 22,
              color: colorScheme.error,
              icon: const Icon(Icons.delete_outline_rounded, size: 22),
            ),
          ),
        ],
      ),
      body: AppContentLayout(
        alignment: Alignment.topCenter,
        child: SafeArea(
          top: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isTablet = constraints.maxWidth >= AppBreakpoints.tablet;
              final plantInformation = _buildPlantInformationCard(
                context,
                plant,
              );
              final historySection = _buildHistorySection(
                context,
                ref: ref,
                plant: plant,
                historiesAsync: historiesAsync,
              );

              if (isTablet) {
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: (constraints.maxWidth - 64) / 2,
                        child: plantInformation,
                      ),
                      const SizedBox(width: 24),
                      SizedBox(
                        width: (constraints.maxWidth - 64) / 2,
                        child: historySection,
                      ),
                    ],
                  ),
                );
              }

              return ListView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
                children: [
                  plantInformation,
                  const SizedBox(height: 24),
                  historySection,
                ],
              );
            },
          ),
        ),
      ),
      bottomNavigationBar: const MainBottomNavigation(currentIndex: 2),
    );
  }
}
