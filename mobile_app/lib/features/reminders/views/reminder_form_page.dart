import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/providers/database_providers.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_content_layout.dart';
import '../../plants/providers/plant_provider.dart';
import '../models/plant_reminder.dart';
import '../providers/reminder_provider.dart';

class ReminderFormPage extends ConsumerStatefulWidget {
  const ReminderFormPage({super.key, this.reminder});

  final PlantReminder? reminder;

  @override
  ConsumerState<ReminderFormPage> createState() => _ReminderFormPageState();
}

class _ReminderFormPageState extends ConsumerState<ReminderFormPage> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _customDaysController;

  late ReminderType _selectedType;
  late ReminderRepeatType _selectedRepeat;
  late DateTime _selectedDate;
  late TimeOfDay _selectedTime;
  String? _selectedPlantId;
  bool _isSaving = false;

  bool get _isEditing => widget.reminder != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.reminder;
    final defaultTime = DateTime.now().add(const Duration(minutes: 15));
    final initialDateTime = existing?.scheduledAt.toLocal() ?? defaultTime;

    _titleController = TextEditingController(text: existing?.title ?? '');
    _descriptionController = TextEditingController(
      text: existing?.description ?? '',
    );
    _customDaysController = TextEditingController(
      text: '${existing?.customIntervalDays ?? 3}',
    );
    _selectedType = existing?.type ?? ReminderType.watering;
    _selectedRepeat = existing?.repeatType ?? ReminderRepeatType.none;
    _selectedDate = DateTime(
      initialDateTime.year,
      initialDateTime.month,
      initialDateTime.day,
    );
    _selectedTime = TimeOfDay(
      hour: initialDateTime.hour,
      minute: initialDateTime.minute,
    );
    _selectedPlantId = existing?.plantId;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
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

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final scheduled = _combinedScheduledDateTime;
    if (_selectedRepeat == ReminderRepeatType.none &&
        !scheduled.isAfter(DateTime.now())) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: const Text(
              'Untuk pengingat sekali, pilih tanggal dan jam di masa mendatang.',
            ),
            behavior: SnackBarBehavior.floating,
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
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
      final existing = widget.reminder;
      final id = existing?.id ?? const Uuid().v4();
      final customDays = _selectedRepeat == ReminderRepeatType.customInterval
          ? int.tryParse(_customDaysController.text.trim()) ?? 3
          : null;

      final reminder = PlantReminder(
        id: id,
        userId: userId,
        plantId: _selectedPlantId,
        title: _titleController.text.trim(),
        description: _descriptionController.text.trim().isEmpty
            ? null
            : _descriptionController.text.trim(),
        type: _selectedType,
        scheduledAt: scheduled,
        repeatType: _selectedRepeat,
        customIntervalDays: customDays,
        isActive: existing?.isActive ?? true,
        notificationId:
            existing?.notificationId ?? PlantReminder.stableNotificationId(id),
        createdAt: existing?.createdAt ?? now,
        updatedAt: now,
      );

      final notifier = ref.read(reminderProvider.notifier);
      if (_isEditing) {
        await notifier.updateReminder(reminder);
      } else {
        await notifier.addReminder(reminder);
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              permissionGranted
                  ? 'Pengingat berhasil disimpan.'
                  : 'Pengingat disimpan lokal, namun izin notifikasi belum aktif.',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      context.pop();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Gagal menyimpan pengingat: $e'),
            behavior: SnackBarBehavior.floating,
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  String _formatDate(DateTime dt) {
    const months = [
      'Januari',
      'Februari',
      'Maret',
      'April',
      'Mei',
      'Juni',
      'Juli',
      'Agustus',
      'September',
      'Oktober',
      'November',
      'Desember',
    ];
    return '${dt.day} ${months[dt.month - 1]} ${dt.year}';
  }

  String _formatTime(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final plants = ref.watch(plantProvider).value ?? const [];
    final validPlantIds = plants.map((p) => p.id).toSet();
    final safePlantId =
        (_selectedPlantId != null && validPlantIds.contains(_selectedPlantId))
        ? _selectedPlantId
        : null;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        toolbarHeight: 56,
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          tooltip: 'Kembali',
          icon: Icon(
            Icons.arrow_back_ios_new_rounded,
            color: colorScheme.onSurface,
            size: 20,
          ),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.goNamed('reminders');
            }
          },
        ),
        title: Text(
          _isEditing ? 'Edit Pengingat' : 'Tambah Pengingat',
          style: TextStyle(
            color: colorScheme.onSurface,
            fontSize: 19,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: AppContentLayout(
        maxWidth: AppPageSpacing.profileSubpageMaxWidth,
        alignment: Alignment.topCenter,
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: AppPageSpacing.pagePadding,
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                        Text(
                          'Jenis Pengingat',
                          style: TextStyle(
                            color: colorScheme.onSurface,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final type in ReminderType.values)
                              ChoiceChip(
                                avatar: Icon(
                                  type.icon,
                                  size: 16,
                                  color: _selectedType == type
                                      ? colorScheme.onPrimary
                                      : colorScheme.primary,
                                ),
                                label: Text(type.label),
                                selected: _selectedType == type,
                                selectedColor: colorScheme.primary,
                                backgroundColor: colorScheme.surface,
                                labelStyle: TextStyle(
                                  color: _selectedType == type
                                      ? colorScheme.onPrimary
                                      : colorScheme.onSurface,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12.5,
                                ),
                                side: BorderSide(
                                  color: _selectedType == type
                                      ? colorScheme.primary
                                      : colorScheme.outlineVariant,
                                ),
                                onSelected: (_) =>
                                    setState(() => _selectedType = type),
                              ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        TextFormField(
                          key: const Key('reminderTitleField'),
                          controller: _titleController,
                          decoration: _inputDecoration(
                            context,
                            label: 'Judul Pengingat',
                            hint: 'Contoh: Siram Tomat Pagi',
                          ),
                          validator: (v) {
                            final text = v?.trim() ?? '';
                            if (text.isEmpty) {
                              return 'Judul pengingat wajib diisi.';
                            }
                            if (text.length < 3) {
                              return 'Judul minimal 3 karakter.';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          key: const Key('reminderDescriptionField'),
                          controller: _descriptionController,
                          maxLines: 3,
                          decoration: _inputDecoration(
                            context,
                            label: 'Deskripsi (Opsional)',
                            hint: 'Tambahkan catatan pengingat',
                          ),
                        ),
                        const SizedBox(height: 16),
                        DropdownButtonFormField<String?>(
                          initialValue: safePlantId,
                          isExpanded: true,
                          decoration: _inputDecoration(
                            context,
                            label: 'Tanaman Terkait (Opsional)',
                          ),
                          items: [
                            const DropdownMenuItem<String?>(
                              value: null,
                              child: Text('Umum / Semua Tanaman'),
                            ),
                            for (final plant in plants)
                              DropdownMenuItem<String?>(
                                value: plant.id,
                                child: Text(plant.name),
                              ),
                          ],
                          onChanged: (value) =>
                              setState(() => _selectedPlantId = value),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: InkWell(
                                key: const Key('reminderDatePicker'),
                                onTap: _pickDate,
                                borderRadius: BorderRadius.circular(14),
                                child: InputDecorator(
                                  decoration: _inputDecoration(
                                    context,
                                    label: 'Tanggal',
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.calendar_today_outlined,
                                        size: 18,
                                        color: colorScheme.primary,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          _formatDate(_selectedDate),
                                          style: TextStyle(
                                            color: colorScheme.onSurface,
                                            fontSize: 13.5,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: InkWell(
                                key: const Key('reminderTimePicker'),
                                onTap: _pickTime,
                                borderRadius: BorderRadius.circular(14),
                                child: InputDecorator(
                                  decoration: _inputDecoration(
                                    context,
                                    label: 'Jam',
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.access_time_rounded,
                                        size: 18,
                                        color: colorScheme.primary,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        _formatTime(_selectedTime),
                                        style: TextStyle(
                                          color: colorScheme.onSurface,
                                          fontSize: 13.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        DropdownButtonFormField<ReminderRepeatType>(
                          initialValue: _selectedRepeat,
                          isExpanded: true,
                          decoration: _inputDecoration(
                            context,
                            label: 'Pengulangan',
                          ),
                          items: [
                            for (final r in ReminderRepeatType.values)
                              DropdownMenuItem(value: r, child: Text(r.label)),
                          ],
                          onChanged: (value) {
                            if (value != null) {
                              setState(() => _selectedRepeat = value);
                            }
                          },
                        ),
                        if (_selectedRepeat ==
                            ReminderRepeatType.customInterval) ...[
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _customDaysController,
                            keyboardType: TextInputType.number,
                            decoration: _inputDecoration(
                              context,
                              label: 'Ulangi Setiap (Hari)',
                              hint: 'Contoh: 3',
                            ),
                            validator: (v) {
                              if (_selectedRepeat !=
                                  ReminderRepeatType.customInterval) {
                                return null;
                              }
                              final n = int.tryParse(v?.trim() ?? '');
                              if (n == null || n < 1 || n > 365) {
                                return 'Masukkan jumlah hari antara 1–365.';
                              }
                              return null;
                            },
                          ),
                        ],
                        const SizedBox(height: 26),
                        AppButton(
                          key: const Key('saveReminderButton'),
                          label: _isEditing
                              ? 'Simpan Perubahan'
                              : 'Simpan Pengingat',
                          isLoading: _isSaving,
                          onPressed: _isSaving ? null : _save,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        }

  InputDecoration _inputDecoration(
    BuildContext context, {
    required String label,
    String? hint,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return InputDecoration(
      labelText: label,
      hintText: hint,
      filled: true,
      fillColor: colorScheme.surface,
      labelStyle: TextStyle(color: colorScheme.onSurface, fontSize: 13.5),
      hintStyle: TextStyle(
        color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: colorScheme.outlineVariant),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: colorScheme.outlineVariant),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: colorScheme.primary, width: 1.4),
      ),
    );
  }
}
