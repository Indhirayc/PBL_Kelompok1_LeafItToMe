import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/providers/database_providers.dart';
import '../../../../core/widgets/app_content_layout.dart';
import '../../../../core/widgets/app_feedback.dart';
import '../../../../core/widgets/marketplace_card.dart';
import '../../../../core/widgets/main_bottom_navigation.dart';
import '../../history/data/history_data.dart';
import '../../history/widgets/scanned_leaf_image.dart';

class HistoryRecord {
  const HistoryRecord({
    this.scanId,
    required this.plantId,
    required this.plantName,
    required this.disease,
    required this.date,
    this.accuracy = '',
    this.plantVariety = 'Solanum lycopersicum',
    this.diseaseScientificName = 'Early Blight • Alternaria solani',
    this.note = 'Tidak ada catatan tambahan.',
    this.userId = 'user-local',
    this.photoAssetPath,
    this.cloudImageUrl,
  });

  final String? scanId;
  final String plantId;
  final String plantName;
  final String disease;
  final String date;
  final String accuracy;
  final String plantVariety;
  final String diseaseScientificName;
  final String note;
  final String userId;
  final String? photoAssetPath;
  final String? cloudImageUrl;
}

class HistoryDetailPage extends ConsumerWidget {
  const HistoryDetailPage({super.key, required this.record});

  final HistoryRecord record;

  bool get _isHealthy {
    final diseaseName = record.disease.toLowerCase();

    return diseaseName == 'healthy' || diseaseName == 'sehat';
  }

  Future<void> _openMarketplace(BuildContext context) async {
    final Uri marketplaceUrl = Uri.parse(
      'https://www.tokopedia.com/search'
      '?st=product&q=bakterisida%20tembaga',
    );

    try {
      final bool launched = await launchUrl(
        marketplaceUrl,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && context.mounted) {
        _showMarketplaceError(context);
      }
    } catch (_) {
      if (context.mounted) {
        _showMarketplaceError(context);
      }
    }
  }

  void _showMarketplaceError(BuildContext context) {
    if (!context.mounted) {
      return;
    }

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Tautan marketplace tidak dapat dibuka.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
            context.pop();
          },
          icon: Icon(
            Icons.arrow_back_ios_new_rounded,
            color: colorScheme.onSurface,
            size: 20,
          ),
        ),
        titleSpacing: 0,
        title: Text(
          'Detail Riwayat',
          style: TextStyle(
            color: colorScheme.onSurface,
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: AppContentLayout(
        child: SafeArea(
          top: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
            children: [
              _ScannedLeafPhotoCard(record: record, isHealthy: _isHealthy),
              const SizedBox(height: 12),
              _DetectionResultCard(record: record, isHealthy: _isHealthy),
              const SizedBox(height: 12),
              _TreatmentCard(isHealthy: _isHealthy),
              const SizedBox(height: 12),
              if (!_isHealthy) ...[
                _MarketplaceSection(
                  onMarketplacePressed: () {
                    _openMarketplace(context);
                  },
                ),
                const SizedBox(height: 12),
              ],
              if (record.note.isNotEmpty &&
                  record.note != 'Tidak ada catatan tambahan.')
                _NoteCard(note: record.note),
              if (record.scanId != null && record.scanId!.trim().isNotEmpty) ...[
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  key: const Key('deleteScanHistoryButton'),
                  onPressed: () => _showDeleteOptionsDialog(context, ref),
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    color: colorScheme.error,
                  ),
                  label: Text(
                    'Hapus Riwayat Scan',
                    style: TextStyle(
                      color: colorScheme.error,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(double.infinity, 48),
                    side: BorderSide(
                      color: colorScheme.error.withValues(alpha: 0.5),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      bottomNavigationBar: const MainBottomNavigation(currentIndex: 2),
    );
  }

  Future<void> _showDeleteOptionsDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final scanId = record.scanId?.trim();
    if (scanId == null || scanId.isEmpty) return;

    final theme = Theme.of(context);
    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Hapus Riwayat Scan'),
        content: const Text(
          'Pilih cara penghapusan riwayat ini:\n\n'
          '• Hapus Lokal: hanya menghapus dari perangkat ini. Data yang sudah tersinkron tetap aman di server dan dapat dipulihkan saat login ulang.\n'
          '• Hapus Permanen: menghapus riwayat dari perangkat dan server.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Batal'),
          ),
          TextButton(
            key: const Key('deleteLocalOnlyButton'),
            onPressed: () => Navigator.of(dialogContext).pop('local'),
            child: const Text('Hapus Lokal'),
          ),
          TextButton(
            key: const Key('deletePermanentButton'),
            onPressed: () => Navigator.of(dialogContext).pop('permanent'),
            child: Text(
              'Hapus Permanen',
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        ],
      ),
    );
    if (choice == null || !context.mounted) return;

    final scanRepo = ref.read(scanRepositoryProvider);
    if (choice == 'permanent') {
      await scanRepo.deleteScanPermanently(scanId, userId: record.userId);
    } else {
      await scanRepo.deleteScanLocally(scanId, userId: record.userId);
    }
    HistoryData.removeRecord(scanId, userId: record.userId);
    ref.read(syncRevisionProvider.notifier).bump();

    if (!context.mounted) return;
    AppFeedback.showSuccess(
      context,
      choice == 'permanent'
          ? 'Riwayat scan dihapus permanen.'
          : 'Riwayat scan dihapus dari perangkat ini.',
    );
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      GoRouter.maybeOf(context)?.goNamed('history');
    }
  }
}

class _ScannedLeafPhotoCard extends StatelessWidget {
  const _ScannedLeafPhotoCard({
    required this.record,
    required this.isHealthy,
  });

  final HistoryRecord record;
  final bool isHealthy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      width: double.infinity,
      height: 220,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: isDark ? colorScheme.surface : const Color(0xFFE8F0E9),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: ScannedLeafImage(
              scanId: record.scanId,
              cloudImageUrl: record.cloudImageUrl,
              localPath: record.photoAssetPath,
              height: 220,
              width: double.infinity,
              fit: BoxFit.cover,
              isHealthy: isHealthy,
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: 80,
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.black.withValues(alpha: 0.65),
                    Colors.black.withValues(alpha: 0.25),
                    Colors.transparent,
                  ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
            ),
          ),
          Positioned(
            top: 14,
            left: 16,
            right: 16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  record.plantName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    shadows: [
                      Shadow(
                        color: Colors.black54,
                        blurRadius: 4,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  record.date,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.9),
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    shadows: const [
                      Shadow(
                        color: Colors.black54,
                        blurRadius: 4,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}


class _DetectionResultCard extends StatelessWidget {
  const _DetectionResultCard({required this.record, required this.isHealthy});

  final HistoryRecord record;
  final bool isHealthy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final Color resultColor =
        isHealthy ? colorScheme.primary : colorScheme.error;
    final Color badgeBgColor = isHealthy
        ? (isDark
            ? colorScheme.primary.withValues(alpha: 0.18)
            : const Color(0xFFEAF6E7))
        : (isDark
            ? colorScheme.error.withValues(alpha: 0.18)
            : const Color(0xFFFFE8E4));

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Hasil Deteksi',
                  style: TextStyle(
                    color: colorScheme.onSurface,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: badgeBgColor,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: resultColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      isHealthy ? 'SEHAT' : 'PERLU PERAWATAN',
                      style: TextStyle(
                        color: resultColor,
                        fontSize: 8,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            record.disease,
            style: TextStyle(
              color: resultColor,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            isHealthy
                ? 'Tidak ditemukan indikasi penyakit'
                : record.diseaseScientificName,
            style: TextStyle(
              color: colorScheme.onSurfaceVariant,
              fontSize: 10,
            ),
          ),
        ],
      ),
    );
  }
}

class _TreatmentCard extends StatelessWidget {
  const _TreatmentCard({required this.isHealthy});

  final bool isHealthy;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final List<String> treatments = isHealthy
        ? const [
            'Lanjutkan penyiraman tanaman secara teratur.',
            'Pastikan tanaman mendapatkan sinar matahari yang cukup.',
            'Lakukan pemeriksaan daun secara berkala.',
          ]
        : const [
            'Pangkas daun yang menunjukkan bercak.',
            'Hindari menyiram langsung ke permukaan daun.',
            'Periksa kembali kondisi tanaman dalam 3 hari.',
          ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Saran Penanganan',
            style: TextStyle(
              color: colorScheme.onSurface,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          for (int index = 0; index < treatments.length; index++)
            _TreatmentItem(
              number: index + 1,
              text: treatments[index],
              showBottomSpacing: index != treatments.length - 1,
            ),
        ],
      ),
    );
  }
}

class _TreatmentItem extends StatelessWidget {
  const _TreatmentItem({
    required this.number,
    required this.text,
    required this.showBottomSpacing,
  });

  final int number;
  final String text;
  final bool showBottomSpacing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Padding(
      padding: EdgeInsets.only(bottom: showBottomSpacing ? 12 : 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 20,
            height: 20,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isDark
                  ? colorScheme.primary.withValues(alpha: 0.18)
                  : const Color(0xFFDCEFD9),
              shape: BoxShape.circle,
            ),
            child: Text(
              '$number',
              style: TextStyle(
                color: colorScheme.primary,
                fontSize: 9,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                text,
                style: TextStyle(
                  color: colorScheme.onSurface,
                  fontSize: 11,
                  height: 1.4,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MarketplaceSection extends StatelessWidget {
  const _MarketplaceSection({required this.onMarketplacePressed});

  final VoidCallback onMarketplacePressed;

  @override
  Widget build(BuildContext context) {
    return MarketplaceCard(
      description:
          'Temukan produk pendukung yang sesuai melalui marketplace. '
          'Periksa kembali informasi dan petunjuk penggunaan produk sebelum '
          'membeli.',
      onPressed: onMarketplacePressed,
    );
  }
}

class _NoteCard extends StatelessWidget {
  const _NoteCard({required this.note});

  final String note;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.notes_rounded,
                color: colorScheme.primary,
                size: 18,
              ),
              const SizedBox(width: 8),
              Text(
                'Catatan Pemeriksaan',
                style: TextStyle(
                  color: colorScheme.onSurface,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Text(
            note,
            style: TextStyle(
              color: colorScheme.onSurfaceVariant,
              fontSize: 11,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}
