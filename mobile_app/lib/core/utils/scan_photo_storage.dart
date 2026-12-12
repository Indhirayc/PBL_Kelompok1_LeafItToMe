import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Menyalin berkas foto pemeriksaan dari direktori cache sementara ke
/// direktori dokumen aplikasi yang persisten tanpa kompresi atau mengubah byte.
abstract final class ScanPhotoStorage {
  static Future<String> persistIfNeeded(
    String sourcePath, {
    String? scanId,
    Future<Directory> Function()? directoryProvider,
  }) async {
    final trimmed = sourcePath.trim();
    if (trimmed.isEmpty ||
        trimmed.startsWith('http://') ||
        trimmed.startsWith('https://') ||
        trimmed.startsWith('assets/')) {
      return sourcePath;
    }

    final sourceFile = File(trimmed);
    if (!await sourceFile.exists()) {
      return sourcePath;
    }

    try {
      final baseDir = directoryProvider != null
          ? await directoryProvider()
          : Directory(await getDatabasesPath());
      final photosDir = Directory(p.join(baseDir.path, 'scan_photos'));
      if (!await photosDir.exists()) {
        await photosDir.create(recursive: true);
      }

      // Jika sudah berada di dalam direktori persisten, tidak perlu disalin ulang.
      final normalizedSource = p.normalize(sourceFile.path);
      final normalizedPhotosDir = p.normalize(photosDir.path);
      if (normalizedSource.startsWith(normalizedPhotosDir)) {
        return sourceFile.path;
      }

      final ext = p.extension(trimmed).isNotEmpty ? p.extension(trimmed) : '.jpg';
      final safePrefix = (scanId ?? 'scan_${DateTime.now().microsecondsSinceEpoch}')
          .replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final targetPath = p.join(photosDir.path, '$safePrefix$ext');
      final copied = await sourceFile.copy(targetPath);
      return copied.path;
    } catch (e) {
      debugPrint('Gagal menyalin foto pemeriksaan ke penyimpanan persisten: $e');
      return sourcePath;
    }
  }
}
