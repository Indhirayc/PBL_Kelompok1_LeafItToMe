import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../../../../core/utils/disease_label_mapper.dart';
import '../../../../data/datasources/local/app_database.dart';
import '../../../../data/datasources/remote/master_data_source.dart';
import '../../reminders/models/plant_reminder.dart';

class MarketplaceNeedItem {
  final String name;
  final String description;
  final String searchKeyword;
  final IconData icon;

  const MarketplaceNeedItem({
    required this.name,
    required this.description,
    required this.searchKeyword,
    required this.icon,
  });

  Uri get shopeeSearchUri => Uri.parse(
        'https://shopee.co.id/search?keyword=${Uri.encodeComponent(searchKeyword)}',
      );

  Uri get tokopediaSearchUri => Uri.parse(
        'https://www.tokopedia.com/search?q=${Uri.encodeComponent(searchKeyword)}',
      );
}

class PlantingStageModel {
  final String id;
  final int stepNumber;
  final String title;
  final String shortDescription;
  final String description;
  final String? imageAssetPath;
  final IconData icon;
  final List<String> toolsAndMaterials;
  final List<String> steps;
  final List<String> tips;
  final List<String> mistakesToAvoid;
  final List<MarketplaceNeedItem> needs;

  const PlantingStageModel({
    required this.id,
    required this.stepNumber,
    required this.title,
    required this.shortDescription,
    required this.description,
    this.imageAssetPath,
    required this.icon,
    required this.toolsAndMaterials,
    required this.steps,
    required this.tips,
    required this.mistakesToAvoid,
    required this.needs,
  });
}

class DailyCareModel {
  final String id;
  final String title;
  final String subtitle;
  final String description;
  final String purpose;
  final String frequency;
  final IconData icon;
  final String? imageAssetPath;
  final List<String> steps;
  final List<String> toolsAndMaterials;
  final List<String> tips;
  final List<String> avoidances;
  final MarketplaceNeedItem marketplaceNeed;

  ReminderType get relatedReminderType => ReminderType.fromDailyCareId(id);

  const DailyCareModel({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.description,
    required this.purpose,
    required this.frequency,
    required this.icon,
    this.imageAssetPath,
    required this.steps,
    required this.toolsAndMaterials,
    required this.tips,
    required this.avoidances,
    required this.marketplaceNeed,
  });
}

class ToolModel {
  final String id;
  final String name;
  final String tag; // 'Wajib' or 'Opsional'
  final String shortDescription;
  final String fullDescription;
  final Map<String, String> specifications;
  final String tip;
  final IconData icon;
  final String? imageAssetPath;
  final String searchKeyword;

  const ToolModel({
    required this.id,
    required this.name,
    required this.tag,
    required this.shortDescription,
    required this.fullDescription,
    required this.specifications,
    required this.tip,
    required this.icon,
    this.imageAssetPath,
    required this.searchKeyword,
  });
}

class DiseaseModel {
  final String id;
  final String name;
  final String latinName;
  final String category;
  final String severity;
  final Color severityColor;
  final String shortDescription;
  final List<String> symptoms;
  final List<String> preventions;
  final String imageAssetPath;
  final String searchKeyword;

  const DiseaseModel({
    required this.id,
    required this.name,
    required this.latinName,
    required this.category,
    required this.severity,
    required this.severityColor,
    required this.shortDescription,
    required this.symptoms,
    required this.preventions,
    required this.imageAssetPath,
    required this.searchKeyword,
  });
}

abstract final class GuideData {
  // Data bawaan yang selalu tersedia (fallback offline & pemetaan ikon/warna)
  static const List<ToolModel> _bundledTools = [
    ToolModel(
      id: 'pot-tanam',
      name: 'Pot Tanam / Polybag',
      tag: 'Wajib',
      shortDescription: 'Diameter minimal 30-40 cm',
      fullDescription: 'Wadah utama untuk pertumbuhan akar tomat. Memiliki sistem drainase yang baik sangat krusial agar air siraman tidak menggenang di dasar pot.',
      specifications: {
        'Ukuran': 'Diameter 30–40 cm',
        'Bahan': 'Tanah liat, keramik, atau plastik tebal',
        'Drainase': 'Minimal 4–6 lubang di dasar pot',
      },
      tip: 'Pastikan air tidak menggenang di dasar pot untuk mencegah busuk akar.',
      icon: Icons.inventory_2_outlined,
      imageAssetPath: 'assets/images/pot_tanam.jpg',
      searchKeyword: 'pot tanaman diameter 30cm',
    ),
    ToolModel(
      id: 'benih-tomat',
      name: 'Benih Tomat Unggul',
      tag: 'Wajib',
      shortDescription: 'Pilih benih bersertifikat',
      fullDescription: 'Benih tomat unggul atau hibrida (F1) berkualitas tinggi dengan tingkat daya berkecambah di atas 85% dan daya tahan lebih baik terhadap serangan hama & penyakit.',
      specifications: {
        'Varietas': 'Tomat Buah / Tomat Cherry',
        'Sertifikasi': 'Label Resmi Kementan / Benih F1',
        'Kemasan': 'Aluminium foil kedap udara',
      },
      tip: 'Simpan sisa benih di wadah kedap udara dan tempat yang sejuk.',
      icon: Icons.eco_outlined,
      imageAssetPath: 'assets/images/benih_tomat.jpg',
      searchKeyword: 'benih tomat hibrida unggul',
    ),
    ToolModel(
      id: 'media-tanam',
      name: 'Media Tanam Subur',
      tag: 'Wajib',
      shortDescription: 'Tanah, kompos, dan sekam',
      fullDescription: 'Kombinasi media tanam gembur yang kaya nutrisi organik, memiliki porositas tinggi, dan dapat menahan kelembapan tanah secara stabil.',
      specifications: {
        'Komposisi': 'Tanah topsoil : Kompos : Sekam bakar (1:1:1)',
        'pH Ideal': '6.0 – 6.8 (Agak Asam - Netral)',
        'Tekstur': 'Gembur, porus & kaya humus',
      },
      tip: 'Sterilkan media tanam di bawah sinar matahari sebelum digunakan.',
      icon: Icons.landscape_outlined,
      imageAssetPath: 'assets/images/media_tanam.jpg',
      searchKeyword: 'media tanam organik gembur',
    ),
    ToolModel(
      id: 'penyiram-sprayer',
      name: 'Sprayer & Alat Penyiram',
      tag: 'Opsional',
      shortDescription: 'Gunakan aliran air lembut',
      fullDescription: 'Sprayer misting halus untuk membasahi benih pada tahap awal penyemaian, serta gembor berlubang halus untuk menyiram tanaman dewasa tanpa merusak struktur tanah.',
      specifications: {
        'Kapasitas': '1.5 – 2 Litre Sprayer',
        'Nozzle': 'Dapat diatur (Kabut halus s/d Semprotan)',
        'Bahan': 'Plastik HDPE tahan bocor & korosi',
      },
      tip: 'Siramlah langsung di sekeliling pangkal batang, hindari menyiram daun.',
      icon: Icons.water_drop_outlined,
      imageAssetPath: 'assets/images/penyiram_sprayer.jpg',
      searchKeyword: 'sprayer semprotan tanaman 2 liter',
    ),
    ToolModel(
      id: 'ajir-tanaman',
      name: 'Ajir Tanaman (Penyangga)',
      tag: 'Opsional',
      shortDescription: 'Penyangga batang tomat',
      fullDescription: 'Tiang penyangga berbahan bambu atau pipa PVC setinggi 1.5–2 meter untuk menopang batang tomat yang berbuah lebat agar tidak rebah atau patah.',
      specifications: {
        'Tinggi': '1.5 – 2.0 Meter',
        'Bahan': 'Bambu tebal / Pipa PVC / Kayu',
        'Pengikat': 'Tali rami atau tali kain lembut',
      },
      tip: 'Pasang ajir seawal mungkin saat penanaman bibit agar akar tidak rusak.',
      icon: Icons.straighten_outlined,
      imageAssetPath: 'assets/images/ajir_tanaman.jpg',
      searchKeyword: 'ajir bambu penyangga tanaman',
    ),
    ToolModel(
      id: 'pupuk-organik',
      name: 'Pupuk Organik & NPK',
      tag: 'Opsional',
      shortDescription: 'Nutrisi lengkap tanaman',
      fullDescription: 'Pupuk dasar kompos/kandang yang telah terfermentasi matang, serta pupuk NPK dan Kalsium untuk merangsang pertumbuhan bunga dan memperkuat dinding sel buah.',
      specifications: {
        'Pupuk Dasar': 'Kompos matang / Pupuk kandang kambing',
        'Pupuk Susulan': 'NPK 16-16-16 & Kalsium Nitrat',
        'Dosis': '1–2 sendok makan per tanaman',
      },
      tip: 'Berikan pupuk kalsium untuk mencegah pembusukan pada ujung buah.',
      icon: Icons.science_outlined,
      imageAssetPath: 'assets/images/pupuk_organik.jpg',
      searchKeyword: 'pupuk npk 16 16 16 tanaman tomat',
    ),
  ];

  /// Master data aktif yang dipakai UI; diisi ulang dari Firestore/cache
  /// oleh [loadFromFirestore] tanpa mengubah pemakaian di UI.
  static final List<ToolModel> tools = List.of(_bundledTools);

  static const List<DiseaseModel> _bundledDiseases = [
    DiseaseModel(
      id: 'bacterial-spot',
      name: 'Bacterial Spot',
      latinName: 'Xanthomonas spp. • Penyakit Bakteri',
      category: 'Bakteri',
      severity: 'RISIKO SEDANG',
      severityColor: Color(0xFFE65100),
      shortDescription: 'Bercak kecil berwarna cokelat kehitaman muncul pada daun dan dapat meluas hingga menyebabkan daun menguning.',
      symptoms: [
        'Muncul bercak kecil berwarna cokelat kehitaman, terkadang tampak basah, pada permukaan daun.',
        'Bercak dapat membesar dan menyatu, sementara jaringan di sekitarnya menguning lalu mengering.',
        'Pada serangan berat, daun dapat gugur dan bercak kasar juga bisa muncul pada batang atau buah.',
      ],
      preventions: [
        'Siram langsung ke media tanam dan hindari membasahi daun, terutama pada sore atau malam hari.',
        'Beri jarak tanam yang cukup agar sirkulasi udara baik dan daun cepat kering setelah terkena air.',
        'Gunakan benih atau bibit sehat bersertifikat, serta bersihkan alat pemangkasan sebelum digunakan kembali.',
      ],
      imageAssetPath: 'assets/images/bacterial_spot.jpg',
      searchKeyword: 'bakterisida tembaga bacterial spot tomat',
    ),
    DiseaseModel(
      id: 'late-blight',
      name: 'Late Blight',
      latinName: 'Phytophthora infestans • Penyakit Jamur',
      category: 'Jamur (Oomycete)',
      severity: 'RISIKO TINGGI',
      severityColor: Color(0xFFD32F2F),
      shortDescription: 'Bercak kehitaman & basah pada daun dan batang',
      symptoms: [
        'Bercak kehitaman atau cokelat basah tak beraturan di ujung/tepi daun.',
        'Terdapat lapisan seperti kapas/bulu halus keperakan di balik daun saat lembap.',
        'Daun dengan cepat layu, mengering, membusuk, dan menggulung kecokelatan.',
        'Batang dan buah membentuk lesi bercak cokelat gelap bertekstur kasar.',
      ],
      preventions: [
        'Potong dan segera musnahkan daun atau bagian tanaman yang menunjukkan gejala awal.',
        'Hindari menyiram dari atas daun; siramlah langsung ke media tanah di pagi hari.',
        'Beri jarak antar pot minimal 50-60 cm untuk menjaga sirkulasi udara yang lancar.',
        'Semprotkan fungisida berbasis tembaga (copper fungicide) atau bahan organik secara berkala.',
      ],
      imageAssetPath: 'assets/images/late_blight.jpg',
      searchKeyword: 'fungisida tembaga busuk daun late blight',
    ),
    DiseaseModel(
      id: 'leaf-mold',
      name: 'Leaf Mold',
      latinName: 'Passalora fulva • Penyakit Jamur Daun',
      category: 'Jamur Daun',
      severity: 'PERLU PERAWATAN',
      severityColor: Color(0xFFE65100),
      shortDescription: 'Bercak kuning atas & bulu beludru di bawah daun',
      symptoms: [
        'Muncul bercak kuning pucat tak beraturan pada permukaan atas daun bagian bawah.',
        'Tumbuh lapisan beludru abu-abu ke-cokelatan di permukaan bawah daun.',
        'Daun yang terinfeksi berat akan berubah menjadi cokelat keriput dan gugur.',
        'Perkembangan penyakit sangat pesat saat kelembapan udara tinggi (>85%).',
      ],
      preventions: [
        'Tingkatkan ventilasi dan tempatkan tanaman di area yang terkena sinar matahari penuh.',
        'Lakukan pemangkasan (pruning) pada daun-daun tua di bagian bawah tanaman.',
        'Jaga permukaan daun tetap kering dan bersihkan guguran daun di sekitar pot.',
        'Aplikasi fungisida berbahan aktif mankozeb atau larutan pembasmi jamur organik.',
      ],
      imageAssetPath: 'assets/images/leaf_mold.jpg',
      searchKeyword: 'fungisida mancozeb obat jamur daun tomat',
    ),
    DiseaseModel(
      id: 'tylcv',
      name: 'Tomato Yellow Leaf Curl Virus (TYLCV)',
      latinName: 'Begomovirus • Virus Keriting Kuning',
      category: 'Virus Tanaman',
      severity: 'SANGAT MENULAR',
      severityColor: Color(0xFFC62828),
      shortDescription: 'Daun menguning, keriting melengkung & kerdil',
      symptoms: [
        'Helaian daun menguning cerah di tepi dan sela tulang daun (klorosis).',
        'Tepi daun melengkung ke atas seperti cangkir (cupping) dan mengerut kaku.',
        'Pertumbuhan tanaman terhenti, kerdil, dan pembentukan bunga/buah terhambat.',
        'Disebarkan secara cepat oleh serangga Kutu Kebul (Bemisia tabaci).',
      ],
      preventions: [
        'Kendalikan serangga vektor Kutu Kebul dengan minyak mimba (neem oil) atau perangkap kuning.',
        'Pasang kassa/jaring pembatas (insect net) jika menanam di greenhouse.',
        'Cabut dan musnahkan segera tanaman yang terinfeksi parah agar tidak menular.',
        'Pilih dan tanam varietas benih tomat yang resisten terhadap virus keriting.',
      ],
      imageAssetPath: 'assets/images/tylcv.jpg',
      searchKeyword: 'insektisida minyak mimba neem oil kutu kebul',
    ),
  ];

  static final List<DiseaseModel> diseases = List.of(_bundledDiseases);

  static bool _masterLoaded = false;

  /// Muat master data (diseases & tools) dengan urutan:
  /// Firestore (online) → cache SQLite → data bawaan di atas.
  /// Data bawaan tetap dipakai bila Firestore/cache kosong atau gagal.
  static Future<void> loadFromFirestore() async {
    if (_masterLoaded) return;
    _masterLoaded = true;
    try {
      if (Firebase.apps.isEmpty) return;
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final remoteDiseases = await _fetchOrCache('diseases');
      final remoteTools = await _fetchOrCache('tools');

      final parsedDiseases = remoteDiseases
          .map(_diseaseFromMap)
          .whereType<DiseaseModel>()
          .toList();
      if (parsedDiseases.isNotEmpty) {
        diseases
          ..clear()
          ..addAll(parsedDiseases);
      }

      final parsedTools = remoteTools
          .map(_toolFromMap)
          .whereType<ToolModel>()
          .toList();
      if (parsedTools.isNotEmpty) {
        tools
          ..clear()
          ..addAll(parsedTools);
      }
    } catch (e) {
      debugPrint('Gagal memuat master data: $e');
    }
  }

  /// Ambil dari Firestore bila berhasil, selain itu jatuh ke cache lokal.
  static Future<List<Map<String, dynamic>>> _fetchOrCache(String key) async {
    try {
      final remote = await MasterDataSource().fetchCollection(key);
      if (remote.isNotEmpty) {
        await AppDatabase.instance.saveMasterCache(key, remote);
        return remote;
      }
    } catch (e) {
      debugPrint('Master data "$key" tidak tersedia dari Firestore: $e');
    }
    return await AppDatabase.instance.getMasterCache(key) ?? const [];
  }

  static ToolModel? _toolById(String? id) {
    if (id == null) return null;
    for (final tool in _bundledTools) {
      if (tool.id == id) return tool;
    }
    return null;
  }

  static DiseaseModel? _diseaseById(String? id) {
    if (id == null) return null;
    for (final disease in _bundledDiseases) {
      if (DiseaseLabelMapper.matches(disease.id, id)) return disease;
    }
    return null;
  }

  static ToolModel? _toolFromMap(Map<String, dynamic> map) {
    final name = map['name'];
    if (name is! String || name.isEmpty) return null;
    final bundled = _toolById(map['id']?.toString());
    final specifications = map['specifications'];

    return ToolModel(
      id: map['id']?.toString() ?? name.toLowerCase().replaceAll(' ', '-'),
      name: name,
      tag: map['tag']?.toString() ?? bundled?.tag ?? 'Opsional',
      shortDescription:
          map['short_description']?.toString() ??
          bundled?.shortDescription ??
          '',
      fullDescription:
          map['full_description']?.toString() ??
          bundled?.fullDescription ??
          '',
      specifications:
          specifications is Map
          ? specifications.map(
              (key, value) => MapEntry(key.toString(), value?.toString() ?? ''),
            )
          : (bundled?.specifications ?? const {}),
      tip: map['tip']?.toString() ?? bundled?.tip ?? '',
      icon: bundled?.icon ?? Icons.agriculture_rounded,
      imageAssetPath: map['image_asset_path']?.toString() ?? bundled?.imageAssetPath,
      searchKeyword: map['search_keyword']?.toString() ?? bundled?.searchKeyword ?? '',
    );
  }

  static DiseaseModel? _diseaseFromMap(Map<String, dynamic> map) {
    final rawName = map['name'];
    if (rawName is! String || rawName.isEmpty) return null;
    final rawId = map['id']?.toString();
    final label =
        DiseaseLabelMapper.resolve(rawId) ??
        DiseaseLabelMapper.resolve(map['label_code']?.toString()) ??
        DiseaseLabelMapper.resolve(rawName);
    final bundled = _diseaseById(rawId ?? label?.documentId ?? rawName);

    return DiseaseModel(
      id:
          rawId ??
          label?.documentId ??
          rawName.toLowerCase().replaceAll(' ', '-'),
      name: label?.canonicalName ?? rawName,
      latinName: map['latin_name']?.toString() ?? bundled?.latinName ?? '',
      category: map['category']?.toString() ?? bundled?.category ?? '',
      severity: map['severity']?.toString() ?? bundled?.severity ?? '',
      severityColor:
          map['severity_color'] is int
          ? Color(map['severity_color'] as int)
          : (bundled?.severityColor ?? const Color(0xFFE65100)),
      shortDescription:
          map['short_description']?.toString() ??
          bundled?.shortDescription ??
          '',
      symptoms: _stringList(map['symptoms']) ?? bundled?.symptoms ?? const [],
      preventions:
          _stringList(map['preventions']) ?? bundled?.preventions ?? const [],
      imageAssetPath:
          map['image_asset_path']?.toString() ??
          bundled?.imageAssetPath ??
          '',
      searchKeyword:
          map['search_keyword']?.toString() ??
          bundled?.searchKeyword ??
          '',
    );
  }

  static List<String>? _stringList(Object? value) {
    if (value is! List) return null;
    return value.whereType<String>().toList();
  }

  static const List<PlantingStageModel> plantingStages = [
    PlantingStageModel(
      id: 'persiapan-benih',
      stepNumber: 1,
      title: 'Persiapan Benih',
      shortDescription:
          'Pilih dan uji daya kecambah benih tomat unggul sebelum disemai.',
      description:
          'Pilih benih berkualitas dengan daya kecambah tinggi, bebas hama, dan berasal dari kemasan tersegel untuk memastikan tanaman tumbuh kuat sejak awal.',
      imageAssetPath: 'assets/images/benih_tomat.jpg',
      icon: Icons.eco_outlined,
      toolsAndMaterials: [
        'Benih tomat unggul (varietas tomat buah atau cherry)',
        'Air hangat kuku atau air bersih',
        'Wadah kecil atau gelas bersih',
        'Tisu atau kain lembap bersih',
      ],
      steps: [
        'Periksa tanggal kedaluwarsa dan keutuhan kemasan benih sebelum dibuka.',
        'Rendam benih dalam air bersih bersuhu ruang selama 2–4 jam untuk membantu melunakkan kulit benih.',
        'Pisahkan benih yang tenggelam (berisi) dari benih yang mengapung terus-menerus.',
        'Tiriskan benih di atas tisu lembap sebelum dipindahkan ke media semai.',
      ],
      tips: [
        'Simpan sisa benih dalam wadah kedap udara di tempat sejuk dan kering.',
        'Gunakan air bersih tanpa campuran bahan kimia keras saat perendaman.',
      ],
      mistakesToAvoid: [
        'Menggunakan air panas mendidih karena dapat merusak embrio benih.',
        'Menyemai benih kedaluwarsa atau berjamur.',
      ],
      needs: [
        MarketplaceNeedItem(
          name: 'Benih Tomat Unggul',
          description: 'Pilih benih tomat kemasan tersegel dengan daya tumbuh baik.',
          searchKeyword: 'benih tomat hibrida unggul',
          icon: Icons.eco_outlined,
        ),
        MarketplaceNeedItem(
          name: 'Sprayer Semprotan Halus',
          description: 'Untuk menjaga kelembapan benih saat perkecambahan.',
          searchKeyword: 'sprayer semprotan tanaman halus',
          icon: Icons.water_drop_outlined,
        ),
      ],
    ),
    PlantingStageModel(
      id: 'persiapan-media-tanam',
      stepNumber: 2,
      title: 'Persiapan Media Tanam',
      shortDescription:
          'Campurkan tanah subur, kompos matang, dan sekam agar gembur dan porus.',
      description:
          'Siapkan media tanam yang gembur, kaya bahan organik, dan memiliki drainase lancar agar akar tomat tidak mudah mengalami busuk akar.',
      imageAssetPath: 'assets/images/media_tanam.jpg',
      icon: Icons.landscape_outlined,
      toolsAndMaterials: [
        'Tanah lapisan atas (topsoil) yang gembur',
        'Kompos atau pupuk kandang matang',
        'Sekam bakar atau cocopeat',
        'Pot atau polybag berlubang drainase (diameter 30–40 cm)',
        'Sekop kecil',
      ],
      steps: [
        'Campurkan tanah, kompos matang, dan sekam bakar dengan perbandingan 1:1:1 hingga merata.',
        'Pastikan tidak ada batu tajam, plastik, atau sisa akar gulma di dalam campuran.',
        'Periksa lubang drainase di dasar pot atau polybag agar air berlebih mudah keluar.',
        'Isi wadah hingga sekitar 3–5 cm di bawah bibir pot.',
      ],
      tips: [
        'Jemur media tanam di bawah sinar matahari selama 1–2 hari sebelum dipakai untuk mengurangi patogen.',
        'Pastikan kompos yang dipakai sudah benar-benar matang (tidak berbau menyengat dan tidak panas).',
      ],
      mistakesToAvoid: [
        'Menggunakan tanah liat padat tanpa campuran bahan organik atau sekam.',
        'Memakai wadah tanpa lubang pembuangan air.',
      ],
      needs: [
        MarketplaceNeedItem(
          name: 'Media Tanam Organik Siap Pakai',
          description: 'Campuran tanah, kompos, dan sekam yang sudah gembur.',
          searchKeyword: 'media tanam organik gembur',
          icon: Icons.landscape_outlined,
        ),
        MarketplaceNeedItem(
          name: 'Polybag / Pot Tanam 30–40 cm',
          description: 'Wadah tanam yang cukup luas untuk perakaran tomat.',
          searchKeyword: 'pot tanaman diameter 30cm polybag',
          icon: Icons.inventory_2_outlined,
        ),
        MarketplaceNeedItem(
          name: 'Sekop Taman Mini',
          description: 'Memudahkan pencampuran dan pengisian media ke pot.',
          searchKeyword: 'sekop kecil berkebun',
          icon: Icons.handyman_outlined,
        ),
      ],
    ),
    PlantingStageModel(
      id: 'penyemaian',
      stepNumber: 3,
      title: 'Penyemaian',
      shortDescription:
          'Semai benih di tray atau pot kecil dengan kelembapan terjaga.',
      description:
          'Semaikan benih di lingkungan terkontrol untuk menumbuhkan bibit muda yang sehat dan seragam sebelum dipindahkan ke wadah tanam utama.',
      imageAssetPath: 'assets/images/guide/penyemaian.jpg',
      icon: Icons.grain_outlined,
      toolsAndMaterials: [
        'Tray semai atau gelas semai berlubang',
        'Media semai halus (campuran kompos dan cocopeat/sekam)',
        'Benih tomat yang telah direndam',
        'Sprayer kabut halus',
      ],
      steps: [
        'Isi lubang tray semai dengan media halus lalu basahi secukupnya dengan sprayer.',
        'Buat lubang tanam sedalam sekitar 0,5–1 cm di tiap lubang.',
        'Masukkan 1–2 benih per lubang, kemudian tutup tipis dengan media halus.',
        'Letakkan tray di tempat teduh yang terang dan semprot halus pagi/sore bila permukaan mulai kering.',
      ],
      tips: [
        'Setelah kecambah muncul (umumnya 5–7 hari), perkenalkan bibit ke cahaya matahari pagi secara bertahap.',
        'Jaga media tetap lembap, bukan tergenang.',
      ],
      mistakesToAvoid: [
        'Menanam benih terlalu dalam sehingga kecambah sulit menembus permukaan.',
        'Menyiram dengan aliran air deras yang dapat menghanyutkan benih.',
      ],
      needs: [
        MarketplaceNeedItem(
          name: 'Tray Semai Bibit',
          description: 'Membantu pertumbuhan bibit rapi dan mudah dipindahkan.',
          searchKeyword: 'tray semai bibit tanaman',
          icon: Icons.grid_view_outlined,
        ),
        MarketplaceNeedItem(
          name: 'Sprayer Misting Halus',
          description: 'Menyiram semaian tanpa menggeser posisi benih.',
          searchKeyword: 'sprayer semprotan tanaman 2 liter',
          icon: Icons.water_drop_outlined,
        ),
      ],
    ),
    PlantingStageModel(
      id: 'pemindahan-bibit',
      stepNumber: 4,
      title: 'Pemindahan Bibit',
      shortDescription:
          'Pindahkan bibit berumur 3–4 minggu (4–5 daun sejati) ke pot utama.',
      description:
          'Pindahkan bibit setelah memiliki perakaran cukup kuat dan minimal 4 daun sejati agar siap beradaptasi di wadah tanam permanen.',
      imageAssetPath: 'assets/images/guide/pemindahan_bibit.jpg',
      icon: Icons.move_down_outlined,
      toolsAndMaterials: [
        'Bibit tomat sehat berdaun 4–5 helai',
        'Pot atau polybag utama berisi media tanam lembap',
        'Sekop kecil atau sendok tanam',
        'Air untuk penyiraman awal',
      ],
      steps: [
        'Lakukan pemindahan pada sore hari untuk mengurangi stres panas pada bibit.',
        'Siram ringan media semai agar tanah menempel pada akar saat diangkat.',
        'Buat lubang di tengah pot utama seukuran bola akar bibit.',
        'Angkat bibit bersama tanah di akarnya secara hati-hati, tanam, dan padatkan tanah di sekeliling pangkal batang.',
      ],
      tips: [
        'Pegang daun atau bola akar saat memindahkan, hindari menjepit batang muda secara langsung.',
        'Siram perlahan setelah tanam agar akar segera menyatu dengan media baru.',
      ],
      mistakesToAvoid: [
        'Memindahkan bibit di siang terik yang menyebabkan bibit cepat layu.',
        'Mencabut paksa bibit hingga akar serabut putus.',
      ],
      needs: [
        MarketplaceNeedItem(
          name: 'Polybag / Pot Utama',
          description: 'Wadah berdiameter 30–40 cm untuk tumbuh kembang hingga panen.',
          searchKeyword: 'pot tanaman diameter 30cm',
          icon: Icons.inventory_2_outlined,
        ),
        MarketplaceNeedItem(
          name: 'Sekop Tanam Mini',
          description: 'Membuat lubang tanam dan mengangkat bola akar dengan rapi.',
          searchKeyword: 'sekop taman mini',
          icon: Icons.handyman_outlined,
        ),
      ],
    ),
    PlantingStageModel(
      id: 'penanaman',
      stepNumber: 5,
      title: 'Penanaman',
      shortDescription:
          'Atur kedalaman tanam, jarak antar pot, dan pasang ajir sejak awal.',
      description:
          'Atur posisi tanam dan pasang ajir sejak awal untuk mencegah gangguan akar di kemudian hari serta menjaga sirkulasi udara antar tanaman.',
      imageAssetPath: 'assets/images/pot_tanam.jpg',
      icon: Icons.yard_outlined,
      toolsAndMaterials: [
        'Ajir bambu atau penyangga setinggi 1,5–2 meter',
        'Tali rami atau tali kain lembut',
        'Mulsa jerami atau sekam tipis (opsional)',
      ],
      steps: [
        'Pastikan pot memiliki jarak antar tanaman minimal 40–60 cm agar daun tidak saling menutupi.',
        'Tancapkan ajir sekitar 5–8 cm di samping pangkal batang sebelum akar melebar.',
        'Ikat batang secara longgar membentuk angka delapan agar tidak mencekik pertumbuhan batang.',
        'Tambahkan lapisan tipis sekam atau jerami di permukaan media untuk menjaga kelembapan.',
      ],
      tips: [
        'Tempatkan pot di area teduh parsial selama 2–3 hari pertama setelah pindah tanam, lalu geser ke area bercahaya penuh.',
      ],
      mistakesToAvoid: [
        'Menancapkan ajir terlalu dekat ke batang utama atau saat tanaman sudah besar.',
        'Mengikat batang terlalu kencang dengan kawat atau tali tajam.',
      ],
      needs: [
        MarketplaceNeedItem(
          name: 'Ajir Penyangga Tanaman',
          description: 'Menopang batang tomat agar kokoh dan tidak patah saat berbuah.',
          searchKeyword: 'ajir bambu penyangga tanaman',
          icon: Icons.straighten_outlined,
        ),
        MarketplaceNeedItem(
          name: 'Tali Rami Pengikat Tanaman',
          description: 'Tali lembut yang aman untuk mengikat batang ke ajir.',
          searchKeyword: 'tali rami tanaman',
          icon: Icons.link_rounded,
        ),
      ],
    ),
    PlantingStageModel(
      id: 'perawatan-awal',
      stepNumber: 6,
      title: 'Perawatan Awal',
      shortDescription:
          'Penuhi sinar matahari 6–8 jam, siram rutin, dan berikan nutrisi dasar.',
      description:
          'Rawat tanaman secara optimal pada fase vegetatif awal untuk membentuk akar, batang, dan daun yang kokoh sebagai fondasi pembungaan.',
      imageAssetPath: 'assets/images/pupuk_organik.jpg',
      icon: Icons.spa_outlined,
      toolsAndMaterials: [
        'Gembor atau alat penyiram berlubang halus',
        'Kompos matang atau pupuk organik/NPK sesuai aturan pakai',
        'Gunting pangkas bersih',
      ],
      steps: [
        'Pastikan tanaman mendapatkan sinar matahari langsung 6–8 jam setiap hari.',
        'Siram pangkal batang pada pagi hari saat lapisan atas media mulai mengering.',
        'Bersihkan gulma yang tumbuh di sekitar pot agar tidak merebut nutrisi.',
        'Berikan pupuk susulan sesuai petunjuk label setelah tanaman beradaptasi (sekitar 2 minggu setelah tanam).',
      ],
      tips: [
        'Selalu arahkan air siraman ke media tanah, bukan ke permukaan daun, untuk menekan risiko jamur.',
      ],
      mistakesToAvoid: [
        'Memberikan pupuk kimia berlebihan hingga menyebabkan daun terbakar.',
        'Membiarkan media terus basah becek sepanjang hari.',
      ],
      needs: [
        MarketplaceNeedItem(
          name: 'Pupuk Organik / Kompos Matang',
          description: 'Mendukung kesuburan media pada fase awal pertumbuhan.',
          searchKeyword: 'pupuk kompos organik tanaman tomat',
          icon: Icons.science_outlined,
        ),
        MarketplaceNeedItem(
          name: 'Alat Penyiram Tanaman (Gembor)',
          description: 'Memudahkan penyiraman lembut langsung ke pangkal batang.',
          searchKeyword: 'gembor penyiram tanaman',
          icon: Icons.water_drop_outlined,
        ),
      ],
    ),
    PlantingStageModel(
      id: 'pemantauan-pertumbuhan',
      stepNumber: 7,
      title: 'Pemantauan Pertumbuhan',
      shortDescription:
          'Pantau tunas air, bunga, serta periksa daun secara berkala dengan LeafItToMe.',
      description:
          'Pantau pertumbuhan tanaman secara rutin untuk mendeteksi gejala penyakit daun atau gangguan hama lebih cepat sebelum menyebar ke seluruh tanaman.',
      imageAssetPath: 'assets/images/ajir_tanaman.jpg',
      icon: Icons.monitor_heart_outlined,
      toolsAndMaterials: [
        'Gunting pangkas bersih',
        'Tali pengikat tambahan',
        'Aplikasi LeafItToMe untuk pemindaian daun',
      ],
      steps: [
        'Periksa bagian atas dan bawah daun secara rutin untuk mendeteksi bercak, serangga, atau daun menguning.',
        'Pangkas tunas air di ketiak daun dan daun tua bagian bawah yang menyentuh tanah.',
        'Periksa ikatan batang pada ajir seiring bertambahnya tinggi tanaman.',
        'Lakukan pemindaian daun melalui LeafItToMe bila muncul perubahan warna atau bercak mencurigakan.',
      ],
      tips: [
        'Bersihkan gunting pangkas dengan alkohol sebelum berpindah ke tanaman lain agar penyakit tidak menular.',
      ],
      mistakesToAvoid: [
        'Menunggu gejala bercak menyebar luas sebelum melakukan pemeriksaan.',
        'Membiarkan daun sakit yang gugur menumpuk di permukaan pot.',
      ],
      needs: [
        MarketplaceNeedItem(
          name: 'Gunting Pangkas Tanaman',
          description: 'Untuk memangkas tunas air dan daun tua dengan potongan bersih.',
          searchKeyword: 'gunting pangkas tanaman',
          icon: Icons.content_cut_outlined,
        ),
        MarketplaceNeedItem(
          name: 'Pupuk NPK Seimbang',
          description: 'Mendukung fase pembungaan dan pembentukan bakal buah.',
          searchKeyword: 'pupuk npk 16 16 16 tanaman tomat',
          icon: Icons.science_outlined,
        ),
      ],
    ),
    PlantingStageModel(
      id: 'masa-panen',
      stepNumber: 8,
      title: 'Masa Panen',
      shortDescription:
          'Petik buah tomat matang penuh atau mulai memerah dengan tangkainya.',
      description:
          'Panen tomat pada umur 60–90 hari setelah tanam sesuai varietas, lalu petik dengan tepat untuk menjaga kualitas rasa dan merangsang buah berikutnya.',
      imageAssetPath: 'assets/images/guide/masa_panen.jpg',
      icon: Icons.shopping_basket_outlined,
      toolsAndMaterials: [
        'Gunting panen atau pisau kecil bersih',
        'Keranjang atau wadah panen berventilasi',
      ],
      steps: [
        'Amati perubahan warna buah dari hijau menjadi kemerahan merata atau sesuai karakter varietas.',
        'Panen pada pagi hari ketika suhu masih sejuk agar kesegaran buah terjaga.',
        'Potong atau putar tangkai buah perlahan agar cabang tanaman tidak patah.',
        'Simpan hasil panen di tempat sejuk dan kering tanpa menumpuk buah terlalu tinggi.',
      ],
      tips: [
        'Panen secara bertahap setiap 2–3 hari sekali saat buah mulai matang serempak.',
      ],
      mistakesToAvoid: [
        'Menarik buah dengan keras hingga merusak tangkai bunga atau cabang produktif.',
        'Membiarkan buah terlalu matang membusuk di pohon sehingga mengundang hama.',
      ],
      needs: [
        MarketplaceNeedItem(
          name: 'Gunting Panen Buah',
          description: 'Memotong tangkai buah dengan rapi tanpa melukai cabang.',
          searchKeyword: 'gunting panen buah tanaman',
          icon: Icons.content_cut_outlined,
        ),
        MarketplaceNeedItem(
          name: 'Pupuk Kalsium Tanaman',
          description: 'Membantu menjaga ketahanan buah agar tidak mudah pecah atau busuk ujung.',
          searchKeyword: 'pupuk kalsium tanaman tomat',
          icon: Icons.science_outlined,
        ),
      ],
    ),
  ];

  static const List<DailyCareModel> dailyCares = [
    DailyCareModel(
      id: 'penyiraman',
      title: 'Penyiraman',
      subtitle: '1x sehari (pagi) atau saat media mulai kering',
      description:
          'Menjaga kelembapan media tanam secara seimbang dengan menyiram langsung ke area pangkal batang.',
      purpose:
          'Memastikan akar memperoleh air yang cukup untuk transportasi nutrisi tanpa membuat media tergenang.',
      frequency: 'Pagi hari (sekitar 06.30–08.30) atau saat 2 cm lapisan atas tanah terasa kering.',
      icon: Icons.water_drop_outlined,
      imageAssetPath: 'assets/images/penyiram_sprayer.jpg',
      steps: [
        'Periksa kelembapan media dengan menekan tanah sedalam sekitar 2 cm.',
        'Jika terasa kering, siram perlahan ke sekeliling pangkal batang hingga air meresap merata.',
        'Hentikan penyiraman ketika air mulai menetes sedikit dari lubang drainase bawah pot.',
      ],
      toolsAndMaterials: [
        'Gembor berlubang halus atau sprayer',
        'Air bersih bersuhu ruang',
      ],
      tips: [
        'Siram di pagi hari agar kelebihan air cepat menguap dan tidak memicu jamur pada malam hari.',
        'Sesuaikan intensitas penyiraman saat musim hujan atau cuaca sangat terik.',
      ],
      avoidances: [
        'Menyiram langsung ke daun pada sore atau malam hari.',
        'Menyiram berlebih hingga pot tergenang dan menyebabkan busuk akar.',
      ],
      marketplaceNeed: MarketplaceNeedItem(
        name: 'Gembor & Sprayer Penyiram',
        description:
            'Alat siram berlubang halus agar air meresap lembut ke pangkal batang.',
        searchKeyword: 'gembor sprayer penyiram tanaman',
        icon: Icons.water_drop_outlined,
      ),
    ),
    DailyCareModel(
      id: 'pemupukan',
      title: 'Pemupukan',
      subtitle: 'Berkala sesuai fase tumbuh & petunjuk kemasan',
      description:
          'Pemberian nutrisi tambahan seperti kompos matang atau pupuk seimbang untuk mendukung pertumbuhan daun, bunga, dan buah.',
      purpose:
          'Menggantikan unsur hara di dalam media pot yang berkurang selama pertumbuhan tanaman.',
      frequency: 'Mengikuti fase pertumbuhan (awal vegetatif hingga pembungaan) sesuai takaran aman pada kemasan pupuk.',
      icon: Icons.science_outlined,
      imageAssetPath: 'assets/images/pupuk_organik.jpg',
      steps: [
        'Pastikan media tanam dalam kondisi cukup lembap sebelum pemupukan.',
        'Taburkan atau kocorkan pupuk sesuai dosis pada label produk di sekitar tajuk akar, bukan menempel ke batang.',
        'Siram ringan setelah pemupukan padat agar nutrisi larut merata ke media.',
      ],
      toolsAndMaterials: [
        'Kompos matang / pupuk organik atau pupuk NPK sesuai kebutuhan',
        'Sendok takar',
        'Air untuk penyiraman ringan',
      ],
      tips: [
        'Selalu baca aturan pakai pada kemasan produk yang digunakan.',
        'Tambahkan kompos matang di permukaan media bila tanah terlihat menyusut.',
      ],
      avoidances: [
        'Memberikan pupuk melebihi anjuran karena dapat membakar akar (over-fertilizing).',
        'Menumpuk pupuk tepat menempel pada batang utama.',
      ],
      marketplaceNeed: MarketplaceNeedItem(
        name: 'Pupuk Organik & NPK Tomat',
        description:
            'Nutrisi lengkap untuk mendukung pertumbuhan daun, bunga, dan buah tomat.',
        searchKeyword: 'pupuk npk 16 16 16 tanaman tomat',
        icon: Icons.science_outlined,
      ),
    ),
    DailyCareModel(
      id: 'pemangkasan',
      title: 'Pemangkasan',
      subtitle: 'Berkala saat tunas air atau daun tua muncul',
      description:
          'Membuang tunas air (wiwil) di ketiak daun serta daun tua bagian bawah yang sudah menguning atau menyentuh tanah.',
      purpose:
          'Memfokuskan energi tanaman pada batang produktif, buah, serta meningkatkan sirkulasi udara.',
      frequency: 'Diperiksa setiap 1–2 minggu sekali sesuai pertumbuhan tunas baru.',
      icon: Icons.content_cut_outlined,
      imageAssetPath: 'assets/images/guide/pemangkasan.jpg',
      steps: [
        'Bersihkan bilah gunting pangkas dengan alkohol atau air sabun sebelum digunakan.',
        'Identifikasi tunas air kecil yang tumbuh di sudut antara batang utama dan cabang daun.',
        'Potong tunas air dan daun tua bagian bawah yang menyentuh media dengan potongan rapi.',
        'Buang potongan daun yang sakit ke tempat sampah tertutup (jangan dijadikan kompos).',
      ],
      toolsAndMaterials: [
        'Gunting pangkas tajam dan bersih',
        'Kain bersih / alkohol untuk sterilisasi alat',
      ],
      tips: [
        'Lakukan pemangkasan di pagi hari agar luka potongan cepat mengering.',
      ],
      avoidances: [
        'Memangkas terlalu banyak daun sehat sekaligus hingga tanaman kehilangan kemampuan fotosintesis.',
        'Menggunakan gunting kotor berpindah antar tanaman tanpa dibersihkan.',
      ],
      marketplaceNeed: MarketplaceNeedItem(
        name: 'Gunting Pangkas Tanaman',
        description:
            'Memotong tunas air dan daun tua dengan hasil potongan bersih dan rapi.',
        searchKeyword: 'gunting pangkas tanaman',
        icon: Icons.content_cut_outlined,
      ),
    ),
    DailyCareModel(
      id: 'pembersihan-gulma',
      title: 'Pembersihan Gulma',
      subtitle: 'Rutin saat terlihat rumput liar di pot',
      description:
          'Mencabut rumput liar dan membersihkan daun gugur atau kotoran organik di permukaan media tanam.',
      purpose:
          'Mencegah persaingan air dan nutrisi serta menghilangkan tempat persembunyian hama dan spora jamur.',
      frequency: 'Setiap kali melakukan penyiraman atau pemeriksaan harian.',
      icon: Icons.cleaning_services_outlined,
      imageAssetPath: 'assets/images/guide/pembersihan_gulma.jpg',
      steps: [
        'Cabut gulma muda beserta akarnya secara perlahan agar tidak mengganggu akar tomat.',
        'Kumpulkan daun kering atau rontok di atas permukaan pot.',
        'Gemburkan ringan permukaan media bila mulai memadat tanpa melukai akar.',
      ],
      toolsAndMaterials: [
        'Sarung tangan berkebun (opsional)',
        'Sekop kecil / garpu taman mini',
      ],
      tips: [
        'Cabut gulma saat tanah agak lembap karena akarnya lebih mudah terangkat utuh.',
      ],
      avoidances: [
        'Membiarkan gulma berbunga dan menyebarkan biji di dalam pot.',
        'Membiarkan daun busuk menempel pada permukaan media.',
      ],
      marketplaceNeed: MarketplaceNeedItem(
        name: 'Sekop & Garpu Taman Mini',
        description:
            'Membantu membersihkan gulma dan menggemburkan permukaan media tanam.',
        searchKeyword: 'sekop garpu taman mini berkebun',
        icon: Icons.handyman_outlined,
      ),
    ),
    DailyCareModel(
      id: 'pengendalian-hama',
      title: 'Pengendalian Hama',
      subtitle: 'Pencegahan & tindakan dini saat gejala muncul',
      description:
          'Pemeriksaan hama seperti kutu daun, ulat, atau lalat putih serta pengendalian bertahap dimulai dari cara mekanis atau bahan ramah lingkungan.',
      purpose:
          'Menjaga daun dan buah tetap sehat tanpa ketergantungan bahan kimia keras.',
      frequency: 'Cek bagian bawah daun setiap 2–3 hari sekali.',
      icon: Icons.bug_report_outlined,
      imageAssetPath: 'assets/images/guide/pengendalian_hama.jpg',
      steps: [
        'Periksa bagian bawah daun muda, pucuk, dan pangkal batang untuk melihat keberadaan hama.',
        'Bersihkan hama dalam jumlah sedikit secara manual atau semprot dengan aliran air lembut.',
        'Bila serangan berlanjut, gunakan pestisida nabati (seperti ekstrak mimba/neem oil) sesuai petunjuk label.',
        'Pisahkan pot yang terserang berat dari tanaman sehat lainnya.',
      ],
      toolsAndMaterials: [
        'Sprayer bersih',
        'Pestisida nabati sesuai kebutuhan (opsional)',
        'Sarung tangan',
      ],
      tips: [
        'Penyemprotan bahan pengendali sebaiknya dilakukan pada sore hari agar tidak membakar daun di bawah terik matahari.',
      ],
      avoidances: [
        'Menyemprot pestisida di siang terik atau melebihi dosis anjuran.',
        'Mengabaikan koloni kutu daun di balik daun muda.',
      ],
      marketplaceNeed: MarketplaceNeedItem(
        name: 'Pestisida Nabati (Neem Oil)',
        description:
            'Pengendali hama ramah lingkungan untuk kutu daun, lalat putih, dan ulat.',
        searchKeyword: 'pestisida nabati neem oil tanaman',
        icon: Icons.bug_report_outlined,
      ),
    ),
    DailyCareModel(
      id: 'pemeriksaan-daun',
      title: 'Pemeriksaan Kondisi Daun',
      subtitle: 'Rutin 2–3 hari sekali & saat warna berubah',
      description:
          'Mengamati warna, bercak, lengkungan, atau kelayuan pada daun dan memindainya dengan fitur deteksi LeafItToMe.',
      purpose:
          'Mendeteksi penyakit daun seperti Bacterial Spot, Late Blight, Leaf Mold, atau TYLCV sejak dini.',
      frequency: 'Setiap 2–3 hari sekali atau segera ketika tampak perubahan pada daun.',
      icon: Icons.document_scanner_outlined,
      imageAssetPath: 'assets/images/guide/pemeriksaan_daun.jpg',
      steps: [
        'Amati permukaan atas dan bawah daun di pencahayaan alami yang terang.',
        'Perhatikan apakah ada bercak cokelat/hitam, lapisan beludru abu-abu, daun menggulung, atau menguning.',
        'Ambil foto daun yang jelas menggunakan fitur Deteksi LeafItToMe untuk memantau kondisinya.',
        'Catat perubahan pada riwayat tanaman sebagai pembanding di pemeriksaan berikutnya.',
      ],
      toolsAndMaterials: [
        'Aplikasi LeafItToMe',
        'Pencahayaan alami yang cukup saat memotret daun',
      ],
      tips: [
        'Fokuskan kamera pada satu helai daun yang menunjukkan gejala agar hasil pemindaian lebih akurat.',
      ],
      avoidances: [
        'Memotret daun dalam kondisi sangat gelap, buram, atau terhalang bayangan tebal.',
      ],
      marketplaceNeed: MarketplaceNeedItem(
        name: 'Fungisida & Perawatan Daun Tomat',
        description:
            'Perlindungan tambahan bila ditemukan gejala jamur atau bercak pada daun.',
        searchKeyword: 'fungisida tanaman tomat bercak daun',
        icon: Icons.document_scanner_outlined,
      ),
    ),
    DailyCareModel(
      id: 'pemantauan-pertumbuhan',
      title: 'Pemantauan Pertumbuhan',
      subtitle: 'Mingguan hingga masa berbuah',
      description:
          'Mencatat tinggi batang, jumlah bunga, kekokohan ajir, dan perkembangan buah dari minggu ke minggu.',
      purpose:
          'Memastikan tanaman tumbuh optimal dan segera memperbaiki penopang atau penempatan cahaya bila diperlukan.',
      frequency: 'Setiap 1 minggu sekali.',
      icon: Icons.trending_up_rounded,
      imageAssetPath: 'assets/images/ajir_tanaman.jpg',
      steps: [
        'Periksa kekokohan batang dan posisi ikatan pada ajir agar tidak tertekan seiring membesarnya batang.',
        'Tambahkan ikatan baru pada bagian batang yang bertambah tinggi.',
        'Pastikan tanaman tetap menerima sinar matahari cukup dan tidak ternaungi.',
        'Periksa perkembangan bunga dan bakal buah yang mulai terbentuk.',
      ],
      toolsAndMaterials: [
        'Tali rami / tali kain tambahan',
        'Ajir penyangga',
        'Catatan perkembangan tanaman',
      ],
      tips: [
        'Guncangkan lembut batang atau ajir di pagi hari saat berbunga untuk membantu penyerbukan alami.',
      ],
      avoidances: [
        'Membiarkan cabang berbuah lebat menggantung tanpa penopang.',
        'Mengikat batang terlalu kencang sehingga menghambat aliran nutrisi.',
      ],
      marketplaceNeed: MarketplaceNeedItem(
        name: 'Ajir & Tali Pengikat Tanaman',
        description:
            'Penyangga batang agar tanaman tomat tetap kokoh hingga masa berbuah.',
        searchKeyword: 'ajir bambu dan tali rami tanaman',
        icon: Icons.straighten_outlined,
      ),
    ),
  ];
}
