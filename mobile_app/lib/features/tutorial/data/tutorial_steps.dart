enum TutorialTargetId {
  navHome,
  navPlants,
  navGuides,
  navProfile,
  dashboardStats,
  addPlantButton,
  inspectPlantButton,
  guideFeaturedCard,
  remindersManageTarget,
  profileOverview,
}

class TutorialStep {
  const TutorialStep({
    required this.title,
    required this.description,
    required this.routeName,
    this.targetId,
    this.fallbackTargetId,
    this.emptyPlantsDescription,
    this.borderRadius = 14.0,
  });

  final String title;
  final String description;
  final String? emptyPlantsDescription;
  final String routeName;
  final TutorialTargetId? targetId;
  final TutorialTargetId? fallbackTargetId;
  final double borderRadius;
}

const List<TutorialStep> kTutorialSteps = <TutorialStep>[
  // Langkah 1 — Dashboard
  TutorialStep(
    title: 'Dashboard',
    description:
        'Selamat datang di LeafItToMe! Di halaman ini kamu dapat melihat '
        'ringkasan kondisi tanaman (Total Tanaman, Kondisi Sehat, dan Perlu '
        'Perhatian) serta memantau perkembangannya.',
    emptyPlantsDescription:
        'Selamat datang di LeafItToMe! Di halaman ini kamu dapat melihat '
        'ringkasan kondisi tanaman (Total Tanaman, Kondisi Sehat, dan Perlu '
        'Perhatian) dan memantau perkembangannya setelah menambahkan tanaman.',
    routeName: 'home',
    targetId: TutorialTargetId.dashboardStats,
    fallbackTargetId: TutorialTargetId.navHome,
    borderRadius: 16,
  ),

  // Langkah 2 — Tanamanku
  TutorialStep(
    title: 'Tanamanku',
    description:
        'Kelola tanaman tomatmu di sini. Kamu dapat menambahkan tanaman baru '
        'dan melihat informasi setiap tanaman yang kamu rawat, termasuk '
        'riwayat pemeriksaannya masing-masing.',
    routeName: 'plants',
    targetId: TutorialTargetId.addPlantButton,
    fallbackTargetId: TutorialTargetId.navPlants,
    borderRadius: 18,
  ),

  // Langkah 3 — Pemeriksaan Tanaman
  TutorialStep(
    title: 'Pemeriksaan Tanaman',
    description:
        'Lakukan pemeriksaan dengan mengambil foto daun tomat melalui kamera '
        'atau galeri. LeafItToMe akan membantu mengidentifikasi kemungkinan '
        'penyakit dengan Machine Learning dan menyimpan hasil pemeriksaanmu.',
    emptyPlantsDescription:
        'Setelah menambahkan tanaman lewat tombol Tambah, pilih tanaman '
        'tersebut lalu ambil foto daun tomat melalui kamera atau galeri. '
        'LeafItToMe akan membantu mengidentifikasi kemungkinan penyakit dan '
        'menyimpan hasil pemeriksaanmu.',
    routeName: 'plants',
    targetId: TutorialTargetId.inspectPlantButton,
    fallbackTargetId: TutorialTargetId.addPlantButton,
    borderRadius: 16,
  ),

  // Langkah 4 — Panduan
  TutorialStep(
    title: 'Panduan',
    description:
        'Pelajari Cara Menanam (persiapan benih hingga masa panen) dan '
        'Perawatan Harian (penyiraman, pemupukan, pemangkasan, dan lainnya). '
        'Buka detail setiap panduan dan gunakan tombol "Lihat di Marketplace" '
        'untuk mencari kebutuhan penanaman atau perawatan.',
    routeName: 'guides',
    targetId: TutorialTargetId.guideFeaturedCard,
    fallbackTargetId: TutorialTargetId.navGuides,
    borderRadius: 20,
  ),

  // Langkah 5 — Pengingat dan Jadwal Perawatan
  TutorialStep(
    title: 'Pengingat dan Jadwal Perawatan',
    description:
        'Atur jadwal perawatan (Penyiraman, Pemupukan, Pemangkasan, '
        'Pemeriksaan Daun, atau Pengingat Khusus) beserta tanaman terkait, '
        'tanggal, jam, pengulangan, dan status aktif. Notifikasi LeafItToMe '
        'menggunakan Local Notification yang disimpan lokal di perangkatmu '
        'dan membutuhkan izin notifikasi perangkat.',
    routeName: 'reminders',
    targetId: TutorialTargetId.remindersManageTarget,
    fallbackTargetId: TutorialTargetId.navProfile,
    borderRadius: 18,
  ),

  // Langkah 6 — Profil dan Pengaturan Aplikasi
  TutorialStep(
    title: 'Profil dan Pengaturan Aplikasi',
    description:
        'Kelola akun dan sesuaikan pengaturan LeafItToMe melalui halaman '
        'Profil, termasuk tema aplikasi (Light Mode & Dark Mode), preferensi '
        'notifikasi, serta Tutorial Penggunaan untuk membuka panduan kembali.',
    routeName: 'profile',
    targetId: TutorialTargetId.profileOverview,
    fallbackTargetId: TutorialTargetId.navProfile,
    borderRadius: 18,
  ),

  // Penutup — Selesai
  TutorialStep(
    title: 'Siap Menggunakan LeafItToMe!',
    description:
        'Sekarang kamu sudah mengenal fitur utama LeafItToMe. Mulai kelola '
        'tanaman, lakukan pemeriksaan, pelajari panduan, dan atur pengingat '
        'perawatanmu.',
    routeName: 'profile',
    targetId: null,
  ),
];
