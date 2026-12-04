import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_content_layout.dart';
import '../../tutorial/data/tutorial_steps.dart';
import '../../tutorial/presentation/widgets/tutorial_target.dart';
import '../models/plant_reminder.dart';
import '../providers/reminder_provider.dart';

class RemindersPage extends ConsumerStatefulWidget {
  const RemindersPage({super.key, this.embedded = false});

  final bool embedded;

  @override
  ConsumerState<RemindersPage> createState() => _RemindersPageState();
}

class _RemindersPageState extends ConsumerState<RemindersPage> {
  bool _notificationsAllowed = true;
  bool _checkedPermission = false;

  @override
  void initState() {
    super.initState();
    _checkNotificationPermission();
  }

  Future<void> _checkNotificationPermission() async {
    final allowed = await ref
        .read(notificationServiceProvider)
        .areNotificationsEnabled();
    if (!mounted) return;
    setState(() {
      _notificationsAllowed = allowed;
      _checkedPermission = true;
    });
  }

  Future<void> _requestPermission() async {
    final granted = await ref
        .read(notificationServiceProvider)
        .requestPermission();
    if (!mounted) return;
    setState(() {
      _notificationsAllowed = granted;
      _checkedPermission = true;
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            granted
                ? 'Izin notifikasi aktif.'
                : 'Izin notifikasi belum diberikan. Pengingat tetap tersimpan lokal.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _confirmDelete(PlantReminder reminder) async {
    final colorScheme = Theme.of(context).colorScheme;
    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colorScheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Hapus Pengingat?',
          style: TextStyle(
            color: colorScheme.onSurface,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: Text(
          "Apakah kamu yakin ingin menghapus pengingat '${reminder.title}'?",
          style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 14),
        ),
        actions: [
          AppButton(
            label: 'Batal',
            width: null,
            variant: AppButtonVariant.secondary,
            onPressed: () => Navigator.of(dialogContext).pop(false),
          ),
          AppButton(
            label: 'Hapus',
            width: null,
            variant: AppButtonVariant.destructive,
            onPressed: () => Navigator.of(dialogContext).pop(true),
          ),
        ],
      ),
    );

    if (shouldDelete == true) {
      await ref.read(reminderProvider.notifier).deleteReminder(reminder);
    }
  }

  String _formatDateTime(DateTime dt) {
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
    final local = dt.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '${local.day} ${months[local.month - 1]} ${local.year} • $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final remindersAsync = ref.watch(reminderProvider);

    final listBody = Expanded(
      child: remindersAsync.when(
        loading: () => Center(
          child: CircularProgressIndicator(color: colorScheme.primary),
        ),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Pengingat belum dapat dimuat.',
                  style: TextStyle(color: colorScheme.onSurface),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => ref.invalidate(reminderProvider),
                  child: const Text('Coba Lagi'),
                ),
              ],
            ),
          ),
        ),
        data: (reminders) {
          if (reminders.isEmpty) {
            return _buildEmptyState();
          }

          final topPadding = widget.embedded
              ? 8.0
              : (_checkedPermission && !_notificationsAllowed
                    ? 12.0
                    : AppPageSpacing.top);

          return ListView.separated(
            padding: EdgeInsets.fromLTRB(
              AppPageSpacing.horizontal,
              topPadding,
              AppPageSpacing.horizontal,
              AppPageSpacing.bottom,
            ),
            itemCount: reminders.length + 1,
            separatorBuilder: (_, index) => SizedBox(
              height: index == reminders.length - 1
                  ? AppPageSpacing.sectionGap
                  : 12,
            ),
            itemBuilder: (context, index) {
              if (index == reminders.length) {
                return _buildAddReminderButton();
              }
              return _buildReminderCard(reminders[index]);
            },
          );
        },
      ),
    );

    if (widget.embedded) {
      return Column(
        children: [
          if (_checkedPermission && !_notificationsAllowed)
            _buildPermissionWarningBanner(),
          listBody,
        ],
      );
    }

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
              context.goNamed('home');
            }
          },
        ),
        title: Text(
          'Pengingat Tanaman',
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
          child: Column(
            children: [
              if (_checkedPermission && !_notificationsAllowed)
                _buildPermissionWarningBanner(),
              listBody,
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAddReminderButton() {
    return TutorialTarget(
      id: TutorialTargetId.remindersManageTarget,
      child: AppButton(
        key: const Key('addReminderButton'),
        icon: Icons.add_rounded,
        label: 'Tambah Pengingat',
        onPressed: () => context.pushNamed('add-reminder'),
      ),
    );
  }

  Widget _buildPermissionWarningBanner() {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      key: const Key('notificationPermissionBanner'),
      margin: EdgeInsets.fromLTRB(
        AppPageSpacing.horizontal,
        widget.embedded ? 4 : AppPageSpacing.top,
        AppPageSpacing.horizontal,
        10,
      ),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFFED6C02).withValues(alpha: 0.16)
            : const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark
              ? const Color(0xFFED6C02).withValues(alpha: 0.35)
              : const Color(0xFFFFDEC0),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.notifications_off_outlined,
            color: isDark ? const Color(0xFFFFB74D) : const Color(0xFFED6C02),
            size: 22,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Notifikasi belum diizinkan. Aktifkan izin agar pengingat muncul tepat waktu.',
              style: TextStyle(
                color: colorScheme.onSurface,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: _requestPermission,
            child: Text(
              'Izinkan',
              style: TextStyle(
                color: colorScheme.primary,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: isDark
                    ? colorScheme.primary.withValues(alpha: 0.16)
                    : const Color(0xFFE8F5E9),
                shape: BoxShape.circle,
                border: Border.all(
                  color: isDark
                      ? colorScheme.primary.withValues(alpha: 0.35)
                      : const Color(0xFFC8E6C9),
                ),
              ),
              child: Icon(
                Icons.notifications_none_rounded,
                size: 36,
                color: colorScheme.primary,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Belum ada pengingat',
              style: TextStyle(
                color: colorScheme.onSurface,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Buat pengingat penyiraman, pemupukan, atau pemeriksaan daun sesuai jadwalmu.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colorScheme.onSurfaceVariant,
                fontSize: 13,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 20),
            _buildAddReminderButton(),
          ],
        ),
      ),
    );
  }

  Widget _buildReminderCard(PlantReminder reminder) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final nextTime = reminder.nextOccurrence() ?? reminder.scheduledAt;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: reminder.isActive
              ? (isDark
                    ? colorScheme.primary.withValues(alpha: 0.45)
                    : const Color(0xFFD5E6D8))
              : colorScheme.outlineVariant,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: reminder.isActive
                      ? (isDark
                            ? colorScheme.primary.withValues(alpha: 0.18)
                            : const Color(0xFFE8F5E9))
                      : (isDark
                            ? colorScheme.outlineVariant.withValues(alpha: 0.3)
                            : const Color(0xFFF2F4F3)),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  reminder.type.icon,
                  color: reminder.isActive
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      reminder.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: reminder.isActive
                            ? colorScheme.onSurface
                            : colorScheme.onSurfaceVariant,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      reminder.plantName != null
                          ? '${reminder.type.label} • ${reminder.plantName}'
                          : reminder.type.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colorScheme.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Switch(
                value: reminder.isActive,
                activeThumbColor: colorScheme.primary,
                onChanged: (value) => ref
                    .read(reminderProvider.notifier)
                    .toggleReminder(reminder, value),
              ),
            ],
          ),
          if (reminder.description != null &&
              reminder.description!.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              reminder.description!,
              style: TextStyle(
                color: colorScheme.onSurfaceVariant,
                fontSize: 12.5,
                height: 1.4,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? colorScheme.primary.withValues(alpha: 0.10)
                            : const Color(0xFFF3F8F4),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        _formatDateTime(nextTime),
                        style: TextStyle(
                          color: colorScheme.onSurface,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? colorScheme.primary.withValues(alpha: 0.18)
                            : const Color(0xFFE8F5E9),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        reminder.repeatSummary,
                        style: TextStyle(
                          color: colorScheme.primary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Edit Pengingat',
                onPressed: () =>
                    context.pushNamed('edit-reminder', extra: reminder),
                icon: Icon(
                  Icons.edit_outlined,
                  size: 19,
                  color: colorScheme.primary,
                ),
              ),
              IconButton(
                tooltip: 'Hapus Pengingat',
                onPressed: () => _confirmDelete(reminder),
                icon: Icon(
                  Icons.delete_outline_rounded,
                  size: 19,
                  color: colorScheme.error,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
