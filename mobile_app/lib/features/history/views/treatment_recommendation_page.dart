import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/widgets/app_content_layout.dart';
import '../../../core/widgets/app_detail_app_bar.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/marketplace_card.dart';
import '../../../core/utils/disease_label_mapper.dart';
import '../../guide/data/guide_data.dart';
import '../data/history_data.dart';
import '../widgets/scanned_leaf_image.dart';

class TreatmentRecommendationPage extends StatelessWidget {
  const TreatmentRecommendationPage({super.key, required this.record});

  final HistoryRecord record;

  Future<void> _openMarketplace(BuildContext context, String keyword) async {
    final encodedKeyword = Uri.encodeComponent(keyword);
    final url = Uri.parse(
      'https://shopee.co.id/search?keyword=$encodedKeyword',
    );

    try {
      final launched = await launchUrl(
        url,
        mode: LaunchMode.externalApplication,
      );

      if (!launched && context.mounted) {
        _showMarketplaceFallback(context);
      }
    } catch (_) {
      if (context.mounted) {
        _showMarketplaceFallback(context);
      }
    }
  }

  void _showMarketplaceFallback(BuildContext context) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text(
          'Tautan marketplace produk penanganan tidak dapat dibuka.',
        ),
        backgroundColor: Theme.of(context).colorScheme.primary,
      ),
    );
  }

  DiseaseModel? _guideDiseaseFor(String detectedDisease) {
    for (final guideDisease in GuideData.diseases) {
      if (DiseaseLabelMapper.matches(detectedDisease, guideDisease.name)) {
        return guideDisease;
      }
    }

    return null;
  }

  void _openDiseaseDetails(BuildContext context) {
    if (HistoryData.isHealthyName(record.diseaseName)) {
      context.pushNamed('guide-detail', extra: 2);
      return;
    }

    final guideDisease = _guideDiseaseFor(record.diseaseName);

    if (guideDisease == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Detail penyakit belum tersedia.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      return;
    }

    context.pushNamed('disease-detail', extra: guideDisease);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final bottomSafeArea = MediaQuery.viewPaddingOf(context).bottom;
    final HistoryPlant? plant = HistoryData.plantById(
      record.plantId,
      userId: record.userId,
    );

    final selectedPlant =
        plant ??
        HistoryPlant(
          id: record.plantId,
          name: record.plantName ?? 'Tanaman Tomat',
          location: record.plantLocation ?? '',
          userId: record.userId,
        );

    // byDisease sekarang menerima label ML seperti Leaf_Mold.
    final HistoryDisease? disease = HistoryData.byDisease(record.diseaseName);

    final bool isHealthy =
        record.isHealthy || HistoryData.isHealthyName(record.diseaseName);

    final List<String> treatments = disease?.treatments ?? const [];

    final List<String> preventions = disease?.preventions ?? const [];

    final String plantLabel = record.plantName ?? plant?.name ?? 'Tanaman Tomat';

    final String displayName = HistoryData.displayDiseaseName(
      record.diseaseName,
    );

    final String treatmentEmptyMessage = isHealthy
        ? 'Daun terdeteksi sehat. Lanjutkan perawatan rutin.'
        : 'Rekomendasi penanganan untuk penyakit ini belum tersedia.';

    final String preventionEmptyMessage = isHealthy
        ? 'Pertahankan perawatan rutin dan pantau kondisi daun.'
        : 'Rekomendasi pencegahan untuk penyakit ini belum tersedia.';

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppDetailAppBar(
        title: 'Rekomendasi Penanganan',
        fallbackRoute: 'history',
        fallbackExtra: selectedPlant,
      ),
      body: AppContentLayout(
        child: SafeArea(
          top: false,
          child: ListView(
            padding: EdgeInsets.fromLTRB(20, 8, 20, bottomSafeArea + 24),
            children: [
                    _buildImageHeader(
                      context,
                      plantLabel,
                      disease,
                      isHealthy,
                    ),
                    const SizedBox(height: 16),
                    _buildContextCard(
                      context,
                      plantLabel,
                      displayName,
                      disease,
                      isHealthy,
                    ),
                    const SizedBox(height: 22),
                    Text(
                      isHealthy ? 'Perawatan Harian' : 'Penanganan Awal',
                      style: TextStyle(
                        color: colorScheme.onSurface,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _buildNumberedCard(
                      context,
                      treatments,
                      emptyMessage: treatmentEmptyMessage,
                    ),
                    const SizedBox(height: 22),
                    Text(
                      isHealthy ? 'Pencegahan Rutin' : 'Pencegahan',
                      style: TextStyle(
                        color: colorScheme.onSurface,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _buildBulletCard(
                      context,
                      preventions,
                      emptyMessage: preventionEmptyMessage,
                    ),
                    if (!isHealthy) ...[
                      const SizedBox(height: 22),
                      MarketplaceCard(
                        key: const Key('marketplaceButton'),
                        description:
                            'Temukan produk untuk penanganan tanaman melalui '
                            'marketplace. Periksa kembali informasi dan '
                            'petunjuk penggunaan produk sebelum membeli.',
                        onPressed: () => _openMarketplace(
                          context,
                          disease?.searchKeyword ?? 'perawatan tanaman tomat',
                        ),
                      ),
                    ],
                    const SizedBox(height: 24),
                    _buildNextStepsSection(
                      context,
                      isHealthy: isHealthy,
                      selectedPlant: selectedPlant,
                    ),
                  ],
                ),
              ),
            ),
          );
        }

  Widget _buildNextStepsSection(
    BuildContext context, {
    required bool isHealthy,
    required HistoryPlant selectedPlant,
  }) {
    final colorScheme = Theme.of(context).colorScheme;

    final Widget secondaryButton = isHealthy
        ? OutlinedButton.icon(
            key: const Key('dailyCareButton'),
            onPressed: () => context.pushNamed('guide-detail', extra: 2),
            style: OutlinedButton.styleFrom(
              foregroundColor: colorScheme.primary,
              side: BorderSide(color: colorScheme.outlineVariant),
              minimumSize: const Size(0, 44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: const Icon(Icons.eco_rounded, size: 17),
            label: const Text(
              'Lihat Perawatan Harian ›',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
          )
        : OutlinedButton.icon(
            key: const Key('diseaseDetailButton'),
            onPressed: () => _openDiseaseDetails(context),
            style: OutlinedButton.styleFrom(
              foregroundColor: colorScheme.onSurfaceVariant,
              side: BorderSide(color: colorScheme.outlineVariant),
              minimumSize: const Size(0, 44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: const Icon(Icons.menu_book_outlined, size: 17),
            label: const Text(
              'Lihat Detail Penyakit',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
          );

    final Widget primaryButton = AppButton(
      key: const Key('finishAndViewHistoryButton'),
      icon: Icons.history_rounded,
      label: 'Selesai & Lihat Riwayat',
      height: 48,
      onPressed: () => context.pushNamed('history', extra: selectedPlant),
    );

    return Column(
      key: const Key('treatmentNextStepsSection'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Langkah Selanjutnya',
          style: TextStyle(
            color: colorScheme.onSurface,
            fontSize: 16,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.2,
          ),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= 520) {
              return Row(
                children: [
                  Expanded(child: SizedBox(height: 48, child: secondaryButton)),
                  const SizedBox(width: 12),
                  Expanded(child: primaryButton),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                primaryButton,
                const SizedBox(height: 10),
                SizedBox(height: 44, child: secondaryButton),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildImageHeader(
    BuildContext context,
    String plantLabel,
    HistoryDisease? disease,
    bool isHealthy,
  ) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final imageAsset = disease?.imageAssetPath ??
        (isHealthy ? 'assets/images/tomato_plant.png' : null);

    return Container(
      height: 220,
      width: double.infinity,
      decoration: BoxDecoration(
        color: isDark ? theme.colorScheme.surface : const Color(0xFFE8F5E9),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Stack(
          children: [
            Positioned.fill(
              child: ScannedLeafImage(
                scanId: record.id,
                cloudImageUrl: record.cloudImageUrl,
                localPath: record.photoAssetPath,
                width: double.infinity,
                height: 220,
                fit: BoxFit.cover,
                isHealthy: isHealthy,
                fallbackWidget: imageAsset != null
                    ? Image.asset(
                        imageAsset,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) =>
                            Image.asset(
                          'assets/images/tomato_plant.png',
                          fit: BoxFit.contain,
                        ),
                      )
                    : Image.asset(
                        'assets/images/tomato_plant.png',
                        fit: BoxFit.contain,
                      ),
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
                    plantLabel,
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
                          offset: Offset(0, 1),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    formatHistoryDate(record.date),
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.90),
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      shadows: const [
                        Shadow(
                          color: Colors.black54,
                          blurRadius: 4,
                          offset: Offset(0, 1),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContextCard(
    BuildContext context,
    String plantLabel,
    String displayName,
    HistoryDisease? disease,
    bool isHealthy,
  ) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final statusColor = isHealthy ? colorScheme.primary : colorScheme.error;
    final statusBg = isHealthy
        ? (isDark
              ? colorScheme.primary.withValues(alpha: 0.18)
              : const Color(0xFFE8F5E9))
        : (isDark
              ? colorScheme.error.withValues(alpha: 0.18)
              : const Color(0xFFFFEBEE));

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: statusBg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isHealthy
                      ? Icons.check_circle_outline_rounded
                      : Icons.warning_amber_rounded,
                  color: statusColor,
                  size: 14,
                ),
                const SizedBox(width: 4),
                Text(
                  isHealthy ? 'Kondisi Sehat' : 'Terdeteksi Penyakit',
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            displayName,
            style: TextStyle(
              color: colorScheme.onSurface,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (disease?.latinName != null && disease!.latinName.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              disease.latinName,
              style: TextStyle(
                color: colorScheme.onSurfaceVariant,
                fontSize: 12,
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
          const SizedBox(height: 6),
          Text(
            '$plantLabel  •  ${formatHistoryDate(record.date)}',
            style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _buildNumberedCard(
    BuildContext context,
    List<String> items, {
    required String emptyMessage,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    if (items.isEmpty) {
      return _buildEmptyCard(context, emptyMessage);
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration(context),
      child: Column(
        children: [
          for (int i = 0; i < items.length; i++) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: colorScheme.primary,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '${i + 1}',
                    style: TextStyle(
                      color: colorScheme.onPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      items[i],
                      style: TextStyle(
                        color: colorScheme.onSurface,
                        fontSize: 14,
                        height: 1.4,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (i != items.length - 1) const SizedBox(height: 16),
          ],
        ],
      ),
    );
  }

  Widget _buildBulletCard(
    BuildContext context,
    List<String> items, {
    required String emptyMessage,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    if (items.isEmpty) {
      return _buildEmptyCard(context, emptyMessage);
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration(context),
      child: Column(
        children: [
          for (int i = 0; i < items.length; i++) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 14,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 7),
                    child: Icon(
                      Icons.circle,
                      size: 5,
                      color: colorScheme.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    items[i],
                    style: TextStyle(
                      color: colorScheme.onSurface,
                      fontSize: 14,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
            if (i != items.length - 1) const SizedBox(height: 14),
          ],
        ],
      ),
    );
  }

  Widget _buildEmptyCard(BuildContext context, String message) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration(context),
      child: Text(
        message,
        style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 13),
      ),
    );
  }

  BoxDecoration _cardDecoration(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return BoxDecoration(
      color: colorScheme.surface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: colorScheme.outlineVariant),
    );
  }
}
