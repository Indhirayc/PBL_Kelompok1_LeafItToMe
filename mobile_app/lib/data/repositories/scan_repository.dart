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
    if (userId == 'user-local') return;

    if (_syncManager.usesPhpSync) {
      try {
        await _syncManager.syncPendingRecords(userId);
      } catch (error, stackTrace) {
        debugPrint(
          'Gagal memulihkan riwayat scan dari server PHP: $error\n$stackTrace',
        );
      }
      return;
    }

    if (_firestoreSource == null && Firebase.apps.isEmpty) return;

    try {
      final source = _firestoreSource ?? FirestoreScanSource();
      final cloudScans = await source.getUserScans(userId);
      await _localDb.insertMissingScans(cloudScans);
    } catch (error, stackTrace) {
      debugPrint(
        'Gagal memulihkan riwayat scan dari cloud: $error\n$stackTrace',
      );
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
    await _localDb.deleteScan(id);
  }
}
