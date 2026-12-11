import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/providers/database_providers.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_feedback.dart';
import '../../guide/data/guide_data.dart';
import '../../plants/providers/plant_provider.dart';
import '../models/plant_reminder.dart';
import '../providers/reminder_provider.dart';
import '../utils/daily_care_reminder_preset.dart';

class DailyCareReminderSheet extends ConsumerStatefulWidget {
  const DailyCareReminderSheet({super.key, required this.care});

  final DailyCareModel care;

  static Future<bool?> show(BuildContext context, DailyCareModel care) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DailyCareReminderSheet(care: care),
    );
  }

  @override
  ConsumerState<DailyCareReminderSheet> createState() =>
      _DailyCareReminderSheetState();
}

class _DailyCareReminderSheetState
    extends ConsumerState<DailyCareReminderSheet> {
  late final DailyCareReminderPreset _preset;
  late final TextEditingController _customDaysController;
  late ReminderRepeatType _selectedRepeat;
  late DateTime _selectedDate;
  late TimeOfDay _selectedTime;
  String? _selectedPlantId;
  bool _isSaving = false;
  bool? _notificationsAllowed;

  @override
  void initState() {
    super.initState();
    _preset = DailyCareReminderPreset.fromDailyCare(widget.care);
    _selectedRepeat = _preset.suggestedRepeatType;
    _selectedTime = _preset.suggestedTime;
    _customDaysController = TextEditingController(
      text: '${_preset.suggestedCustomIntervalDays ?? 3}',
    );

    final now = DateTime.now();
    final todayCandidate = DateTime(
      now.year,
      now.month,
      now.day,
      _selectedTime.hour,
      _selectedTime.minute,
    );
    final initialDay = todayCandidate.isAfter(now)
        ? DateTime(now.year, now.month, now.day)
        : DateTime(now.year, now.month, now.day + 1);
    _selectedDate = initialDay;

    _checkPermission();
  }

  Future<void> _checkPermission() async {
    try {
      final allowed = await ref
          .read(notificationServiceProvider)
          .areNotificationsEnabled();
      if (mounted) {
        setState(() => _notificationsAllowed = allowed);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _notificationsAllowed = true);
      }
    }
  }

  @override
  void dispose() {
    _customDaysController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate.isBefore(today) ? today : _selectedDate,
      firstDate: today,
      lastDate: today.add(const Duration(days: 365 * 3)),
    );
    if (picked != null && mounted) {
      setState(() => _selectedDate = picked);
    }
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _selectedTime,
      builder: (context, child) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
    if (picked != null && mounted) {
      setState(() => _selectedTime = picked);
    }
  }

  DateTime get _combinedScheduledDateTime => DateTime(
    _selectedDate.year,
    _selectedDate.month,
    _selectedDate.day,
    _selectedTime.hour,
    _selectedTime.minute,
  );

  PlantReminder? _findExistingMatch(
    List<PlantReminder> reminders,
    String? plantId,
  ) {
    for (final item in reminders) {
      if (item.type == _preset.type && item.plantId == plantId) {
        return item;
      }
    }
    return null;
  }

  Future<void> _save(String? safePlantId) async {
    if (_isSaving) return;
    FocusScope.of(context).unfocus();

    int? customDays;
    if (_selectedRepeat == ReminderRepeatType.customInterval) {
      final parsed = int.tryParse(_customDaysController.text.trim());
      if (parsed == null || parsed < 1 || parsed > 365) {
        AppFeedback.showWarning(
          context,
          'Masukkan interval hari yang valid (1–365 hari).',
        );
        return;
      }
      customDays = parsed;
    }

    final scheduled = _combinedScheduledDateTime;
    if (_selectedRepeat == ReminderRepeatType.none &&
        !scheduled.isAfter(DateTime.now())) {
      AppFeedback.showWarning(
        context,
        'Untuk pengingat sekali, pilih tanggal dan jam di masa mendatang.',
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      final notificationService = ref.read(notificationServiceProvider);
      var permissionGranted = await notificationService
          .areNotificationsEnabled();
      if (!permissionGranted) {
        permissionGranted = await notificationService.requestPermission();
      }

      final userId = ref.read(currentUserIdProvider);
      final now = DateTime.now();
      final currentReminders = ref.read(reminderProvider).value ?? const [];
      final existing = _findExistingMatch(currentReminders, safePlantId);

      final id = existing?.id ?? const Uuid().v4();
      final reminder = PlantReminder(
        id: id,
        userId: userId,
        plantId: safePlantId,
        title: _preset.title,
        description: _preset.description,
        type: _preset.type,
        scheduledAt: scheduled,
        repeatType: _selectedRepeat,
        customIntervalDays: customDays,
        isActive: true,
        notificationId:
            existing?.notificationId ?? PlantReminder.stableNotificationId(id),
        createdAt: existing?.createdAt ?? now,
        updatedAt: now,
      );

      final notifier = ref.read(reminderProvider.notifier);
      if (existing != null) {
        await notifier.updateReminder(reminder);
      } else {
        await notifier.addReminder(reminder);
      }

      if (!mounted) return;
      Navigator.of(context).pop(permissionGranted);
    } catch (e, stackTrace) {
      debugPrint('Gagal menyimpan pengingat perawatan: $e\n$stackTrace');
      if (!mounted) return;
      AppFeedback.showError(
        context,
        'Pengingat gagal disimpan. Silakan coba lagi.',
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  String _formatDate(DateTime dt) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'Mei',
      'Jun',
      'Jul',
      'Agu',
      'Sep',
      'Okt',
      'Nov',
      'Des',
    ];
    return '${dt.day} ${months[dt.month - 1]} ${dt.year}';
  }

  String _formatTime(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    final plants = ref.watch(plantProvider).value ?? const [];
    final validPlantIds = plants.map((p) => p.id).toSet();
    final safePlantId =
        (_selectedPlantId != null && validPlantIds.contains(_selectedPlantId))
        ? _selectedPlantId
        : null;

    final currentReminders = ref.watch(reminderProvider).value ?? const [];
    final existingMatch = _findExistingMatch(currentReminders, safePlantId);

    return Container(
      key: const Key('dailyCareReminderSheet'),
      padding: EdgeInsets.fromLTRB(20, 12, 20, 20 + bottomInset),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: colorScheme.primary.withValues(
                      alpha: isDark ? 0.2 : 0.12,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(_preset.type.icon, color: colorScheme.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Atur Pengingat Perawatan',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'Kategori: ${_preset.type.label}',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHighest.withValues(
                  alpha: isDark ? 0.55 : 0.65,
                ),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colorScheme.outlineVariant),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _preset.title,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _preset.description,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (_notificationsAllowed == false) ...[
              const SizedBox(height: 12),
              _SheetNoticeBanner(
                icon: Icons.notifications_off_outlined,
                message:
                    'Izin notifikasi perangkat belum aktif. Saat menyimpan, aplikasi akan meminta izin notifikasi.',
                color: colorScheme.tertiary,
              ),
            ],
            if (existingMatch != null) ...[
              const SizedBox(height: 12),
              _SheetNoticeBanner(
                icon: Icons.info_outline_rounded,
                message:
                    'Pengingat untuk kategori dan tanaman ini sudah ada. Menyimpan akan memperbarui jadwal tanpa membuat duplikat.',
                color: colorScheme.primary,
              ),
            ],
            if (!_preset.isSpecificFrequency &&
                _preset.guidanceNote != null) ...[
              const SizedBox(height: 12),
              _SheetNoticeBanner(
                icon: Icons.tune_rounded,
                message: _preset.guidanceNote!,
                color: colorScheme.secondary,
              ),
              if (_preset.quickIntervals.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: _preset.quickIntervals.map((option) {
                    final selected =
                        _selectedRepeat == option.repeatType &&
                        (option.customIntervalDays == null ||
                            _customDaysController.text.trim() ==
                                '${option.customIntervalDays}');
                    return ChoiceChip(
                      label: Text(option.label),
                      selected: selected,
                      onSelected: (_) {
                        setState(() {
                          _selectedRepeat = option.repeatType;
                          if (option.customIntervalDays != null) {
                            _customDaysController.text =
                                '${option.customIntervalDays}';
                          }
                        });
                      },
                    );
                  }).toList(),
                ),
              ],
            ],
            const SizedBox(height: 16),
            Text(
              'Tanaman (Opsional)',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            DropdownButtonFormField<String?>(
              key: const Key('reminderPlantDropdown'),
              initialValue: safePlantId,
              isExpanded: true,
              decoration: InputDecoration(
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text(
                    'Semua Tanaman (Umum)',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                ...plants.map(
                  (plant) => DropdownMenuItem<String?>(
                    value: plant.id,
                    child: Text(
                      plant.name,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
              onChanged: (value) => setState(() => _selectedPlantId = value),
            ),
            const SizedBox(height: 14),
            Text(
              'Frekuensi Pengulangan',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: ReminderRepeatType.values.map((repeat) {
                return ChoiceChip(
                  label: Text(repeat.label),
                  selected: _selectedRepeat == repeat,
                  onSelected: (_) => setState(() => _selectedRepeat = repeat),
                );
              }).toList(),
            ),
            if (_selectedRepeat == ReminderRepeatType.customInterval) ...[
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('reminderCustomDaysField'),
                controller: _customDaysController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  isDense: true,
                  labelText: 'Ulangi setiap (hari)',
                  suffixText: 'hari',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _PickerTile(
                    key: const Key('reminderDateButton'),
                    label: 'Tanggal Mulai',
                    value: _formatDate(_selectedDate),
                    icon: Icons.calendar_today_outlined,
                    onTap: _pickDate,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _PickerTile(
                    key: const Key('reminderTimeButton'),
                    label: 'Jam Notifikasi',
                    value: _formatTime(_selectedTime),
                    icon: Icons.access_time_rounded,
                    onTap: _pickTime,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            AppButton(
              key: const Key('saveDailyCareReminderButton'),
              label: existingMatch != null
                  ? 'Perbarui Pengingat'
                  : 'Simpan Pengingat',
              isLoading: _isSaving,
              onPressed: _isSaving ? null : () => _save(safePlantId),
            ),
          ],
        ),
      ),
    );
  }
}

class _SheetNoticeBanner extends StatelessWidget {
  const _SheetNoticeBanner({
    required this.icon,
    required this.message,
    required this.color,
  });

  final IconData icon;
  final String message;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                color: colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PickerTile extends StatelessWidget {
  const _PickerTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colorScheme.outlineVariant),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: colorScheme.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 11,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
