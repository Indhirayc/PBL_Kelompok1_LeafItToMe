import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

/// Menyimpan status penyelesaian interactive tutorial secara persisten per akun pengguna.
///
/// Status ini terpisah dari introduction onboarding dan tidak dihapus saat logout.
/// Kegagalan membaca file tidak pernah dianggap sebagai bukti tutorial selesai.
class TutorialStorage {
  const TutorialStorage({this.directoryProvider});

  final Future<String> Function()? directoryProvider;

  Future<bool> hasCompletedTutorial(String userId) async {
    if (userId.trim().isEmpty) return false;
    try {
      final file = await _markerFile(userId);
      return await file.exists();
    } catch (e) {
      debugPrint('Gagal membaca status tutorial untuk $userId: $e');
      return false;
    }
  }

  Future<void> markTutorialCompleted(String userId) async {
    if (userId.trim().isEmpty) return;
    try {
      final file = await _markerFile(userId);
      if (!await file.parent.exists()) {
        await file.parent.create(recursive: true);
      }
      await file.writeAsString(
        DateTime.now().toUtc().toIso8601String(),
        flush: true,
      );
    } catch (e) {
      debugPrint('Gagal menyimpan status tutorial untuk $userId: $e');
    }
  }

  Future<void> resetTutorial(String userId) async {
    if (userId.trim().isEmpty) return;
    try {
      final file = await _markerFile(userId);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (e) {
      debugPrint('Gagal mereset status tutorial untuk $userId: $e');
    }
  }

  Future<File> _markerFile(String userId) async {
    final directory = await (directoryProvider ?? getDatabasesPath)();
    final safeId = userId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return File(
      '$directory${Platform.pathSeparator}leafittome_tutorial_$safeId.marker',
    );
  }
}
