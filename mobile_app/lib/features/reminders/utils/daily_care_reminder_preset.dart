import 'package:flutter/material.dart';

import '../../guide/data/guide_data.dart';
import '../models/plant_reminder.dart';

class DailyCareQuickInterval {
  const DailyCareQuickInterval({
    required this.label,
    required this.repeatType,
    this.customIntervalDays,
  });

  final String label;
  final ReminderRepeatType repeatType;
  final int? customIntervalDays;
}

class DailyCareReminderPreset {
  const DailyCareReminderPreset({
    required this.type,
    required this.title,
    required this.description,
    required this.suggestedRepeatType,
    this.suggestedCustomIntervalDays,
    required this.suggestedTime,
    required this.isSpecificFrequency,
    this.guidanceNote,
    this.quickIntervals = const [],
  });

  final ReminderType type;
  final String title;
  final String description;
  final ReminderRepeatType suggestedRepeatType;
  final int? suggestedCustomIntervalDays;
  final TimeOfDay suggestedTime;
  final bool isSpecificFrequency;
  final String? guidanceNote;
  final List<DailyCareQuickInterval> quickIntervals;

  static DailyCareReminderPreset fromDailyCare(DailyCareModel care) {
    final type = ReminderType.fromDailyCareId(care.id);
    final freq = care.frequency.trim();
    final lower = freq.toLowerCase();

    final suggestedTime = _parseSuggestedTime(lower);
    final title = 'Pengingat ${care.title}';
    final description = care.purpose.trim().isNotEmpty
        ? care.purpose.trim()
        : care.description.trim();

    // 1. Cek rentang angka seperti "1-2 minggu", "2–3 hari" (tidak boleh diasumsikan otomatis)
    final weekRangeMatch = RegExp(
      r'(\d+)\s*[–-]\s*(\d+)\s*minggu',
    ).firstMatch(lower);
    if (weekRangeMatch != null) {
      final minWeeks = int.tryParse(weekRangeMatch.group(1) ?? '') ?? 1;
      final maxWeeks = int.tryParse(weekRangeMatch.group(2) ?? '') ?? 2;
      return DailyCareReminderPreset(
        type: type,
        title: title,
        description: description,
        suggestedRepeatType: ReminderRepeatType.none,
        suggestedTime: suggestedTime,
        isSpecificFrequency: false,
        guidanceNote:
            'Frekuensi perawatan berupa rentang ($freq). Pilih interval yang paling sesuai dengan kondisi tanamanmu.',
        quickIntervals: [
          if (minWeeks == 1)
            const DailyCareQuickInterval(
              label: 'Setiap Minggu',
              repeatType: ReminderRepeatType.weekly,
            )
          else
            DailyCareQuickInterval(
              label: 'Setiap ${minWeeks * 7} Hari',
              repeatType: ReminderRepeatType.customInterval,
              customIntervalDays: minWeeks * 7,
            ),
          DailyCareQuickInterval(
            label: 'Setiap ${maxWeeks * 7} Hari',
            repeatType: ReminderRepeatType.customInterval,
            customIntervalDays: maxWeeks * 7,
          ),
        ],
      );
    }

    final dayRangeMatch = RegExp(
      r'(\d+)\s*[–-]\s*(\d+)\s*hari',
    ).firstMatch(lower);
    if (dayRangeMatch != null) {
      final minDays = int.tryParse(dayRangeMatch.group(1) ?? '') ?? 2;
      final maxDays = int.tryParse(dayRangeMatch.group(2) ?? '') ?? 3;
      return DailyCareReminderPreset(
        type: type,
        title: title,
        description: description,
        suggestedRepeatType: ReminderRepeatType.none,
        suggestedTime: suggestedTime,
        isSpecificFrequency: false,
        guidanceNote:
            'Frekuensi perawatan berupa rentang ($freq). Pilih interval hari dan jam sesuai kebutuhan tanamanmu.',
        quickIntervals: [
          DailyCareQuickInterval(
            label: 'Setiap $minDays Hari',
            repeatType: ReminderRepeatType.customInterval,
            customIntervalDays: minDays,
          ),
          DailyCareQuickInterval(
            label: 'Setiap $maxDays Hari',
            repeatType: ReminderRepeatType.customInterval,
            customIntervalDays: maxDays,
          ),
        ],
      );
    }

    // 2. Cek interval hari spesifik, misalnya "setiap 14 hari" atau "setiap 3 hari"
    final everyDaysMatch = RegExp(
      r'(?:setiap\s+)?(\d+)\s*hari(?:\s+sekali)?',
    ).firstMatch(lower);
    if (everyDaysMatch != null) {
      final days = (int.tryParse(everyDaysMatch.group(1) ?? '') ?? 1).clamp(
        1,
        365,
      );
      return DailyCareReminderPreset(
        type: type,
        title: title,
        description: description,
        suggestedRepeatType: days == 1
            ? ReminderRepeatType.daily
            : ReminderRepeatType.customInterval,
        suggestedCustomIntervalDays: days == 1 ? null : days,
        suggestedTime: suggestedTime,
        isSpecificFrequency: true,
      );
    }

    // 3. Cek mingguan spesifik, misalnya "setiap minggu" atau "setiap 1 minggu sekali"
    if (RegExp(r'setiap\s*(?:1\s*)?minggu|mingguan').hasMatch(lower)) {
      return DailyCareReminderPreset(
        type: type,
        title: title,
        description: description,
        suggestedRepeatType: ReminderRepeatType.weekly,
        suggestedTime: suggestedTime,
        isSpecificFrequency: true,
      );
    }

    // 4. Cek harian spesifik, misalnya "setiap pagi", "setiap hari", "harian", "pagi hari"
    if (RegExp(
      r'setiap\s+(?:hari|pagi|sore)|pemeriksaan\s+harian|\bharian\b|pagi\s+hari',
    ).hasMatch(lower)) {
      return DailyCareReminderPreset(
        type: type,
        title: title,
        description: description,
        suggestedRepeatType: ReminderRepeatType.daily,
        suggestedTime: suggestedTime,
        isSpecificFrequency: true,
      );
    }

    // 5. Frekuensi umum / kondisional ("sesuai kondisi", "mengikuti fase", dll.)
    return DailyCareReminderPreset(
      type: type,
      title: title,
      description: description,
      suggestedRepeatType: ReminderRepeatType.none,
      suggestedTime: suggestedTime,
      isSpecificFrequency: false,
      guidanceNote:
          'Frekuensi perawatan bersifat fleksibel ($freq). Tentukan interval dan jam yang sesuai dengan kondisi tanamanmu.',
      quickIntervals: care.id == 'pemupukan'
          ? const [
              DailyCareQuickInterval(
                label: 'Setiap 7 Hari',
                repeatType: ReminderRepeatType.weekly,
              ),
              DailyCareQuickInterval(
                label: 'Setiap 14 Hari',
                repeatType: ReminderRepeatType.customInterval,
                customIntervalDays: 14,
              ),
            ]
          : const [
              DailyCareQuickInterval(
                label: 'Setiap Hari',
                repeatType: ReminderRepeatType.daily,
              ),
              DailyCareQuickInterval(
                label: 'Setiap Minggu',
                repeatType: ReminderRepeatType.weekly,
              ),
            ],
    );
  }

  static TimeOfDay _parseSuggestedTime(String lower) {
    if (lower.contains('pagi') || lower.contains('06.30')) {
      return const TimeOfDay(hour: 7, minute: 0);
    }
    if (lower.contains('sore')) {
      return const TimeOfDay(hour: 16, minute: 30);
    }
    return const TimeOfDay(hour: 8, minute: 0);
  }
}
