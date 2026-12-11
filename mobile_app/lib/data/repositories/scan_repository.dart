// ignore_for_file: prefer_initializing_formals

import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../datasources/local/app_database.dart';
import '../datasources/remote/firestore_scan_source.dart';
import '../models/scan_record_model.dart';
import '../../core/sync/sync_manager.dart';
import '../../core/utils/scan_photo_storage.dart';

class ScanRepository {
  final AppDatabase _localDb;
  final SyncManager _syncManager;
  final FirestoreScanReader? _firestoreSource;

  ScanRepository({
    AppDatabase? localDb,
    SyncManager? syncManager,
    FirestoreScanReader? firestoreSource,
  }) : _localDb = localDb ?? AppDatabase.instance,
       _syncManager = syncManager ?? SyncManager(),
       _firestoreSource = firestoreSource;

  Future<void> saveScanResult(ScanRecordModel record) async {
    final persistedPath = await ScanPhotoStorage.persistIfNeeded(
      record.localImagePath,
      scanId: record.id,
    );
    final persistedRecord = persistedPath == record.localImagePath
        ? record
        : record.copyWith(localImagePath: persistedPath);
    await _localDb.saveScanResult(persistedRecord);
    unawaited(
      _syncManager
          .syncPendingRecords(persistedRecord.userId)
          .then<void>(
            (result) {
              if (result.hasFailures) {
                debugPrint(
                  '${result.failedCount} scan belum tersinkronisasi: '
                  '${result.errors.join('; ')}',
                );
              }
            },
            onError: (Object error, StackTrace stackTrace) {
              debugPrint('Sinkronisasi otomatis gagal: $error\n$stackTrace');
            },
          ),
    );
  }

  Future<List<ScanRecordModel>> getUserHistory(String userId) async {
    return await _localDb.getScansByUser(userId);
  }

  /// Memulihkan riwayat scan tersinkron dari PHP backend (atau Firestore) ke SQLite lokal
  /// tanpa menimpa data lokal yang masih pending.
  Future<void> restoreCloudScans(String userId) async {
    await restoreCloudScansWithResult(userId);
  }

  /// Sama seperti [restoreCloudScans], mengembalikan `true` hanya jika pull
  /// berhasil diselesaikan tanpa error agar status sesi tidak ditandai terlalu awal.
  Future<bool> restoreCloudScansWithResult(String userId) async {
    if (userId == 'user-local') return false;

    if (_syncManager.usesPhpSync) {
      try {
        await _localDb.resetScanCursorIfResyncNeeded(userId);
        final res = await _syncManager.syncPendingRecords(userId);
        final pullFailed = res.errors.any((e) => e.startsWith('Pull gagal:'));
        debugPrint(
          '[ScanSync] restoreCloudScans user=$userId pulled=${res.pulledCount} '
          'pushed=${res.syncedIds.length} pullFailed=$pullFailed',
        );
        return !pullFailed;
      } catch (error, stackTrace) {
        debugPrint(
          'Gagal memulihkan riwayat scan dari server PHP: $error\n$stackTrace',
        );
        return false;
      }
    }

    if (_firestoreSource == null && Firebase.apps.isEmpty) return false;

    try {
      final source = _firestoreSource ?? FirestoreScanSource();
      final cloudScans = await source.getUserScans(userId);
      await _localDb.insertMissingScans(cloudScans);
      return true;
    } catch (error, stackTrace) {
      debugPrint(
        'Gagal memulihkan riwayat scan dari cloud: $error\n$stackTrace',
      );
      return false;
    }
  }

  Future<List<ScanRecordModel>> getScansByPlantId(
    String plantId,
    String userId,
  ) async {
    return _localDb.getScansByPlantId(plantId, userId);
  }

  Future<List<ScanRecordModel>> getUnsyncedScans(String userId) {
    return _localDb.getUnsyncedScans(userId);
  }

  Future<SyncBatchResult> triggerSync(String userId) {
    return _syncManager.syncPendingRecords(userId);
  }

  Future<void> deleteScan(String id) async {
    await _localDb.deleteScanLocally(id);
  }

  Future<int> deleteScanLocally(String id, {String? userId}) {
    return _localDb.deleteScanLocally(id, userId: userId);
  }

  Future<int> deleteScanPermanently(String id, {String? userId}) async {
    final deleted = await _localDb.deleteScanPermanently(id, userId: userId);
    if (deleted > 0 &&
        userId != null &&
        userId.isNotEmpty &&
        userId != 'user-local' &&
        _syncManager.usesPhpSync) {
      try {
        await _syncManager.syncPendingRecords(userId);
      } catch (e) {
        debugPrint('Hapus permanen diantrekan untuk sync berikutnya: $e');
      }
    }
    return deleted;
  }
}
