import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/services/notification_service.dart';
import '../../../core/widgets/app_content_layout.dart';
import '../../../core/widgets/app_feedback.dart';
import '../providers/reminder_provider.dart';
import 'reminders_page.dart';

class NotificationsAndRemindersPage extends ConsumerStatefulWidget {
  const NotificationsAndRemindersPage({super.key});

  @override
  ConsumerState<NotificationsAndRemindersPage> createState() =>
      _NotificationsAndRemindersPageState();
}

class _NotificationsAndRemindersPageState
    extends ConsumerState<NotificationsAndRemindersPage> {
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
        AppFeedback.showSuccess(
          context,
          'Izin notifikasi perangkat berhasil diaktifkan.',
        );
      } else {
        AppFeedback.showWarning(
          context,
          'Izin notifikasi masih nonaktif. Aktifkan melalui pengaturan perangkat.',
        );
      }
    } catch (_) {
      if (mounted) {
        AppFeedback.showWarning(
          context,
          'Izin notifikasi belum dapat diminta pada perangkat ini.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final notificationsEnabled = ref.watch(notificationsEnabledProvider);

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
          'Notifikasi & Pengingat',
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
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppPageSpacing.horizontal,
                  AppPageSpacing.top,
                  AppPageSpacing.horizontal,
                  12,
                ),
                child: Material(
                  color: colorScheme.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(color: colorScheme.outlineVariant),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      SwitchListTile.adaptive(
                        key: const Key('notificationsToggleSwitch'),
                        value: notificationsEnabled,
                        activeTrackColor: colorScheme.primary,
                        secondary: Icon(
                          notificationsEnabled
                              ? Icons.notifications_active_outlined
                              : Icons.notifications_off_outlined,
                          color: colorScheme.primary,
                        ),
                        title: Text(
                          'Aktifkan Notifikasi Lokal',
                          style: TextStyle(
                            color: colorScheme.onSurface,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          notificationsEnabled
                              ? 'Pengingat penyiraman, pemupukan & pemeriksaan aktif.'
                              : 'Semua notifikasi lokal sementara dijeda.',
                          style: TextStyle(
                            color: colorScheme.onSurfaceVariant,
                            fontSize: 12,
                          ),
                        ),
                        onChanged: (value) async {
                          await ref
                              .read(notificationsEnabledProvider.notifier)
                              .setEnabled(value);
                        },
                      ),
                      Divider(color: colorScheme.outlineVariant, height: 1),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                        child: Row(
                          children: [
                            Icon(
                              _permissionGranted == true
                                  ? Icons.verified_user_outlined
                                  : Icons.perm_device_information_rounded,
                              size: 18,
                              color: _permissionGranted == true
                                  ? colorScheme.primary
                                  : colorScheme.error,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _permissionGranted == true
                                    ? 'Izin notifikasi perangkat aktif'
                                    : _permissionGranted == false
                                        ? 'Izin notifikasi perangkat belum aktif'
                                        : 'Memeriksa izin notifikasi perangkat...',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: colorScheme.onSurface,
                                ),
                              ),
                            ),
                            if (_permissionGranted == false)
                              TextButton(
                                onPressed: _requestPermission,
                                child: const Text('Aktifkan'),
                              ),
                          ],
                        ),
                      ),
                      if (kDebugMode) ...[
                        Divider(color: colorScheme.outlineVariant, height: 1),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: TextButton.icon(
                                  onPressed: _showDiagnosticsSheet,
                                  icon: const Icon(
                                    Icons.bug_report_outlined,
                                    size: 16,
                                  ),
                                  label: const Text(
                                    'Diagnostik Notifikasi',
                                    style: TextStyle(fontSize: 12),
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: () async {
                                  final target = await LocalNotificationService
                                      .instance
                                      .scheduleDiagnosticTestNotification();
                                  if (!context.mounted) return;
                                  AppFeedback.showSuccess(
                                    context,
                                    'Notifikasi uji dijadwalkan pukul '
                                    '${target.hour.toString().padLeft(2, '0')}:'
                                    '${target.minute.toString().padLeft(2, '0')}:'
                                    '${target.second.toString().padLeft(2, '0')}.',
                                  );
                                },
                                child: const Text(
                                  'Uji 15 dtk',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const Expanded(child: RemindersPage(embedded: true)),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showDiagnosticsSheet() async {
    final service = LocalNotificationService.instance;
    final pending = await service.getPendingNotifications();
    final exact = await service.canScheduleExactAlarms();
    final channel = await service.isChannelEnabled();
    final diags = service.diagnostics;
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final colorScheme = Theme.of(sheetContext).colorScheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Diagnostik Local Notification',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Timezone: ${service.currentTimezoneName}\n'
                    'Izin Notifikasi: $_permissionGranted\n'
                    'Exact Alarm: $exact\n'
                    'Channel Aktif: $channel\n'
                    'Pending Terdaftar: ${pending.length}',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: colorScheme.onSurfaceVariant,
                      height: 1.45,
                    ),
                  ),
                  if (pending.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    for (final item in pending.take(5))
                      Text(
                        '• #${item.id}: ${item.title ?? '-'}',
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.onSurface,
                        ),
                      ),
                  ],
                  if (diags.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      'Log Terakhir (${diags.first.scheduleMode}): '
                      '${diags.first.success ? 'SUKSES' : 'GAGAL (${diags.first.error})'}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: diags.first.success
                            ? colorScheme.primary
                            : colorScheme.error,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
