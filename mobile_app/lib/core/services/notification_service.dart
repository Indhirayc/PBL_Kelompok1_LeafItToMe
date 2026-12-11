import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../../features/reminders/models/plant_reminder.dart';

abstract interface class NotificationGateway {
  Future<void> initialize({
    void Function(String? payload)? onNotificationTap,
  });

  Future<bool> areNotificationsEnabled();

  Future<bool> requestPermission();

  Future<void> scheduleReminder(PlantReminder reminder);

  Future<void> cancelReminder(int notificationId);

  Future<void> cancelAll();

  Future<String?> getLaunchPayload();
}

class NotificationScheduleDiagnostic {
  const NotificationScheduleDiagnostic({
    required this.timestamp,
    required this.reminderId,
    required this.notificationId,
    required this.selectedTime,
    this.scheduledTime,
    required this.timezoneName,
    required this.permissionGranted,
    required this.exactAlarmAllowed,
    required this.channelEnabled,
    required this.scheduleMode,
    required this.success,
    this.error,
  });

  final DateTime timestamp;
  final String reminderId;
  final int notificationId;
  final DateTime selectedTime;
  final DateTime? scheduledTime;
  final String timezoneName;
  final bool permissionGranted;
  final bool exactAlarmAllowed;
  final bool channelEnabled;
  final String scheduleMode;
  final bool success;
  final String? error;
}

class LocalNotificationService implements NotificationGateway {
  LocalNotificationService._();

  static final LocalNotificationService instance = LocalNotificationService._();

  static const String _channelId = 'leafittome_plant_reminders';
  static const String _channelName = 'Pengingat Perawatan Tanaman';
  static const String _channelDescription =
      'Notifikasi lokal untuk jadwal penyiraman, pemupukan, dan pemeriksaan daun tomat.';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  void Function(String? payload)? _onTap;
  final List<NotificationScheduleDiagnostic> _diagnostics = [];

  List<NotificationScheduleDiagnostic> get diagnostics =>
      List.unmodifiable(_diagnostics);

  String get currentTimezoneName {
    try {
      return tz.local.name;
    } catch (_) {
      return DateTime.now().timeZoneName;
    }
  }

  void setOnNotificationTap(void Function(String? payload)? handler) {
    _onTap = handler;
  }

  void _recordDiagnostic(NotificationScheduleDiagnostic entry) {
    _diagnostics.insert(0, entry);
    if (_diagnostics.length > 30) {
      _diagnostics.removeRange(30, _diagnostics.length);
    }
    debugPrint(
      '[NotificationDiag] id=${entry.reminderId} notifId=${entry.notificationId} '
      'tz=${entry.timezoneName} perm=${entry.permissionGranted} '
      'exact=${entry.exactAlarmAllowed} channel=${entry.channelEnabled} '
      'mode=${entry.scheduleMode} selected=${entry.selectedTime} '
      'scheduled=${entry.scheduledTime} ok=${entry.success}'
      '${entry.error != null ? ' err=${entry.error}' : ''}',
    );
  }

  @override
  Future<void> initialize({
    void Function(String? payload)? onNotificationTap,
  }) async {
    if (onNotificationTap != null) {
      _onTap = onNotificationTap;
    }
    if (_initialized) return;

    _initTimezone();

    const androidSettings = AndroidInitializationSettings(
      '@mipmap/ic_launcher',
    );
    const darwinSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    const settings = InitializationSettings(
      android: androidSettings,
      iOS: darwinSettings,
    );

    final initialized = await _plugin.initialize(
      settings: settings,
      onDidReceiveNotificationResponse: (response) {
        _onTap?.call(response.payload);
      },
    );
    if (initialized == false) {
      debugPrint('[NotificationDiag] Plugin initialize mengembalikan false.');
    }

    final androidPlugin = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        _channelId,
        _channelName,
        description: _channelDescription,
        importance: Importance.high,
      ),
    );

    _initialized = true;
  }

  void _initTimezone() {
    try {
      tz_data.initializeTimeZones();
      final now = DateTime.now();
      final localOffset = now.timeZoneOffset;
      final tzName = now.timeZoneName.toUpperCase();

      // Prioritaskan zona waktu Indonesia sesuai offset/nama perangkat.
      if (tzName == 'WIB' || localOffset == const Duration(hours: 7)) {
        tz.setLocalLocation(tz.getLocation('Asia/Jakarta'));
        return;
      }
      if (tzName == 'WITA' || localOffset == const Duration(hours: 8)) {
        tz.setLocalLocation(tz.getLocation('Asia/Makassar'));
        return;
      }
      if (tzName == 'WIT' || localOffset == const Duration(hours: 9)) {
        tz.setLocalLocation(tz.getLocation('Asia/Jayapura'));
        return;
      }

      for (final location in tz.timeZoneDatabase.locations.values) {
        if (location.currentTimeZone.offset == localOffset) {
          tz.setLocalLocation(location);
          return;
        }
      }
      tz.setLocalLocation(tz.getLocation('Asia/Jakarta'));
    } catch (e, stackTrace) {
      debugPrint('Gagal inisialisasi timezone lokal: $e\n$stackTrace');
    }
  }

  @override
  Future<bool> areNotificationsEnabled() async {
    try {
      await initialize();
      final androidPlugin = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      return (await androidPlugin?.areNotificationsEnabled()) ?? true;
    } catch (e, stackTrace) {
      debugPrint('Gagal memeriksa izin notifikasi: $e\n$stackTrace');
      return false;
    }
  }

  Future<bool> isChannelEnabled() async {
    try {
      await initialize();
      final androidPlugin = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      final channels = await androidPlugin?.getNotificationChannels();
      if (channels == null) return true;
      for (final channel in channels) {
        if (channel.id == _channelId) {
          return channel.importance != Importance.none;
        }
      }
      return true;
    } catch (e) {
      debugPrint('Gagal memeriksa status channel notifikasi: $e');
      return true;
    }
  }

  Future<bool> canScheduleExactAlarms() async {
    try {
      await initialize();
      final androidPlugin = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      return (await androidPlugin?.canScheduleExactNotifications()) ?? false;
    } catch (e) {
      debugPrint('Gagal memeriksa izin exact alarm: $e');
      return false;
    }
  }

  Future<bool> requestExactAlarmPermission() async {
    try {
      await initialize();
      final androidPlugin = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      return (await androidPlugin?.requestExactAlarmsPermission()) ?? false;
    } catch (e) {
      debugPrint('Gagal meminta izin exact alarm: $e');
      return false;
    }
  }

  Future<List<PendingNotificationRequest>> getPendingNotifications() async {
    try {
      await initialize();
      return await _plugin.pendingNotificationRequests();
    } catch (e, stackTrace) {
      debugPrint('Gagal membaca pending notifications: $e\n$stackTrace');
      return const [];
    }
  }

  @override
  Future<bool> requestPermission() async {
    try {
      await initialize();
      final androidPlugin = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      final granted = await androidPlugin?.requestNotificationsPermission();
      return granted ?? await areNotificationsEnabled();
    } catch (e, stackTrace) {
      debugPrint('Gagal meminta izin notifikasi: $e\n$stackTrace');
      return false;
    }
  }

  @override
  Future<void> scheduleReminder(PlantReminder reminder) async {
    await initialize();
    // Selalu batalkan jadwal lama agar tidak terjadi duplikasi notifikasi.
    await cancelReminder(reminder.notificationId);

    if (!reminder.isActive) return;

    final next = reminder.nextOccurrence();
    if (next == null) {
      _recordDiagnostic(
        NotificationScheduleDiagnostic(
          timestamp: DateTime.now(),
          reminderId: reminder.id,
          notificationId: reminder.notificationId,
          selectedTime: reminder.scheduledAt,
          scheduledTime: null,
          timezoneName: currentTimezoneName,
          permissionGranted: await areNotificationsEnabled(),
          exactAlarmAllowed: await canScheduleExactAlarms(),
          channelEnabled: await isChannelEnabled(),
          scheduleMode: 'skipped_past',
          success: false,
          error: 'Waktu pengingat sudah berlalu.',
        ),
      );
      return;
    }

    final permissionGranted = await areNotificationsEnabled();
    final exactAllowed = await canScheduleExactAlarms();
    final channelEnabled = await isChannelEnabled();
    final scheduleMode = exactAllowed
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;

    final tzTime = tz.TZDateTime.from(next, tz.local);
    final matchComponents = switch (reminder.repeatType) {
      ReminderRepeatType.daily => DateTimeComponents.time,
      ReminderRepeatType.weekly => DateTimeComponents.dayOfWeekAndTime,
      ReminderRepeatType.none || ReminderRepeatType.customInterval => null,
    };

    final bodyText = _buildBodyText(reminder);
    final payload = jsonEncode({
      'reminderId': reminder.id,
      'userId': reminder.userId,
      if (reminder.plantId != null) 'plantId': reminder.plantId,
    });

    const androidDetails = AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: _channelDescription,
      importance: Importance.high,
      priority: Priority.high,
    );
    const details = NotificationDetails(android: androidDetails);

    try {
      await _plugin.zonedSchedule(
        id: reminder.notificationId,
        title: '${reminder.type.label}: ${reminder.title}',
        body: bodyText,
        scheduledDate: tzTime,
        notificationDetails: details,
        androidScheduleMode: scheduleMode,
        matchDateTimeComponents: matchComponents,
        payload: payload,
      );
      _recordDiagnostic(
        NotificationScheduleDiagnostic(
          timestamp: DateTime.now(),
          reminderId: reminder.id,
          notificationId: reminder.notificationId,
          selectedTime: reminder.scheduledAt,
          scheduledTime: next,
          timezoneName: currentTimezoneName,
          permissionGranted: permissionGranted,
          exactAlarmAllowed: exactAllowed,
          channelEnabled: channelEnabled,
          scheduleMode: scheduleMode.name,
          success: true,
        ),
      );
    } catch (e, stackTrace) {
      // Fallback bila exact alarm ditolak OS di tengah jalan.
      if (scheduleMode == AndroidScheduleMode.exactAllowWhileIdle) {
        try {
          await _plugin.zonedSchedule(
            id: reminder.notificationId,
            title: '${reminder.type.label}: ${reminder.title}',
            body: bodyText,
            scheduledDate: tzTime,
            notificationDetails: details,
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            matchDateTimeComponents: matchComponents,
            payload: payload,
          );
          _recordDiagnostic(
            NotificationScheduleDiagnostic(
              timestamp: DateTime.now(),
              reminderId: reminder.id,
              notificationId: reminder.notificationId,
              selectedTime: reminder.scheduledAt,
              scheduledTime: next,
              timezoneName: currentTimezoneName,
              permissionGranted: permissionGranted,
              exactAlarmAllowed: false,
              channelEnabled: channelEnabled,
              scheduleMode: 'inexactAllowWhileIdle (fallback)',
              success: true,
            ),
          );
          return;
        } catch (fallbackError, fallbackStack) {
          _recordDiagnostic(
            NotificationScheduleDiagnostic(
              timestamp: DateTime.now(),
              reminderId: reminder.id,
              notificationId: reminder.notificationId,
              selectedTime: reminder.scheduledAt,
              scheduledTime: next,
              timezoneName: currentTimezoneName,
              permissionGranted: permissionGranted,
              exactAlarmAllowed: exactAllowed,
              channelEnabled: channelEnabled,
              scheduleMode: 'fallback_failed',
              success: false,
              error: '$fallbackError',
            ),
          );
          debugPrint(
            'Penjadwalan notifikasi gagal total: $fallbackError\n$fallbackStack',
          );
          rethrow;
        }
      }

      _recordDiagnostic(
        NotificationScheduleDiagnostic(
          timestamp: DateTime.now(),
          reminderId: reminder.id,
          notificationId: reminder.notificationId,
          selectedTime: reminder.scheduledAt,
          scheduledTime: next,
          timezoneName: currentTimezoneName,
          permissionGranted: permissionGranted,
          exactAlarmAllowed: exactAllowed,
          channelEnabled: channelEnabled,
          scheduleMode: scheduleMode.name,
          success: false,
          error: '$e',
        ),
      );
      debugPrint('Penjadwalan notifikasi gagal: $e\n$stackTrace');
      rethrow;
    }
  }

  /// Menjadwalkan notifikasi uji coba singkat untuk kebutuhan diagnostik.
  Future<DateTime> scheduleDiagnosticTestNotification({
    Duration delay = const Duration(seconds: 15),
  }) async {
    await initialize();
    final target = DateTime.now().add(delay);
    final tzTime = tz.TZDateTime.from(target, tz.local);
    final exactAllowed = await canScheduleExactAlarms();
    final mode = exactAllowed
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;
    const testId = 999001;

    await cancelReminder(testId);
    await _plugin.zonedSchedule(
      id: testId,
      title: 'Uji Notifikasi LeafItToMe',
      body: 'Notifikasi lokal berhasil dijadwalkan pada ${target.hour.toString().padLeft(2, '0')}:${target.minute.toString().padLeft(2, '0')}.',
      scheduledDate: tzTime,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          _channelName,
          channelDescription: _channelDescription,
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
      androidScheduleMode: mode,
    );

    _recordDiagnostic(
      NotificationScheduleDiagnostic(
        timestamp: DateTime.now(),
        reminderId: 'DIAG-TEST',
        notificationId: testId,
        selectedTime: target,
        scheduledTime: target,
        timezoneName: currentTimezoneName,
        permissionGranted: await areNotificationsEnabled(),
        exactAlarmAllowed: exactAllowed,
        channelEnabled: await isChannelEnabled(),
        scheduleMode: mode.name,
        success: true,
      ),
    );

    return target;
  }

  String _buildBodyText(PlantReminder reminder) {
    final desc = reminder.description?.trim() ?? '';
    final plant = reminder.plantName?.trim() ?? '';
    if (plant.isNotEmpty && desc.isNotEmpty) {
      return '$plant — $desc';
    }
    if (plant.isNotEmpty) {
      return 'Pengingat perawatan untuk $plant.';
    }
    if (desc.isNotEmpty) {
      return desc;
    }
    return 'Waktunya merawat tanaman tomatmu di LeafItToMe.';
  }

  @override
  Future<void> cancelReminder(int notificationId) async {
    try {
      await initialize();
      await _plugin.cancel(id: notificationId);
    } catch (e) {
      debugPrint('Gagal membatalkan notifikasi $notificationId: $e');
    }
  }

  @override
  Future<void> cancelAll() async {
    try {
      await initialize();
      await _plugin.cancelAll();
    } catch (e) {
      debugPrint('Gagal membatalkan seluruh notifikasi: $e');
    }
  }

  @override
  Future<String?> getLaunchPayload() async {
    try {
      await initialize();
      final details = await _plugin.getNotificationAppLaunchDetails();
      if (details != null && details.didNotificationLaunchApp) {
        return details.notificationResponse?.payload;
      }
      return null;
    } catch (e) {
      debugPrint('Gagal membaca detail peluncuran notifikasi: $e');
      return null;
    }
  }
}
