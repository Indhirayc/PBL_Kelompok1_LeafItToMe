import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/widgets/app_content_layout.dart';
import '../../../../core/widgets/marketplace_card.dart';
import '../../data/guide_data.dart';
import '../widgets/guide_illustrations.dart';

class ToolDetailPage extends StatelessWidget {
  final ToolModel tool;

  const ToolDetailPage({super.key, required this.tool});

  Future<void> _openMarketplace(BuildContext context) async {
    final encodedKeyword = Uri.encodeComponent(tool.searchKeyword);
    final url = Uri.parse(
      'https://shopee.co.id/search?keyword=$encodedKeyword',
    );

    try {
      final launched = await launchUrl(
        url,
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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Tautan marketplace untuk ${tool.name} tidak dapat dibuka.',
        ),
        backgroundColor: Theme.of(context).colorScheme.primary,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final wajibBg = isDark
        ? colorScheme.primary.withValues(alpha: 0.2)
        : const Color(0xFFE8F5E9);
    final optionalBg = isDark
        ? const Color(0xFFFFB74D).withValues(alpha: 0.2)
        : const Color(0xFFFFF3E0);
    final optionalText = isDark
        ? const Color(0xFFFFB74D)
        : const Color(0xFFE65100);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        toolbarHeight: 56,
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          tooltip: 'Kembali',
          icon: Icon(
            Icons.arrow_back_ios_new_rounded,
            color: colorScheme.onSurface,
            size: 20,
          ),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.goNamed('guides');
            }
          },
        ),
        title: Text(
          'Detail Kebutuhan',
          style: TextStyle(
            color: colorScheme.onSurface,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
        centerTitle: false,
        titleSpacing: 0,
      ),
      body: AppContentLayout(
        maxWidth: 900,
        alignment: Alignment.topCenter,
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.start,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Illustration Banner
                ToolIllustration(
                  toolId: tool.id,
                  icon: tool.icon,
                  imageAssetPath: tool.imageAssetPath,
                ),
                const SizedBox(height: 18),

                // Tag & Title
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: tool.tag == 'Wajib' ? wajibBg : optionalBg,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        tool.tag,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: tool.tag == 'Wajib'
                              ? colorScheme.primary
                              : optionalText,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                Text(
                  tool.name,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onSurface,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 8),

                // Description
                Text(
                  tool.fullDescription,
                  style: TextStyle(
                    fontSize: 13,
                    color: colorScheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 20),

                // Specifications Card
                Container(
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
                        'Spesifikasi Rekomendasi',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Divider(height: 1, color: colorScheme.outlineVariant),
                      const SizedBox(height: 8),
                      ...tool.specifications.entries.map((entry) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6.0),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: 100,
                                child: Text(
                                  entry.key,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  entry.value,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colorScheme.onSurface,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // Tip Box
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: isDark
                        ? colorScheme.primary.withValues(alpha: 0.12)
                        : const Color(0xFFF2F7F2),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: colorScheme.primary.withValues(
                        alpha: isDark ? 0.3 : 0.15,
                      ),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.lightbulb_outline_rounded,
                        color: colorScheme.primary,
                        size: 18,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          tool.tip,
                          style: TextStyle(
                            fontSize: 12,
                            color: colorScheme.onSurface,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),

                MarketplaceCard(
                  description:
                      'Temukan alat dan bahan yang sesuai melalui '
                      'marketplace. Periksa kembali informasi dan petunjuk '
                      'penggunaan produk sebelum membeli.',
                  onPressed: () => _openMarketplace(context),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
