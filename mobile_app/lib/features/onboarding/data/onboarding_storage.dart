import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

/// Menyimpan penanda persisten bahwa introduction onboarding sudah pernah diselesaikan.
///
/// Kegagalan membaca status TIDAK pernah dianggap sebagai bukti bahwa pengguna
/// sudah menyelesaikan onboarding (mengembalikan `false` secara aman).
class OnboardingStorage {
  const OnboardingStorage({this.directoryProvider});

  final Future<String> Function()? directoryProvider;

  static const String _markerFileName = 'leafittome_onboarding.marker';

  Future<bool> hasSeenOnboarding() async {
    try {
      final file = await _markerFile();
      return await file.exists();
    } catch (e) {
      debugPrint('Gagal membaca status onboarding: $e');
      return false;
    }
  }

  Future<void> markOnboardingSeen() async {
    try {
      final file = await _markerFile();
      if (!await file.parent.exists()) {
        await file.parent.create(recursive: true);
      }
      await file.writeAsString(
        DateTime.now().toUtc().toIso8601String(),
        flush: true,
      );
    } catch (e) {
      debugPrint('Gagal menyimpan status onboarding: $e');
    }
  }

  /// Menghapus marker onboarding secara eksplisit untuk kebutuhan pengujian/replay
  /// tanpa menyentuh database SQLite, riwayat pemindaian, maupun sesi akun.
  Future<void> resetOnboarding() async {
    try {
      final file = await _markerFile();
      if (await file.exists()) {
        await file.delete();
      }
    } catch (e) {
      debugPrint('Gagal mereset status onboarding: $e');
    }
  }

  Future<File> _markerFile() async {
    final directory = await (directoryProvider ?? getDatabasesPath)();
    return File('$directory${Platform.pathSeparator}$_markerFileName');
  }
}
