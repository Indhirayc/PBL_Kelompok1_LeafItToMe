enum TutorialTargetId {
  navHome,
  navPlants,
  addPlantButton,
  inspectPlantButton,
  navGuides,
  navProfile,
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
  TutorialStep(
    title: 'Beranda',
    description:
        'Selamat datang di LeafItToMe! Di halaman ini kamu dapat melihat '
        'ringkasan dan kondisi tanaman yang sedang kamu rawat.',
    routeName: 'home',
    targetId: TutorialTargetId.navHome,
    borderRadius: 14,
  ),
  TutorialStep(
    title: 'Tanamanku',
    description:
        'Di sini kamu dapat menambahkan tanaman tomat, melihat daftar tanaman, '
        'dan memantau kondisi setiap tanaman.',
    routeName: 'home',
    targetId: TutorialTargetId.navPlants,
    borderRadius: 14,
  ),
  TutorialStep(
    title: 'Tambah Tanaman',
    description:
        'Tambahkan tanaman tomat milikmu agar kamu dapat mulai melakukan '
        'pemeriksaan dan mencatat perkembangannya.',
    routeName: 'plants',
    targetId: TutorialTargetId.addPlantButton,
    borderRadius: 14,
  ),
  TutorialStep(
    title: 'Pemeriksaan Tanaman',
    description:
        'Lakukan pemeriksaan dengan mengambil foto daun melalui kamera atau '
        'memilih gambar dari galeri. LeafItToMe akan membantu mengklasifikasikan '
        'kondisi daun tomat.',
    emptyPlantsDescription:
        'Setelah menambahkan tanaman, gunakan tombol Periksa pada kartu tanaman '
        'untuk mengambil foto daun melalui kamera atau memilih gambar dari galeri. '
        'LeafItToMe akan membantu mengklasifikasikan kondisi daun tomat.',
    routeName: 'plants',
    targetId: TutorialTargetId.inspectPlantButton,
    fallbackTargetId: TutorialTargetId.addPlantButton,
    borderRadius: 14,
  ),
  TutorialStep(
    title: 'Panduan',
    description:
        'Pelajari informasi mengenai penyakit tanaman tomat, cara penanganan, '
        'dan panduan perawatan.',
    routeName: 'guides',
    targetId: TutorialTargetId.navGuides,
    borderRadius: 14,
  ),
  TutorialStep(
    title: 'Profil',
    description:
        'Kelola informasi akun dan akses pengaturan serta bantuan aplikasi '
        'melalui halaman ini.',
    routeName: 'profile',
    targetId: TutorialTargetId.navProfile,
    borderRadius: 14,
  ),
  TutorialStep(
    title: 'Tutorial Selesai',
    description:
        'Semua sudah siap! Sekarang kamu dapat mulai menggunakan LeafItToMe '
        'untuk membantu merawat tanaman tomatmu.',
    routeName: 'profile',
    targetId: null,
  ),
];
