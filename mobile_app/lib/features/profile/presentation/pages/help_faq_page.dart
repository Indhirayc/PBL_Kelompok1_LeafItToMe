import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/widgets/app_content_layout.dart';

class HelpFaqPage extends StatefulWidget {
  const HelpFaqPage({super.key});

  @override
  State<HelpFaqPage> createState() => _HelpFaqPageState();
}

class _HelpFaqPageState extends State<HelpFaqPage> {
  final TextEditingController _searchController = TextEditingController();

  String _searchQuery = '';

  final List<_FaqItemData> _faqItems = const [
    _FaqItemData(
      question: 'Bagaimana cara menambahkan tanaman?',
      answer:
          'Buka menu TanamanKu, kemudian tekan tombol Tambah Tanaman. '
          'Isi nama tanaman, lokasi tanaman, dan tanggal tanam. '
          'Setelah seluruh data terisi, tekan tombol Simpan.',
      keywords: ['tanaman', 'tambah tanaman', 'menambahkan', 'tanamanku'],
    ),
    _FaqItemData(
      question: 'Bagaimana cara melakukan pemeriksaan daun?',
      answer:
          'Pilih salah satu tanaman pada halaman TanamanKu. '
          'Buka fitur pemeriksaan, isi formulir pemeriksaan, kemudian '
          'ambil foto atau pilih foto daun dari galeri. Setelah itu, '
          'tekan tombol Deteksi Sekarang.',
      keywords: ['pemeriksaan', 'deteksi', 'scan', 'daun', 'foto'],
    ),
    _FaqItemData(
      question: 'Bagaimana cara mengambil foto daun yang baik?',
      answer:
          'Gunakan pencahayaan yang cukup, pastikan daun terlihat jelas, '
          'hindari gambar yang buram, dan usahakan hanya terdapat satu '
          'daun utama pada foto. Jangan mengambil foto terlalu jauh.',
      keywords: ['foto', 'kamera', 'gambar', 'daun', 'buram'],
    ),
    _FaqItemData(
      question: 'Di mana hasil pemeriksaan disimpan?',
      answer:
          'Hasil pemeriksaan disimpan pada riwayat tanaman yang dipilih. '
          'Buka menu TanamanKu, pilih tanaman, kemudian buka bagian '
          'Riwayat Pemeriksaan untuk melihat seluruh hasil sebelumnya.',
      keywords: ['hasil', 'riwayat', 'simpan', 'pemeriksaan'],
    ),
    _FaqItemData(
      question: 'Apakah aplikasi membutuhkan koneksi internet?',
      answer:
          'Ya. Koneksi internet diperlukan untuk menyimpan data tanaman '
          'dan hasil pemeriksaan ke penyimpanan cloud serta menampilkan '
          'kembali riwayat pemeriksaan pengguna.',
      keywords: ['internet', 'offline', 'online', 'koneksi', 'cloud'],
    ),
    _FaqItemData(
      question: 'Apakah hasil deteksi merupakan diagnosis pasti?',
      answer:
          'Tidak. Hasil deteksi LeafItToMe merupakan hasil klasifikasi '
          'awal berdasarkan foto daun. Gunakan hasil tersebut sebagai '
          'informasi pendukung dan lakukan pemeriksaan lebih lanjut '
          'apabila kondisi tanaman semakin memburuk.',
      keywords: ['hasil', 'diagnosis', 'penyakit', 'akurasi', 'deteksi'],
    ),
    _FaqItemData(
      question: 'Mengapa hasil pemeriksaan tidak muncul?',
      answer:
          'Pastikan perangkat terhubung ke internet, foto daun berhasil '
          'dipilih, dan seluruh formulir pemeriksaan telah diisi. '
          'Jika masalah masih terjadi, coba tutup lalu buka kembali aplikasi.',
      keywords: ['error', 'gagal', 'hasil', 'tidak muncul', 'pemeriksaan'],
    ),
    _FaqItemData(
      question: 'Bagaimana cara melihat detail riwayat pemeriksaan?',
      answer:
          'Buka menu TanamanKu dan pilih tanaman yang ingin dilihat. '
          'Pada bagian Riwayat Pemeriksaan, pilih salah satu riwayat untuk '
          'melihat tanggal, foto daun, hasil penyakit, tingkat keyakinan, '
          'dan catatan pemeriksaan.',
      keywords: ['riwayat', 'detail', 'tanamanku', 'hasil'],
    ),
  ];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<_FaqItemData> get _filteredFaqItems {
    final query = _searchQuery.trim().toLowerCase();

    if (query.isEmpty) {
      return _faqItems;
    }

    return _faqItems.where((item) {
      final questionMatch = item.question.toLowerCase().contains(query);

      final answerMatch = item.answer.toLowerCase().contains(query);

      final keywordMatch = item.keywords.any(
        (keyword) => keyword.toLowerCase().contains(query),
      );

      return questionMatch || answerMatch || keywordMatch;
    }).toList();
  }

  void _showContactInformation() {
    final colorScheme = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: colorScheme.surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (bottomSheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Hubungi Kami',
                  style: TextStyle(
                    color: colorScheme.onSurface,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  'Jika kamu masih mengalami kendala, hubungi tim LeafItToMe.',
                  style: TextStyle(
                    color: colorScheme.onSurfaceVariant,
                    fontSize: 13,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 20),
                const _ContactItem(
                  icon: Icons.mail_outline_rounded,
                  label: 'Email',
                  value: 'support@leafittome.id',
                ),
                const SizedBox(height: 12),
                const _ContactItem(
                  icon: Icons.schedule_rounded,
                  label: 'Jam layanan',
                  value: 'Senin–Jumat, 08.00–16.00',
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final filteredItems = _filteredFaqItems;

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
          'Bantuan & FAQ',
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
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHelpHeader(),
                const SizedBox(height: 24),
                _buildSearchField(),
                const SizedBox(height: 28),
                Text(
                  'Pertanyaan yang Sering Diajukan',
                  style: TextStyle(
                    color: colorScheme.onSurface,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  'Temukan jawaban mengenai penggunaan LeafItToMe.',
                  style: TextStyle(
                    color: colorScheme.onSurfaceVariant,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 18),
                if (filteredItems.isEmpty)
                  _buildEmptySearchResult()
                else
                  _buildFaqList(filteredItems),
                const SizedBox(height: 28),
                _buildContactCard(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHelpHeader() {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark
            ? colorScheme.primary.withValues(alpha: 0.14)
            : const Color(0xFFEFF8F0),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          const _HelpHeaderIcon(),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Ada yang bisa dibantu?',
                  style: TextStyle(
                    color: colorScheme.onSurface,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Cari pertanyaan atau lihat panduan penggunaan aplikasi.',
                  style: TextStyle(
                    color: colorScheme.onSurfaceVariant,
                    fontSize: 13,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchField() {
    final colorScheme = Theme.of(context).colorScheme;
    return TextField(
      controller: _searchController,
      cursorColor: colorScheme.primary,
      textInputAction: TextInputAction.search,
      onChanged: (value) {
        setState(() {
          _searchQuery = value;
        });
      },
      style: TextStyle(color: colorScheme.onSurface, fontSize: 14),
      decoration: InputDecoration(
        hintText: 'Cari bantuan...',
        hintStyle: TextStyle(
          color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
          fontSize: 14,
        ),
        prefixIcon: Icon(
          Icons.search_rounded,
          color: colorScheme.primary,
          size: 22,
        ),
        suffixIcon: _searchQuery.isNotEmpty
            ? IconButton(
                onPressed: () {
                  _searchController.clear();

                  setState(() {
                    _searchQuery = '';
                  });
                },
                tooltip: 'Hapus pencarian',
                icon: Icon(
                  Icons.close_rounded,
                  color: colorScheme.onSurfaceVariant,
                  size: 20,
                ),
              )
            : null,
        filled: true,
        fillColor: colorScheme.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 15,
        ),
        border: _searchBorder(color: colorScheme.outlineVariant),
        enabledBorder: _searchBorder(color: colorScheme.outlineVariant),
        focusedBorder: _searchBorder(
          color: colorScheme.primary,
          width: 1.4,
        ),
      ),
    );
  }

  Widget _buildFaqList(List<_FaqItemData> items) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: Column(
        children: List.generate(items.length, (index) {
          final item = items[index];
          final isLastItem = index == items.length - 1;

          return Column(
            children: [
              Theme(
                data: Theme.of(context).copyWith(
                  dividerColor: Colors.transparent,
                  splashColor: colorScheme.primary.withValues(alpha: 0.05),
                  highlightColor: colorScheme.primary.withValues(alpha: 0.03),
                ),
                child: ExpansionTile(
                  tilePadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 5,
                  ),
                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
                  iconColor: colorScheme.primary,
                  collapsedIconColor: colorScheme.onSurfaceVariant,
                  title: Text(
                    item.question,
                    style: TextStyle(
                      color: colorScheme.onSurface,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      height: 1.35,
                    ),
                  ),
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        item.answer,
                        style: TextStyle(
                          color: colorScheme.onSurfaceVariant,
                          fontSize: 13,
                          height: 1.55,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (!isLastItem)
                Divider(
                  height: 1,
                  thickness: 1,
                  indent: 16,
                  endIndent: 16,
                  color: colorScheme.outlineVariant,
                ),
            ],
          );
        }),
        ),
      ),
    );
  }

  Widget _buildEmptySearchResult() {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        children: [
          Icon(
            Icons.search_off_rounded,
            color: colorScheme.onSurfaceVariant,
            size: 42,
          ),
          const SizedBox(height: 12),
          Text(
            'Bantuan tidak ditemukan',
            style: TextStyle(
              color: colorScheme.onSurface,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Coba gunakan kata kunci yang berbeda.',
            textAlign: TextAlign.center,
            style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _buildContactCard() {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: colorScheme.primary.withValues(alpha: isDark ? 0.18 : 0.10),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.support_agent_rounded,
              color: colorScheme.primary,
              size: 26,
            ),
          ),
          const SizedBox(height: 13),
          Text(
            'Masih membutuhkan bantuan?',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colorScheme.onSurface,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Hubungi tim LeafItToMe jika masalahmu belum terselesaikan.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colorScheme.onSurfaceVariant,
              fontSize: 13,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 17),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton.icon(
              onPressed: _showContactInformation,
              icon: const Icon(Icons.mail_outline_rounded, size: 19),
              label: const Text(
                'Hubungi Kami',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
              style: ElevatedButton.styleFrom(
                elevation: 0,
                backgroundColor: colorScheme.primary,
                foregroundColor: colorScheme.onPrimary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  OutlineInputBorder _searchBorder({
    required Color color,
    double width = 1,
  }) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(13),
      borderSide: BorderSide(color: color, width: width),
    );
  }
}

class _HelpHeaderIcon extends StatelessWidget {
  const _HelpHeaderIcon();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(15),
      ),
      child: Icon(
        Icons.help_outline_rounded,
        color: colorScheme.primary,
        size: 28,
      ),
    );
  }
}

class _ContactItem extends StatelessWidget {
  const _ContactItem({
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

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: isDark
            ? colorScheme.primary.withValues(alpha: 0.12)
            : const Color(0xFFF5F9F4),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: colorScheme.primary.withValues(alpha: isDark ? 0.18 : 0.10),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, color: colorScheme.primary, size: 21),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: colorScheme.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  value,
                  style: TextStyle(
                    color: colorScheme.onSurface,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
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

class _FaqItemData {
  const _FaqItemData({
    required this.question,
    required this.answer,
    required this.keywords,
  });

  final String question;
  final String answer;
  final List<String> keywords;
}
