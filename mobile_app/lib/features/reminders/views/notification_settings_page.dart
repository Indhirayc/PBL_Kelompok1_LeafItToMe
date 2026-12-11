import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/widgets/app_content_layout.dart';
import '../../../core/widgets/app_feedback.dart';
import '../models/plant_reminder.dart';
import '../providers/reminder_provider.dart';

class NotificationSettingsPage extends ConsumerStatefulWidget {
  const NotificationSettingsPage({super.key});

  @override
  ConsumerState<NotificationSettingsPage> createState() =>
      _NotificationSettingsPageState();
}

class _NotificationSettingsPageState
    extends ConsumerState<NotificationSettingsPage> {
  bool? _permissionGranted;
  bool _checkingPermission = false;

  @override
  void initState() {
    super.initState();
    unawaited(_checkPermission());
  }

  Future<void> _checkPermission() async {
    if (_checkingPermission) return;
    setState(() => _checkingPermission = true);
    try {
      final granted = await ref
          .read(notificationServiceProvider)
          .areNotificationsEnabled();
      if (mounted) {
        setState(() {
          _permissionGranted = granted;
          _checkingPermission = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _permissionGranted = null;
          _checkingPermission = false;
        });
      }
    }
  }

  Future<void> _requestPermission() async {
    try {
      final granted = await ref
          .read(notificationServiceProvider)
          .requestPermission();
      if (!mounted) return;
      setState(() => _permissionGranted = granted);
      if (granted) {
        AppFeedback.showSuccess(context, 'Izin notifikasi telah diaktifkan.');
      } else {
        AppFeedback.showWarning(
          context,
          'Izin notifikasi belum diberikan. Aktifkan melalui pengaturan perangkat.',
        );
      }
    } catch (_) {
      if (mounted) {
        AppFeedback.showError(
          context,
          'Gagal memeriksa izin notifikasi perangkat.',
        );
      }
    }
  }

  Future<void> _toggleCategory(
    ReminderType type,
    List<PlantReminder> allReminders,
    bool targetActive,
  ) async {
    final matching = allReminders.where((r) => r.type == type).toList();
    if (matching.isEmpty) {
      if (mounted) {
        AppFeedback.showInfo(
          context,
          'Belum ada jadwal ${type.label.toLowerCase()}. Silakan buat jadwal baru.',
        );
        context.pushNamed('add-reminder');
      }
      return;
    }

    final notifier = ref.read(reminderProvider.notifier);
    for (final reminder in matching) {
      if (reminder.isActive != targetActive) {
        await notifier.toggleReminder(reminder, targetActive);
      }
    }

    if (mounted) {
      AppFeedback.showSuccess(
        context,
        targetActive
            ? 'Pengingat ${type.label.toLowerCase()} diaktifkan.'
            : 'Pengingat ${type.label.toLowerCase()} dinonaktifkan.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final notificationsEnabled = ref.watch(notificationsEnabledProvider);
    final remindersAsync = ref.watch(reminderProvider);
    final reminders = remindersAsync.value ?? const <PlantReminder>[];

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
              context.goNamed('profile');
            }
          },
        ),
        title: Text(
          'Pengaturan Notifikasi',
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_permissionGranted == false) ...[
                  AppStatusBanner(
                    type: AppFeedbackType.warning,
                    title: 'Izin Notifikasi Perangkat Nonaktif',
                    message:
                        'Pengingat tetap tersimpan secara lokal di SQLite, namun notifikasi tidak dapat muncul sebelum izin perangkat diberikan.',
                    actionLabel: 'Izinkan Notifikasi',
                    onAction: _requestPermission,
                  ),
                  const SizedBox(height: 16),
                ] else if (!notificationsEnabled) ...[
                  const AppStatusBanner(
                    type: AppFeedbackType.warning,
                    title: 'Notifikasi Dinonaktifkan',
                    message:
                        'Seluruh jadwal notifikasi lokal dijeda sementara hingga Anda mengaktifkannya kembali.',
                  ),
                  const SizedBox(height: 16),
                ],
                _buildCard(
                  colorScheme: colorScheme,
                  child: Column(
                    children: [
                      SwitchListTile.adaptive(
                        key: const Key('masterNotificationSwitch'),
                        value: notificationsEnabled,
                        activeTrackColor: colorScheme.primary,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 4,
                        ),
                        title: Text(
                          'Aktifkan Notifikasi Lokal',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: colorScheme.onSurface,
                          ),
                        ),
                        subtitle: Text(
                          'Pengingat perawatan disimpan lokal tanpa server eksternal.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        onChanged: (value) async {
                          await ref
                              .read(notificationsEnabledProvider.notifier)
                              .setEnabled(value);
                          if (!context.mounted) return;
                          AppFeedback.showInfo(
                            context,
                            value
                                ? 'Notifikasi lokal diaktifkan dan jadwal diselaraskan.'
                                : 'Notifikasi lokal dinonaktifkan.',
                          );
                        },
                      ),
                      Divider(height: 1, color: colorScheme.outlineVariant),
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 4,
                        ),
                        leading: Icon(
                          _permissionGranted == true
                              ? Icons.verified_user_outlined
                              : Icons.notifications_off_outlined,
                          color: _permissionGranted == true
                              ? colorScheme.primary
                              : colorScheme.onSurfaceVariant,
                        ),
                        title: Text(
                          'Status Izin Perangkat',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: colorScheme.onSurface,
                          ),
                        ),
                        subtitle: Text(
                          _checkingPermission
                              ? 'Memeriksa izin...'
                              : switch (_permissionGranted) {
                                  true => 'Diizinkan oleh perangkat',
                                  false => 'Belum diizinkan',
                                  null => 'Status izin belum tersedia',
                                },
                          style: TextStyle(
                            fontSize: 12.5,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        trailing: _permissionGranted == false
                            ? TextButton(
                                onPressed: _requestPermission,
                                child: const Text('Aktifkan'),
                              )
                            : IconButton(
                                tooltip: 'Periksa Ulang',
                                onPressed: _checkPermission,
                                icon: Icon(
                                  Icons.refresh_rounded,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'Pengingat Perawatan',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 10),
                _buildCard(
                  colorScheme: colorScheme,
                  child: Column(
                    children: [
                      _buildCategoryTile(
                        colorScheme: colorScheme,
                        type: ReminderType.watering,
                        title: 'Pengingat Penyiraman',
                        icon: Icons.water_drop_outlined,
                        reminders: reminders,
                        enabled: notificationsEnabled,
                      ),
                      Divider(height: 1, color: colorScheme.outlineVariant),
                      _buildCategoryTile(
                        colorScheme: colorScheme,
                        type: ReminderType.fertilizing,
                        title: 'Pengingat Pemupukan',
                        icon: Icons.science_outlined,
                        reminders: reminders,
                        enabled: notificationsEnabled,
                      ),
                      Divider(height: 1, color: colorScheme.outlineVariant),
                      _buildCategoryTile(
                        colorScheme: colorScheme,
                        type: ReminderType.pruning,
                        title: 'Pengingat Pemangkasan',
                        icon: Icons.content_cut_outlined,
                        reminders: reminders,
                        enabled: notificationsEnabled,
                      ),
                      Divider(height: 1, color: colorScheme.outlineVariant),
                      _buildCategoryTile(
                        colorScheme: colorScheme,
                        type: ReminderType.inspection,
                        title: 'Pengingat Pemeriksaan Kondisi Tanaman',
                        icon: Icons.document_scanner_outlined,
                        reminders: reminders,
                        enabled: notificationsEnabled,
                      ),
                      Divider(height: 1, color: colorScheme.outlineVariant),
                      _buildCategoryTile(
                        colorScheme: colorScheme,
                        type: ReminderType.pestControl,
                        title: 'Pengingat Pemantauan Hama',
                        icon: Icons.bug_report_outlined,
                        reminders: reminders,
                        enabled: notificationsEnabled,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                ElevatedButton.icon(
                  key: const Key('manageRemindersButton'),
                  onPressed: () => context.pushNamed('reminders'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: colorScheme.primary,
                    foregroundColor: colorScheme.onPrimary,
                    elevation: 0,
                    minimumSize: const Size(double.infinity, 50),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: const Icon(Icons.event_note_outlined),
                  label: const Text(
                    'Kelola Daftar & Jadwal Pengingat',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCard({
    required ColorScheme colorScheme,
    required Widget child,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: child,
      ),
    );
  }

  Widget _buildCategoryTile({
    required ColorScheme colorScheme,
    required ReminderType type,
    required String title,
    required IconData icon,
    required List<PlantReminder> reminders,
    required bool enabled,
  }) {
    final items = reminders.where((r) => r.type == type).toList();
    final activeCount = items.where((r) => r.isActive).length;
    final hasActive = activeCount > 0;

    return SwitchListTile.adaptive(
      value: enabled && hasActive,
      activeTrackColor: colorScheme.primary,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      secondary: Icon(icon, color: colorScheme.primary),
      title: Text(
        title,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: colorScheme.onSurface,
        ),
      ),
      subtitle: Text(
        items.isEmpty
            ? 'Belum ada jadwal tersimpan'
            : '$activeCount dari ${items.length} jadwal aktif',
        style: TextStyle(
          fontSize: 12,
          color: colorScheme.onSurfaceVariant,
        ),
      ),
      onChanged: enabled
          ? (value) => _toggleCategory(type, reminders, value)
          : null,
    );
  }
}
