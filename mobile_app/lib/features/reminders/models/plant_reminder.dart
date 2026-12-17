import 'package:flutter/material.dart';

enum ReminderType {
  watering('watering', 'Penyiraman', Icons.water_drop_outlined),
  fertilizing('fertilizing', 'Pemupukan', Icons.eco_outlined),
  pruning('pruning', 'Pemangkasan', Icons.content_cut_outlined),
  weedCleaning(
    'weed_cleaning',
    'Pembersihan Gulma',
    Icons.cleaning_services_outlined,
  ),
  pestControl('pest_control', 'Pemantauan Hama', Icons.bug_report_outlined),
  inspection(
    'inspection',
    'Pemeriksaan Kondisi Tanaman',
    Icons.biotech_outlined,
  ),
  growthMonitoring(
    'growth_monitoring',
    'Pemantauan Pertumbuhan',
    Icons.trending_up_rounded,
  ),
  custom('custom', 'Pengingat Khusus', Icons.notifications_active_outlined);

  const ReminderType(this.code, this.label, this.icon);

  final String code;
  final String label;
  final IconData icon;

  static ReminderType fromCode(String? value) {
    for (final item in values) {
      if (item.code == value) return item;
    }
    return ReminderType.custom;
  }

  static ReminderType fromDailyCareId(String careId) {
    return switch (careId) {
      'penyiraman' => ReminderType.watering,
      'pemupukan' => ReminderType.fertilizing,
      'pemangkasan' => ReminderType.pruning,
      'pembersihan-gulma' => ReminderType.weedCleaning,
      'pengendalian-hama' => ReminderType.pestControl,
      'pemeriksaan-daun' => ReminderType.inspection,
      'pemantauan-pertumbuhan' => ReminderType.growthMonitoring,
      _ => ReminderType.custom,
    };
  }
}

enum ReminderRepeatType {
  none('none', 'Tidak Berulang'),
  daily('daily', 'Setiap Hari'),
  weekly('weekly', 'Setiap Minggu'),
  customInterval('custom_interval', 'Jadwal Khusus');

  const ReminderRepeatType(this.code, this.label);

  final String code;
  final String label;

  static ReminderRepeatType fromCode(String? value) {
    for (final item in values) {
      if (item.code == value) return item;
    }
    return ReminderRepeatType.none;
  }
}

class PlantReminder {
  const PlantReminder({
    required this.id,
    required this.userId,
    this.plantId,
    this.plantName,
    required this.title,
    this.description,
    required this.type,
    required this.scheduledAt,
    this.repeatType = ReminderRepeatType.none,
    this.customIntervalDays,
    this.isActive = true,
    required this.notificationId,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String userId;
  final String? plantId;
  final String? plantName;
  final String title;
  final String? description;
  final ReminderType type;
  final DateTime scheduledAt;
  final ReminderRepeatType repeatType;
  final int? customIntervalDays;
  final bool isActive;
  final int notificationId;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Menghitung jadwal pemicu berikutnya dalam waktu lokal berdasarkan tipe pengulangan.
  DateTime? nextOccurrence({DateTime? from}) {
    if (!isActive) return null;
    final now = (from ?? DateTime.now()).toLocal();
    var candidate = scheduledAt.toLocal();

    switch (repeatType) {
      case ReminderRepeatType.none:
        return candidate.isAfter(now) ? candidate : null;
      case ReminderRepeatType.daily:
        while (!candidate.isAfter(now)) {
          candidate = DateTime(
            candidate.year,
            candidate.month,
            candidate.day + 1,
            candidate.hour,
            candidate.minute,
          );
        }
        return candidate;
      case ReminderRepeatType.weekly:
        while (!candidate.isAfter(now)) {
          candidate = DateTime(
            candidate.year,
            candidate.month,
            candidate.day + 7,
            candidate.hour,
            candidate.minute,
          );
        }
        return candidate;
      case ReminderRepeatType.customInterval:
        final stepDays = (customIntervalDays ?? 2).clamp(1, 365);
        while (!candidate.isAfter(now)) {
          candidate = DateTime(
            candidate.year,
            candidate.month,
            candidate.day + stepDays,
            candidate.hour,
            candidate.minute,
          );
        }
        return candidate;
    }
  }

  String get repeatSummary {
    switch (repeatType) {
      case ReminderRepeatType.none:
        return 'Sekali';
      case ReminderRepeatType.daily:
        return 'Setiap Hari';
      case ReminderRepeatType.weekly:
        return 'Setiap Minggu';
      case ReminderRepeatType.customInterval:
        final days = customIntervalDays ?? 2;
        return 'Setiap $days Hari';
    }
  }

  PlantReminder copyWith({
    String? id,
    String? userId,
    String? plantId,
    bool clearPlantId = false,
    String? plantName,
    String? title,
    String? description,
    ReminderType? type,
    DateTime? scheduledAt,
    ReminderRepeatType? repeatType,
    int? customIntervalDays,
    bool? isActive,
    int? notificationId,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return PlantReminder(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      plantId: clearPlantId ? null : (plantId ?? this.plantId),
      plantName: clearPlantId ? null : (plantName ?? this.plantName),
      title: title ?? this.title,
      description: description ?? this.description,
      type: type ?? this.type,
      scheduledAt: scheduledAt ?? this.scheduledAt,
      repeatType: repeatType ?? this.repeatType,
      customIntervalDays: customIntervalDays ?? this.customIntervalDays,
      isActive: isActive ?? this.isActive,
      notificationId: notificationId ?? this.notificationId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toSqliteMap() {
    return {
      'id': id,
      'user_id': userId,
      'plant_id': plantId,
      'title': title,
      'description': description,
      'reminder_type': type.code,
      'scheduled_at': scheduledAt.toUtc().toIso8601String(),
      'repeat_type': repeatType.code,
      'custom_interval_days': customIntervalDays,
      'is_active': isActive ? 1 : 0,
      'notification_id': notificationId,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory PlantReminder.fromSqliteMap(Map<String, Object?> map) {
    return PlantReminder(
      id: map['id']! as String,
      userId: map['user_id']! as String,
      plantId: map['plant_id'] as String?,
      plantName: map['plant_name'] as String?,
      title: map['title']! as String,
      description: map['description'] as String?,
      type: ReminderType.fromCode(map['reminder_type'] as String?),
      scheduledAt: DateTime.parse(map['scheduled_at']! as String).toLocal(),
      repeatType: ReminderRepeatType.fromCode(map['repeat_type'] as String?),
      customIntervalDays: map['custom_interval_days'] as int?,
      isActive: (map['is_active'] as int? ?? 1) == 1,
      notificationId: map['notification_id']! as int,
      createdAt: DateTime.parse(map['created_at']! as String).toLocal(),
      updatedAt: DateTime.parse(map['updated_at']! as String).toLocal(),
    );
  }

  /// Menghasilkan ID integer 31-bit positif yang stabil dari UUID reminder.
  static int stableNotificationId(String reminderId) {
    var hash = 2166136261;
    for (final codeUnit in reminderId.codeUnits) {
      hash ^= codeUnit;
      hash = (hash * 16777619) & 0x7fffffff;
    }
    return hash == 0 ? 1 : hash;
  }
}
