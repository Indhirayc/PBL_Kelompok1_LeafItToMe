import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/widgets/app_content_layout.dart';
import '../../../../core/widgets/marketplace_card.dart';
import '../data/history_data.dart';
import '../widgets/history_page_header.dart';

class HistoryDiseaseDetailPage extends StatelessWidget {
  const HistoryDiseaseDetailPage({super.key, required this.record});

  final HistoryRecord record;

  static const Color _pillBg = Color(0xFF4A5B50);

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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final HistoryDisease? disease = HistoryData.byDisease(record.diseaseName);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: AppContentLayout(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              HistoryPageHeader(
                title: 'Detail Penyakit',
                subtitle: 'Gejala dan cara pencegahan.',
                fallbackRoute: 'history',
                fallbackExtra: HistoryData.plantById(
                  record.plantId,
                  userId: record.userId,
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  children: [
                    _buildBanner(context, disease),
                    const SizedBox(height: 18),
                    _buildTitleCard(context, disease),
                    const SizedBox(height: 22),
                    Text(
                      'Gejala',
                      style: TextStyle(
                        color: colorScheme.onSurface,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _buildBulletCard(context, disease?.symptoms ?? const []),
                    const SizedBox(height: 22),
                    Text(
                      'Pencegahan',
                      style: TextStyle(
                        color: colorScheme.onSurface,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _buildBulletCard(context, disease?.preventions ?? const []),
                    const SizedBox(height: 22),
                    MarketplaceCard(
                      key: const Key('marketplaceButton'),
                      description:
                          'Temukan produk penanganan yang sesuai melalui '
                          'marketplace. Periksa kembali informasi dan '
                          'petunjuk penggunaan produk sebelum membeli.',
                      onPressed: () => _openMarketplace(
                        context,
                        disease?.searchKeyword ?? 'perawatan tanaman tomat',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBanner(BuildContext context, HistoryDisease? disease) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final String severity = disease?.severity ?? 'Risiko Sedang';
    final assetPath = disease?.imageAssetPath;
    final Color fallbackBg = isDark
        ? colorScheme.primary.withValues(alpha: 0.16)
        : const Color(0xFFE8F5E9);

    return Container(
      height: 180,
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: isDark ? colorScheme.surface : const Color(0xFF183E2D),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (assetPath != null && assetPath.isNotEmpty)
            Image.asset(
              assetPath,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) => Container(
                color: fallbackBg,
                child: Center(
                  child: Icon(
                    Icons.eco_rounded,
                    color: colorScheme.primary,
                    size: 56,
                  ),
                ),
              ),
            )
          else
            Container(
              color: fallbackBg,
              child: Center(
                child: Icon(
                  Icons.eco_rounded,
                  color: colorScheme.primary,
                  size: 56,
                ),
              ),
            ),
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Colors.black.withValues(alpha: 0.55),
                  Colors.transparent,
                  Colors.black.withValues(alpha: 0.55),
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
          ),
          Positioned(
            left: 14,
            top: 14,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 5,
              ),
              decoration: BoxDecoration(
                color: _pillBg,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                severity,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTitleCard(BuildContext context, HistoryDisease? disease) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final rawSeverityColor = disease?.severityColor ?? const Color(0xFFE65100);
    final severityFg = isDark
        ? Color.lerp(rawSeverityColor, Colors.white, 0.30)!
        : rawSeverityColor;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            record.diseaseName,
            style: TextStyle(
              color: colorScheme.onSurface,
              fontSize: 22,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            record.latinName,
            style: TextStyle(
              color: colorScheme.onSurfaceVariant,
              fontSize: 13,
              fontStyle: FontStyle.italic,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              _buildChip(
                disease?.category ?? 'Penyakit Tanaman',
                isDark
                    ? colorScheme.primary.withValues(alpha: 0.18)
                    : const Color(0xFFE2F1E4),
                colorScheme.primary,
              ),
              _buildChip(
                disease?.severity ?? 'Risiko Sedang',
                isDark
                    ? rawSeverityColor.withValues(alpha: 0.22)
                    : const Color(0xFFFBE7D6),
                severityFg,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildChip(String label, Color background, Color foreground) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: foreground,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildBulletCard(BuildContext context, List<String> items) {
    final colorScheme = Theme.of(context).colorScheme;
    if (items.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: colorScheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: colorScheme.outlineVariant),
        ),
        child: Text(
          'Belum ada informasi.',
          style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 13),
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        children: [
          for (int i = 0; i < items.length; i++) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 7),
                  child: Text(
                    '•',
                    style: TextStyle(
                      color: colorScheme.primary,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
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
}
