import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/database_providers.dart';
import '../../../core/services/notification_service.dart';
import '../data/reminder_repository.dart';
import '../models/plant_reminder.dart';

final Provider<ReminderRepository> reminderRepositoryProvider =
    Provider<ReminderRepository>((ref) => ReminderRepository());

final Provider<NotificationGateway> notificationServiceProvider =
    Provider<NotificationGateway>((ref) => LocalNotificationService.instance);

class ReminderNotifier extends AsyncNotifier<List<PlantReminder>> {
  @override
  Future<List<PlantReminder>> build() async {
    final userId = ref.watch(currentUserIdProvider);
    final repo = ref.watch(reminderRepositoryProvider);
    return repo.getAll(userId);
  }

  Future<bool> addReminder(PlantReminder reminder) async {
    final userId = ref.read(currentUserIdProvider);
    final owned = reminder.userId == userId
        ? reminder
        : reminder.copyWith(userId: userId);

    await ref.read(reminderRepositoryProvider).create(owned);
    var scheduledOk = true;
    if (owned.isActive) {
      scheduledOk = await _safeSchedule(owned);
    }
    await _reload();
    return scheduledOk;
  }

  Future<bool> updateReminder(PlantReminder reminder) async {
    final userId = ref.read(currentUserIdProvider);
    final owned = reminder.userId == userId
        ? reminder
        : reminder.copyWith(userId: userId);

    final updated = await ref.read(reminderRepositoryProvider).update(owned);
    if (updated == 0) {
      throw StateError('Pengingat tidak ditemukan pada akun ini.');
    }

    final notificationService = ref.read(notificationServiceProvider);
    var scheduledOk = true;
    if (owned.isActive) {
      scheduledOk = await _safeSchedule(owned);
    } else {
      await notificationService.cancelReminder(owned.notificationId);
    }
    await _reload();
    return scheduledOk;
  }

  Future<void> toggleReminder(PlantReminder reminder, bool isActive) async {
    final userId = ref.read(currentUserIdProvider);
    await ref
        .read(reminderRepositoryProvider)
        .toggleActive(id: reminder.id, userId: userId, isActive: isActive);

    final updated = reminder.copyWith(
      isActive: isActive,
      updatedAt: DateTime.now(),
    );
    final notificationService = ref.read(notificationServiceProvider);
    if (isActive) {
      await _safeSchedule(updated);
    } else {
      await notificationService.cancelReminder(reminder.notificationId);
    }
    await _reload();
  }

  Future<void> deleteReminder(PlantReminder reminder) async {
    final userId = ref.read(currentUserIdProvider);
    await ref
        .read(reminderRepositoryProvider)
        .delete(id: reminder.id, userId: userId);
    await ref
        .read(notificationServiceProvider)
        .cancelReminder(reminder.notificationId);
    await _reload();
  }

  Future<bool> _safeSchedule(PlantReminder reminder) async {
    try {
      final enabled = ref.read(notificationsEnabledProvider);
      if (!enabled) return false;
      await ref.read(notificationServiceProvider).scheduleReminder(reminder);
      return true;
    } catch (e, stackTrace) {
      debugPrint('Penjadwalan notifikasi gagal: $e\n$stackTrace');
      return false;
    }
  }

  Future<void> _reload() async {
    final userId = ref.read(currentUserIdProvider);
    state = AsyncData(await ref.read(reminderRepositoryProvider).getAll(userId));
  }
}

final AsyncNotifierProvider<ReminderNotifier, List<PlantReminder>>
reminderProvider = AsyncNotifierProvider<ReminderNotifier, List<PlantReminder>>(
  ReminderNotifier.new,
);

const String kNotificationsEnabledMetaKey = 'notifications_enabled';

class NotificationsEnabledNotifier extends Notifier<bool> {
  @override
  bool build() {
    unawaited(_load());
    return true;
  }

  Future<void> _load() async {
    try {
      final raw = await ref
          .read(databaseProvider)
          .getMetaValue(kNotificationsEnabledMetaKey);
      if (raw != null) {
        state = raw != 'false';
      }
    } catch (_) {
      // Abaikan bila DB belum siap di test.
    }
  }

  Future<void> setEnabled(bool enabled) async {
    state = enabled;
    try {
      await ref
          .read(databaseProvider)
          .setMetaValue(kNotificationsEnabledMetaKey, enabled ? 'true' : 'false');
    } catch (_) {}

    final notificationService = ref.read(notificationServiceProvider);
    final userId = ref.read(currentUserIdProvider);
    if (!enabled) {
      await notificationService.cancelAll();
      return;
    }

    if (userId != 'user-local' && userId.trim().isNotEmpty) {
      await notificationService.cancelAll();
      final activeReminders = await ref
          .read(reminderRepositoryProvider)
          .getActive(userId);
      for (final reminder in activeReminders) {
        await notificationService.scheduleReminder(reminder);
      }
    }
  }
}

final notificationsEnabledProvider =
    NotifierProvider<NotificationsEnabledNotifier, bool>(
      NotificationsEnabledNotifier.new,
    );

/// Menjadwalkan ulang pengingat aktif milik user saat login/startup,
/// dan membatalkan semua notifikasi sistem saat logout (tanpa menghapus SQLite).
final Provider<void> reminderLifecycleCoordinatorProvider = Provider<void>((ref) {
  final userId = ref.watch(currentUserIdProvider);
  final notificationsEnabled = ref.watch(notificationsEnabledProvider);
  final repo = ref.watch(reminderRepositoryProvider);
  final notificationService = ref.watch(notificationServiceProvider);

  Future<void> syncUserNotifications() async {
    try {
      await notificationService.cancelAll();
      if (!notificationsEnabled ||
          userId == 'user-local' ||
          userId.trim().isEmpty) {
        return;
      }
      final activeReminders = await repo.getActive(userId);
      for (final reminder in activeReminders) {
        await notificationService.scheduleReminder(reminder);
      }
    } catch (e) {
      debugPrint('Gagal menyelaraskan jadwal notifikasi lokal: $e');
    }
  }

  unawaited(syncUserNotifications());
});
