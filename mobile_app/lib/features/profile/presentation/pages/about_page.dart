import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/widgets/app_content_layout.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  static const String _appVersion = '1.0.0';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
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
        centerTitle: false,
        titleSpacing: 0,
        title: Text(
          'Tentang LeafItToMe',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: colorScheme.onSurface,
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: AppContentLayout(
        maxWidth: AppPageSpacing.profileSubpageMaxWidth,
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: AppPageSpacing.pagePadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildApplicationIdentity(context),
                const SizedBox(height: 28),

                const _SectionTitle(title: 'Tentang Aplikasi'),
                const SizedBox(height: 14),

                _InformationCard(
                  child: Text(
                    'LeafItToMe adalah aplikasi mobile yang membantu pengguna '
                    'mengenali kondisi dan penyakit pada daun tanaman tomat. '
                    'Aplikasi menggunakan teknologi machine learning untuk '
                    'melakukan klasifikasi berdasarkan foto daun yang diberikan.',
                    style: TextStyle(
                      color: colorScheme.onSurfaceVariant,
                      fontSize: 13,
                      height: 1.6,
                    ),
                  ),
                ),

                const SizedBox(height: 26),

                const _SectionTitle(title: 'Fitur Utama'),
                const SizedBox(height: 14),

                const _InformationCard(
                  child: Column(
                    children: [
                      _FeatureItem(
                        icon: Icons.eco_outlined,
                        title: 'Kelola Tanaman',
                        description: 'Menyimpan dan mengelola data setiap tanaman tomat.',
                      ),
                      _CardDivider(),
                      _FeatureItem(
                        icon: Icons.document_scanner_outlined,
                        title: 'Deteksi Penyakit',
                        description: 'Mendeteksi kondisi daun melalui foto menggunakan model machine learning.',
                      ),
                      _CardDivider(),
                      _FeatureItem(
                        icon: Icons.history_rounded,
                        title: 'Riwayat Pemeriksaan',
                        description:
                            'Menyimpan hasil pemeriksaan berdasarkan tanaman.',
                      ),
                      _CardDivider(),
                      _FeatureItem(
                        icon: Icons.menu_book_outlined,
                        title: 'Panduan Budidaya',
                        description: 'Menyediakan informasi perawatan dan budidaya tanaman tomat.',
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 26),

                const _SectionTitle(title: 'Informasi Pengembangan'),
                const SizedBox(height: 14),

                const _InformationCard(
                  child: Column(
                    children: [
                      _InformationRow(
                        icon: Icons.school_outlined,
                        label: 'Institusi',
                        value: 'Politeknik Negeri Malang',
                      ),
                      _CardDivider(),
                      _InformationRow(
                        icon: Icons.groups_outlined,
                        label: 'Pengembang',
                        value: 'Kelompok 1 PBL',
                      ),
                      _CardDivider(),
                      _InformationRow(
                        icon: Icons.phone_android_rounded,
                        label: 'Platform',
                        value: 'Flutter',
                      ),
                      _CardDivider(),
                      _InformationRow(
                        icon: Icons.info_outline_rounded,
                        label: 'Versi',
                        value: _appVersion,
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 26),

                Container(
                  padding: const EdgeInsets.all(17),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFFD89116).withValues(alpha: 0.14)
                        : const Color(0xFFFFF8E8),
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(
                      color: isDark
                          ? const Color(0xFFD89116).withValues(alpha: 0.35)
                          : const Color(0xFFF2E3B8),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        color: isDark
                            ? const Color(0xFFFFCA64)
                            : const Color(0xFFD89116),
                        size: 22,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Hasil deteksi LeafItToMe merupakan informasi awal '
                          'dan bukan diagnosis mutlak. Lakukan pemeriksaan '
                          'lebih lanjut jika kondisi tanaman memburuk.',
                          style: TextStyle(
                            color: isDark
                                ? const Color(0xFFEBD9B0)
                                : const Color(0xFF80662C),
                            fontSize: 12,
                            height: 1.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 30),

                Text(
                  'Dibuat untuk membantu menjaga tanaman tomat tetap sehat.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: colorScheme.onSurfaceVariant,
                    fontSize: 12,
                    height: 1.5,
                  ),
                ),

                const SizedBox(height: 5),

                Text(
                  '© 2026 LeafItToMe',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: colorScheme.onSurface,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildApplicationIdentity(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Column(
      children: [
        Container(
          width: 112,
          height: 112,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: isDark
                ? colorScheme.primary.withValues(alpha: 0.16)
                : const Color(0xFFF0F8F0),
            shape: BoxShape.circle,
            border: Border.all(
              color: isDark
                  ? colorScheme.primary.withValues(alpha: 0.35)
                  : const Color(0xFFD6E9D7),
              width: 1.2,
            ),
          ),
          child: Image.asset(
            'assets/images/splash/leafittome_logo.png',
            fit: BoxFit.contain,
            filterQuality: FilterQuality.high,
            errorBuilder: (context, error, stackTrace) {
              return Icon(
                Icons.eco_rounded,
                color: colorScheme.primary,
                size: 58,
              );
            },
          ),
        ),
        const SizedBox(height: 15),
        Text(
          'LeafItToMe',
          style: TextStyle(
            color: colorScheme.onSurface,
            fontSize: 25,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Kenali Daunnya, Jaga Tanamannya',
          textAlign: TextAlign.center,
          style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 13),
        ),
        const SizedBox(height: 11),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
          decoration: BoxDecoration(
            color: colorScheme.primary.withValues(alpha: isDark ? 0.18 : 0.10),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            'Versi $_appVersion',
            style: TextStyle(
              color: colorScheme.primary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: TextStyle(
        color: Theme.of(context).colorScheme.onSurface,
        fontSize: 18,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

class _InformationCard extends StatelessWidget {
  const _InformationCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: child,
    );
  }
}

class _FeatureItem extends StatelessWidget {
  const _FeatureItem({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: colorScheme.primary.withValues(
                alpha: isDark ? 0.16 : 0.09,
              ),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, color: colorScheme.primary, size: 22),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: colorScheme.onSurface,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: TextStyle(
                    color: colorScheme.onSurfaceVariant,
                    fontSize: 12,
                    height: 1.4,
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

class _InformationRow extends StatelessWidget {
  const _InformationRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 39,
            height: 39,
            decoration: BoxDecoration(
              color: colorScheme.primary.withValues(
                alpha: isDark ? 0.16 : 0.09,
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: colorScheme.primary, size: 20),
          ),
          const SizedBox(width: 13),
          SizedBox(
            width: 92,
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                label,
                style: TextStyle(
                  color: colorScheme.onSurfaceVariant,
                  fontSize: 13,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                value,
                textAlign: TextAlign.left,
                style: TextStyle(
                  color: colorScheme.onSurface,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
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

class _CardDivider extends StatelessWidget {
  const _CardDivider();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Divider(
        height: 1,
        thickness: 1,
        color: Theme.of(context).colorScheme.outlineVariant,
      ),
    );
  }
}
