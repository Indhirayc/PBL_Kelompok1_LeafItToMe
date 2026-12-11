import 'package:cloud_firestore/cloud_firestore.dart';

class UserModel {
  final String uid;
  final String namaLengkap;
  final String email;
  final String noTelepon;
  final String fotoProfil;
  final bool tutorialCompleted;
  final String role;
  final DateTime createdAt;
  final DateTime updatedAt;

  UserModel({
    required this.uid,
    required this.namaLengkap,
    required this.email,
    this.noTelepon = '',
    this.fotoProfil = '',
    this.tutorialCompleted = false,
    this.role = 'user',
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, dynamic> toFirestore() {
    return {
      'nama_lengkap': namaLengkap,
      'email': email,
      'no_telepon': noTelepon,
      'foto_profil': fotoProfil,
      'tutorial_completed': tutorialCompleted,
      'role': role,
      'created_at': Timestamp.fromDate(createdAt),
      'updated_at': Timestamp.fromDate(updatedAt),
    };
  }

  factory UserModel.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data()!;
    return UserModel(
      uid: doc.id,
      namaLengkap: data['nama_lengkap'] ?? '',
      email: data['email'] ?? '',
      noTelepon: data['no_telepon'] ?? '',
      fotoProfil: data['foto_profil'] ?? '',
      role: data['role'] ?? 'user',
      createdAt: (data['created_at'] as Timestamp?)?.toDate() ?? DateTime.now(),
      updatedAt: (data['updated_at'] as Timestamp?)?.toDate() ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'uid': uid,
      'nama_lengkap': namaLengkap,
      'email': email,
      'no_telepon': noTelepon,
      'foto_profil': fotoProfil,
      'tutorial_completed': tutorialCompleted,
      'role': role,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory UserModel.fromJson(Map<String, dynamic> json) {
    return UserModel(
      uid: (json['uid'] ?? json['id_pengguna'] ?? '') as String,
      namaLengkap: (json['nama_lengkap'] ?? json['nama'] ?? '') as String,
      email: (json['email'] ?? '') as String,
      noTelepon: (json['no_telepon'] ?? '') as String,
      fotoProfil: (json['foto_profil'] ?? '') as String,
      tutorialCompleted: json['tutorial_completed'] == true,
      role: (json['role'] ?? 'user') as String,
      createdAt:
          DateTime.tryParse(json['created_at'] as String? ?? '') ??
          DateTime.now(),
      updatedAt:
          DateTime.tryParse(json['updated_at'] as String? ?? '') ??
          DateTime.now(),
    );
  }

  factory UserModel.fromApiJson(Map<String, dynamic> json) =>
      UserModel.fromJson(json);

  UserModel copyWith({
    String? namaLengkap,
    String? email,
    String? noTelepon,
    String? fotoProfil,
    bool? tutorialCompleted,
    String? role,
    DateTime? updatedAt,
  }) {
    return UserModel(
      uid: uid,
      namaLengkap: namaLengkap ?? this.namaLengkap,
      email: email ?? this.email,
      noTelepon: noTelepon ?? this.noTelepon,
      fotoProfil: fotoProfil ?? this.fotoProfil,
      tutorialCompleted: tutorialCompleted ?? this.tutorialCompleted,
      role: role ?? this.role,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
