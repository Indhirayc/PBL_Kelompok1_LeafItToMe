import 'package:cloud_firestore/cloud_firestore.dart';

class ScanRecordModel {
  final String id;
  final String userId;
  final String? plantId;
  final String? plantName;
  final String? plantLocation;
  final String diseaseName;
  final double confidence;
  final String localImagePath;
  final String? cloudImageUrl;
  final String? notes;
  final DateTime scannedAt;
  final bool isSynced;

  ScanRecordModel({
    required this.id,
    required this.userId,
    this.plantId,
    this.plantName,
    this.plantLocation,
    required this.diseaseName,
    required this.confidence,
    required this.localImagePath,
    this.cloudImageUrl,
    this.notes,
    required this.scannedAt,
    this.isSynced = false,
  });

  // Kolom harus persis sama dengan tabel `scans` milik teman Anda.
  // plant_name / plant_location TIDAK dimasukkan karena bukan kolom tabel.
  Map<String, dynamic> toSqliteMap() {
    return {
      'id': id,
      'user_id': userId,
      'plant_id': plantId,
      'disease_label': diseaseName,
      'confidence': confidence,
      'local_image_path': localImagePath,
      'cloud_image_url': cloudImageUrl,
      'notes': notes,
      'scanned_at': scannedAt.toUtc().toIso8601String(),
      'sync_status': isSynced ? 'synced' : 'pending',
    };
  }

  factory ScanRecordModel.fromSqliteMap(Map<String, dynamic> map) {
    return ScanRecordModel(
      id: map['id'] as String,
      userId: map['user_id'] as String,
      plantId: map['plant_id'] as String?,
      plantName: map['plant_name'] as String?,
      plantLocation: map['plant_location'] as String?,
      diseaseName: (map['disease_label'] ?? map['disease_name']) as String,
      confidence: (map['confidence'] as num).toDouble(),
      localImagePath: (map['local_image_path'] as String?) ?? '',
      cloudImageUrl: map['cloud_image_url'] as String?,
      notes: map['notes'] as String?,
      scannedAt: DateTime.parse(map['scanned_at'] as String),
      isSynced: map['sync_status'] == null
          ? (map['is_synced'] as int? ?? 0) == 1
          : map['sync_status'] == 'synced',
    );
  }

  Map<String, dynamic> toFirestore() {
    return {
      'id': id,
      'user_id': userId,
      'disease_name': diseaseName,
      'confidence': confidence,
      'cloud_image_url': cloudImageUrl,
      'notes': notes,
      'scanned_at': Timestamp.fromDate(scannedAt),
      if (plantId != null) 'plant_id': plantId,
    };
  }

  // Dipakai ScanApiSource.saveScan() & updateScan().
  // id_pengguna tidak dikirim dari client; server mengambilnya dari Bearer token.
  Map<String, dynamic> toApiJson() {
    return {
      'id_riwayat': id,
      'id_tanaman': plantId,
      'nama_tanaman': plantName,
      'lokasi': plantLocation,
      'nama_penyakit': diseaseName,
      'confidence_score': confidence,
      'tanggal_pemeriksaan': scannedAt.toUtc().toIso8601String(),
      'catatan': notes,
      'foto_daun': localImagePath,
      'cloud_image_url': cloudImageUrl,
    };
  }

  factory ScanRecordModel.fromApiJson(
    Map<String, dynamic> json, {
    String localImagePath = '',
  }) {
    final scannedRaw = json['tanggal_pemeriksaan'] as String?;
    final parsedScannedAt = scannedRaw != null
        ? (DateTime.tryParse(
                scannedRaw.contains('T')
                    ? scannedRaw
                    : '${scannedRaw.replaceFirst(' ', 'T')}Z',
              )?.toUtc() ??
              DateTime.now().toUtc())
        : DateTime.now().toUtc();

    return ScanRecordModel(
      id: (json['id_riwayat'] ?? json['id'] ?? '') as String,
      userId: (json['id_pengguna'] ?? json['user_id'] ?? '') as String,
      plantId: json['id_tanaman'] as String?,
      plantName: json['nama_tanaman'] as String?,
      plantLocation: json['lokasi'] as String?,
      diseaseName:
          (json['disease_label'] ?? json['nama_penyakit'] ?? '') as String,
      confidence: (json['confidence_score'] as num? ?? 0).toDouble(),
      localImagePath: localImagePath,
      cloudImageUrl: json['cloud_image_url'] as String?,
      notes: json['catatan'] as String?,
      scannedAt: parsedScannedAt,
      isSynced: (json['status_sinkronisasi'] as String?) == 'synced',
    );
  }

  ScanRecordModel copyWith({
    String? localImagePath,
    String? cloudImageUrl,
    String? notes,
    bool? isSynced,
    String? plantId,
    String? plantName,
    String? plantLocation,
  }) {
    return ScanRecordModel(
      id: id,
      userId: userId,
      plantId: plantId ?? this.plantId,
      plantName: plantName ?? this.plantName,
      plantLocation: plantLocation ?? this.plantLocation,
      diseaseName: diseaseName,
      confidence: confidence,
      localImagePath: localImagePath ?? this.localImagePath,
      cloudImageUrl: cloudImageUrl ?? this.cloudImageUrl,
      notes: notes ?? this.notes,
      scannedAt: scannedAt,
      isSynced: isSynced ?? this.isSynced,
    );
  }
}
