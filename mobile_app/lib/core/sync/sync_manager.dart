// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../errors/exceptions.dart';
import '../network/api_config.dart';
import '../../data/datasources/local/app_database.dart';
import '../../data/datasources/remote/cloudinary_source.dart';
import '../../data/datasources/remote/firestore_scan_source.dart';
import '../../data/datasources/remote/plant_api_source.dart';
import '../../data/datasources/remote/scan_api_source.dart';
import '../../data/datasources/remote/sync_api_source.dart';

class SyncBatchResult {
  const SyncBatchResult({
    required this.syncedIds,
    required this.failedIds,
    this.errors = const [],
    this.pulledCount = 0,
    this.conflictCount = 0,
    this.photoUploadedCount = 0,
    this.photoPendingCount = 0,
    this.quarantinedCount = 0,
    this.syncedAt,
  });

  final List<String> syncedIds;
  final List<String> failedIds;
  final List<String> errors;
  final int pulledCount;
  final int conflictCount;
  final int photoUploadedCount;
  final int photoPendingCount;
  final int quarantinedCount;
  final DateTime? syncedAt;

  int get syncedCount => syncedIds.length;
  int get failedCount => failedIds.length;
  bool get hasFailures => failedIds.isNotEmpty;

  factory SyncBatchResult.offline(Iterable<String> pendingIds) {
    return SyncBatchResult(
      syncedIds: const [],
      failedIds: pendingIds.toList(),
      errors: const ['Mode offline aktif. Hubungkan perangkat lalu coba lagi.'],
    );
  }

  factory SyncBatchResult.failed(Iterable<String> pendingIds, Object error) {
    return SyncBatchResult(
      syncedIds: const [],
      failedIds: pendingIds.toList(),
      errors: [error.toString()],
    );
  }
}

class SyncManager {
  SyncManager({
    AppDatabase? localDb,
    ScanApiSource? apiSource,
    PlantApiSource? plantApiSource,
    SyncApiSource? syncApiSource,
    ApiConfig? apiConfig,
    ScanImageUploader? cloudinarySource,
    SignedCloudinaryUploader? signedCloudinaryUploader,
    FirestoreScanWriter? firestoreSource,
    this.maxRetries = 3,
    this.initialBackoff = const Duration(milliseconds: 250),
    this.maxBackoff = const Duration(seconds: 8),
  }) : _localDb = localDb ?? AppDatabase.instance,
       _apiSource = apiSource,
       _plantApiSource = plantApiSource,
       _syncApiSource = syncApiSource,
       _apiConfig = apiConfig,
       _cloudinarySource = cloudinarySource,
       _signedCloudinaryUploader = signedCloudinaryUploader,
       _firestoreSource = firestoreSource;

  final AppDatabase _localDb;
  final ScanApiSource? _apiSource;
  final PlantApiSource? _plantApiSource;
  final SyncApiSource? _syncApiSource;
  final ApiConfig? _apiConfig;
  final ScanImageUploader? _cloudinarySource;
  final SignedCloudinaryUploader? _signedCloudinaryUploader;
  final FirestoreScanWriter? _firestoreSource;
  final int maxRetries;
  final Duration initialBackoff;
  final Duration maxBackoff;

  static bool isPhotoAlreadySynced(String? cloudImageUrl) {
    if (cloudImageUrl == null || cloudImageUrl.trim().isEmpty) return false;
    final trimmed = cloudImageUrl.trim();
    return trimmed.startsWith('https://res.cloudinary.com/amoce42r/image/private/') ||
        trimmed.startsWith('https://res.cloudinary.com/amoce42r/image/upload/') ||
        trimmed.startsWith('/api/scans/');
  }

  final Map<String, Future<SyncBatchResult>> _inFlightSyncs = {};

  bool get usesPhpSync =>
      _syncApiSource != null && (_apiConfig?.isConfigured ?? true);

  Future<SyncBatchResult> syncPendingRecords(String userId) {
    if (userId.isEmpty || userId == 'user-local') {
      return Future.value(const SyncBatchResult(syncedIds: [], failedIds: []));
    }

    final existing = _inFlightSyncs[userId];
    if (existing != null) return existing;

    final future = usesPhpSync
        ? _runTwoWayPhpSync(userId)
        : (_apiConfig != null && !_apiConfig.isConfigured) ||
                _firestoreSource == null
            ? _failUnconfiguredBackendSync(userId)
            : _runLegacySyncPendingRecords(userId);
    _inFlightSyncs[userId] = future;
    return future.whenComplete(() {
      if (identical(_inFlightSyncs[userId], future)) {
        _inFlightSyncs.remove(userId);
      }
    });
  }

  Future<SyncBatchResult> _runTwoWayPhpSync(String userId) async {
    final syncedIds = <String>[];
    final failedIds = <String>[];
    final errors = <String>[];
    var pulledCount = 0;
    var conflictCount = 0;
    var photoUploadedCount = 0;
    var photoPendingCount = 0;

    // 1. Recovery: pastikan scan berstatus pending yang belum ada di sync_queue ikut diproses
    final unsyncedScans = await _localDb.getUnsyncedScans(userId);
    for (final scan in unsyncedScans) {
      await _localDb.syncQueueDao.enqueue(
        entityType: 'scan',
        entityId: scan.id,
        operation: 'upsert',
        userId: userId,
        payload: jsonEncode({
          ...scan.toApiJson(),
          'user_id': userId,
          'operation': 'upsert',
          'updated_at': scan.scannedAt.toUtc().toIso8601String(),
        }),
      );
    }

    // 2. Push queue khusus milik userId
    final queueItems = await _localDb.getPendingQueueForUser(userId);
    final plantPayloads = <Map<String, dynamic>>[];
    final scanPayloads = <Map<String, dynamic>>[];
    final queueOps = <String, String>{};

    for (final row in queueItems) {
      final queueId = row['id'] as String? ?? '';
      final entityType = row['entity_type'] as String? ?? '';
      final entityId = row['entity_id'] as String? ?? '';
      final operation = row['operation'] as String? ?? 'upsert';
      final rawPayload = row['payload'] as String? ?? '{}';

      try {
        final decoded = jsonDecode(rawPayload);
        if (decoded is! Map<String, dynamic>) {
          throw const FormatException('Payload harus berupa JSON object.');
        }
        final payloadUserId = decoded['user_id'];
        if (payloadUserId is String &&
            payloadUserId.trim().isNotEmpty &&
            payloadUserId.trim() != userId) {
          failedIds.add(entityId);
          errors.add('$entityId: mismatch user_id pada payload antrean');
          if (queueId.isNotEmpty) {
            await _localDb.syncQueueDao.quarantineRow(
              id: queueId,
              reason: 'Kepemilikan user_id pada payload tidak cocok.',
            );
          }
          continue;
        }
        final itemPayload = Map<String, dynamic>.from(decoded);
        itemPayload['operation'] = operation;

        if (entityType == 'plant') {
          plantPayloads.add(itemPayload);
          queueOps['plant:$entityId'] = operation;
        } else if (entityType == 'scan') {
          scanPayloads.add(itemPayload);
          queueOps['scan:$entityId'] = operation;
        }
      } catch (e) {
        failedIds.add(entityId);
        errors.add('$entityId: payload antrean rusak');
        if (queueId.isNotEmpty) {
          await _localDb.syncQueueDao.quarantineRow(
            id: queueId,
            reason: 'Payload JSON antrean rusak.',
          );
        }
      }
    }

    if (plantPayloads.isNotEmpty || scanPayloads.isNotEmpty) {
      try {
        final pushRes = await _withRetry(
          () => _syncApiSource!.pushBatch(
            plants: plantPayloads,
            scans: scanPayloads,
          ),
        );

        for (final item in pushRes.plants) {
          final op = queueOps['plant:${item.id}'] ?? 'upsert';
          if (item.isSuccess) {
            if ((item.status == 'conflict_server_wins' ||
                    item.status == 'conflict_server_deleted') &&
                item.record != null) {
              conflictCount++;
              await _localDb.applyPulledPlant(item.record!, userId);
            } else if (op == 'upsert') {
              await _localDb.markPlantAsSynced(item.id, userId);
            }
            await _localDb.syncQueueDao.remove(
              entityType: 'plant',
              entityId: item.id,
              operation: op,
              userId: userId,
            );
            syncedIds.add(item.id);
          } else {
            failedIds.add(item.id);
            final msg = item.message ?? 'Sinkronisasi tanaman gagal (${item.code})';
            errors.add('${item.id}: $msg');
            await _localDb.syncQueueDao.recordFailure(
              entityType: 'plant',
              entityId: item.id,
              operation: op,
              error: msg,
            );
          }
        }

        for (final item in pushRes.scans) {
          final op = queueOps['scan:${item.id}'] ?? 'upsert';
          if (item.isSuccess) {
            if ((item.status == 'conflict_server_wins' ||
                    item.status == 'conflict_server_deleted') &&
                item.record != null) {
              conflictCount++;
              await _localDb.applyPulledScan(item.record!, userId);
            } else if (op == 'upsert') {
              final cloudUrl = item.record?['cloud_image_url'] as String?;
              await _localDb.markAsSynced(item.id, cloudUrl);
            }
            await _localDb.syncQueueDao.remove(
              entityType: 'scan',
              entityId: item.id,
              operation: op,
              userId: userId,
            );
            syncedIds.add(item.id);
          } else {
            failedIds.add(item.id);
            final msg = item.message ?? 'Sinkronisasi scan gagal (${item.code})';
            errors.add('${item.id}: $msg');
            await _localDb.syncQueueDao.recordFailure(
              entityType: 'scan',
              entityId: item.id,
              operation: op,
              error: msg,
            );
          }
        }
      } catch (error) {
        final msg = _sanitizeError(error);
        for (final item in plantPayloads) {
          final id = (item['id_tanaman'] ?? item['id'] ?? '') as String;
          if (id.isNotEmpty) {
            failedIds.add(id);
            await _localDb.syncQueueDao.recordFailure(
              entityType: 'plant',
              entityId: id,
              operation: queueOps['plant:$id'] ?? 'upsert',
              error: msg,
            );
          }
        }
        for (final item in scanPayloads) {
          final id = (item['id_riwayat'] ?? item['id'] ?? '') as String;
          if (id.isNotEmpty) {
            failedIds.add(id);
            await _localDb.syncQueueDao.recordFailure(
              entityType: 'scan',
              entityId: id,
              operation: queueOps['scan:$id'] ?? 'upsert',
              error: msg,
            );
          }
        }
        errors.add(msg);
      }
    }

    // 3. Pull Incremental Changes terlebih dahulu agar metadata cloud terbaru (termasuk cloud_image_url)
    // terekonsiliasi ke SQLite sebelum menentukan foto mana yang perlu diunggah.
    try {
      var cursors = await _localDb.getSyncCursors(userId);
      var plantCursor = cursors['plant'];
      var scanCursor = cursors['scan'];
      final startedFullScanPull = scanCursor == null || scanCursor.isEmpty;
      var guard = 0;
      var completedAllPages = false;
      debugPrint(
        '[ScanSync] pull start user=$userId '
        'plantCursor=$plantCursor scanCursor=$scanCursor',
      );

      while (guard < 50) {
        guard++;
        final pullRes = await _withRetry(
          () => _syncApiSource!.pullChanges(
            plantCursor: plantCursor,
            scanCursor: scanCursor,
          ),
        );
        debugPrint(
          '[ScanSync] pull page=$guard user=$userId '
          'plants=${pullRes.plants.length} scans=${pullRes.scans.length} '
          'hasMore=${pullRes.hasMore} nextScanCursor=${pullRes.nextScanCursor}',
        );

        for (final plant in pullRes.plants) {
          await _localDb.applyPulledPlant(plant, userId);
          pulledCount++;
        }
        for (final scan in pullRes.scans) {
          await _localDb.applyPulledScan(scan, userId);
          pulledCount++;
        }

        plantCursor = pullRes.nextPlantCursor;
        scanCursor = pullRes.nextScanCursor;
        await _localDb.saveSyncCursors(
          userId,
          plantCursor: plantCursor,
          scanCursor: scanCursor,
        );

        if (!pullRes.hasMore) {
          completedAllPages = true;
          break;
        }
      }
      if (completedAllPages && startedFullScanPull) {
        await _localDb.markScanResyncCompleted(userId);
      }
    } catch (error) {
      debugPrint('[ScanSync] pull error user=$userId error=$error');
      errors.add('Pull gagal: ${_sanitizeError(error)}');
    }

    // 4. Photo Sync: unggah foto hanya setelah metadata server direkonsiliasi
    // dan foto benar-benar belum tersinkronisasi, atau pulihkan pending confirm di app_meta.
    if (_apiSource != null) {
      final scansForUser = await _localDb.getScansByUser(userId);
      for (final scan in scansForUser) {
        final needsPhotoSync =
            scan.isSynced && !isPhotoAlreadySynced(scan.cloudImageUrl);
        if (!needsPhotoSync) continue;

        final hasPendingConfirm = _signedCloudinaryUploader != null &&
            (await _localDb.getPendingCloudinaryConfirm(userId, scan.id)) != null;
        final hasLocalFile =
            scan.localImagePath.isNotEmpty && await File(scan.localImagePath).exists();
        if (!hasPendingConfirm && !hasLocalFile) continue;

        try {
          if (_signedCloudinaryUploader != null) {
            final uploaded = await _syncSignedCloudinaryPhoto(
              userId,
              scan.id,
              scan.localImagePath,
            );
            if (uploaded) {
              photoUploadedCount++;
            } else {
              photoPendingCount++;
            }
          } else {
            final cloudUrl = await _withRetry(
              () => _apiSource.uploadScanImage(scan.id, scan.localImagePath),
            );
            if (cloudUrl != null && cloudUrl.isNotEmpty) {
              await _localDb.markAsSynced(scan.id, cloudUrl);
              photoUploadedCount++;
            } else {
              photoPendingCount++;
            }
          }
        } catch (error) {
          photoPendingCount++;
          final msg = _sanitizeError(error);
          failedIds.add('${scan.id}:photo');
          errors.add('${scan.id}:photo: $msg');
        }
      }
    }

    // 4b. Plant Photo Sync: unggah foto tanaman lokal ke Cloudinary via endpoint khusus tanaman.
    final plantPhotoApi = _plantApiSource;
    if (plantPhotoApi is PlantPhotoApiSource) {
      final uploader = plantPhotoApi as PlantPhotoApiSource;
      final syncedPlants = await _localDb.getSyncedPlantsForUser(userId);
      for (final plantRow in syncedPlants) {
        final plantId = plantRow['id'] as String? ?? '';
        final imagePath = (plantRow['image_path'] as String? ?? '').trim();
        if (plantId.isEmpty || imagePath.isEmpty) continue;
        if (imagePath.startsWith('http://') || imagePath.startsWith('https://')) {
          continue;
        }
        if (!await File(imagePath).exists()) continue;

        try {
          final cloudUrl = await _withRetry(
            () => uploader.uploadPlantPhoto(plantId, imagePath),
          );
          if (cloudUrl != null && cloudUrl.isNotEmpty) {
            await _localDb.updatePlantImagePath(plantId, userId, cloudUrl);
            photoUploadedCount++;
          }
        } catch (error) {
          photoPendingCount++;
          final msg = _sanitizeError(error);
          failedIds.add('$plantId:plant_photo');
          errors.add('$plantId:plant_photo: $msg');
        }
      }
    }

    final quarantinedRows = await _localDb.getQuarantinedQueue();
    final quarantinedCount = quarantinedRows.length;
    final syncedAt = DateTime.now().toUtc();

    await _localDb.saveSyncSummary(userId, {
      'pushed_count': syncedIds.length,
      'pulled_count': pulledCount,
      'failed_count': failedIds.length,
      'conflict_count': conflictCount,
      'photo_uploaded_count': photoUploadedCount,
      'photo_pending_count': photoPendingCount,
      'quarantined_count': quarantinedCount,
      'last_synced_at': syncedAt.toIso8601String(),
      'last_error': errors.isEmpty ? null : errors.first,
    });

    return SyncBatchResult(
      syncedIds: syncedIds,
      failedIds: failedIds,
      errors: errors,
      pulledCount: pulledCount,
      conflictCount: conflictCount,
      photoUploadedCount: photoUploadedCount,
      photoPendingCount: photoPendingCount,
      quarantinedCount: quarantinedCount,
      syncedAt: syncedAt,
    );
  }

  Future<bool> _syncSignedCloudinaryPhoto(
    String userId,
    String scanId,
    String localImagePath,
  ) async {
    final pendingMap = await _localDb.getPendingCloudinaryConfirm(userId, scanId);
    if (pendingMap != null) {
      try {
        final pendingResult = CloudinaryUploadResult.fromJson(pendingMap);
        final confirmRes = await _withRetry(
          () => _apiSource!.confirmImageUpload(scanId, pendingResult),
        );
        await _localDb.markAsSynced(scanId, confirmRes.cloudImageUrl);
        await _localDb.clearPendingCloudinaryConfirm(userId, scanId);
        return true;
      } on ServerException catch (e) {
        // Jika signature/otorisasi kedaluwarsa atau ditolak server (422):
        // - Jika file lokal masih ada, bersihkan pending confirm dan minta signature & upload baru.
        // - Jika file lokal sudah hilang, pertahankan pending confirm di app_meta untuk audit/recovery.
        if (e.statusCode == 422) {
          final localExists =
              localImagePath.isNotEmpty && await File(localImagePath).exists();
          if (!localExists) {
            throw StateError(
              'Confirm Cloudinary tertunda kedaluwarsa (422) dan foto lokal tidak tersedia; metadata dipertahankan untuk audit.',
            );
          }
          await _localDb.clearPendingCloudinaryConfirm(userId, scanId);
        } else {
          rethrow;
        }
      }
    }

    if (localImagePath.isEmpty || !await File(localImagePath).exists()) {
      return false;
    }

    var signature = await _withRetry(
      () => _apiSource!.requestImageUploadSignature(scanId),
    );
    if (signature.isExpired()) {
      signature = await _withRetry(
        () => _apiSource!.requestImageUploadSignature(scanId),
      );
    }

    final uploadResult = await _withRetry(
      () => _signedCloudinaryUploader!.uploadSignedScanImage(
        localPath: localImagePath,
        signature: signature,
      ),
    );

    // Simpan hasil upload sebelum konfirmasi agar retry tidak perlu mengunggah ulang jika confirm gagal.
    await _localDb.savePendingCloudinaryConfirm(
      userId,
      scanId,
      uploadResult.toConfirmJson(),
    );

    final confirmRes = await _withRetry(
      () => _apiSource!.confirmImageUpload(scanId, uploadResult),
    );
    await _localDb.markAsSynced(scanId, confirmRes.cloudImageUrl);
    await _localDb.clearPendingCloudinaryConfirm(userId, scanId);
    return true;
  }

  Future<T> _withRetry<T>(Future<T> Function() action) async {
    var attempt = 0;
    while (true) {
      try {
        return await action();
      } catch (error) {
        attempt++;
        if (attempt > maxRetries || !_isRetryable(error)) {
          rethrow;
        }
        final delayMs = initialBackoff.inMilliseconds * (1 << (attempt - 1));
        final cappedMs = delayMs > maxBackoff.inMilliseconds
            ? maxBackoff.inMilliseconds
            : delayMs;
        await Future<void>.delayed(Duration(milliseconds: cappedMs));
      }
    }
  }

  bool _isRetryable(Object error) {
    if (error is NetworkException) return true;
    if (error is ServerException) {
      final code = error.statusCode ?? 0;
      return code == 429 || code >= 500;
    }
    return false;
  }

  String _sanitizeError(Object error) {
    if (error is ServerException) {
      return 'Server error (${error.statusCode ?? 500}): ${error.message}';
    }
    if (error is NetworkException) {
      return 'Koneksi jaringan gagal: ${error.message}';
    }
    return error.toString().replaceAll(RegExp(r'Bearer\s+\S+'), 'Bearer ***');
  }

  Future<SyncBatchResult> _failUnconfiguredBackendSync(String userId) async {
    final pendingScans = await _localDb.getUnsyncedScans(userId);
    if (pendingScans.isEmpty) {
      return const SyncBatchResult(syncedIds: [], failedIds: []);
    }
    return SyncBatchResult.failed(
      pendingScans.map((scan) => scan.id).toList(),
      StateError(
        'Server backend PHP belum dikonfigurasi (API_BASE_URL kosong). '
        'Jalankan aplikasi dengan --dart-define=API_BASE_URL=... untuk '
        'melakukan sinkronisasi dan signed upload Cloudinary.',
      ),
    );
  }

  Future<SyncBatchResult> _runLegacySyncPendingRecords(String userId) async {
    final cloudinarySource = _cloudinarySource;
    final firestoreSource = _firestoreSource ?? FirestoreScanSource();
    final pendingScans = await _localDb.getUnsyncedScans(userId);
    final syncedIds = <String>[];
    final failedIds = <String>[];
    final errors = <String>[];

    for (final scan in pendingScans) {
      try {
        var cloudImageUrl = scan.cloudImageUrl;
        if (scan.localImagePath.isNotEmpty &&
            (cloudImageUrl == null || cloudImageUrl.isEmpty)) {
          if (cloudinarySource == null) {
            throw StateError(
              'Signed Cloudinary upload membutuhkan backend PHP yang terkonfigurasi.',
            );
          }
          final uploadResult = await cloudinarySource.uploadScanImage(
            userId: scan.userId,
            localPath: scan.localImagePath,
          );
          cloudImageUrl = uploadResult['secure_url'];
          if (cloudImageUrl == null || cloudImageUrl.isEmpty) {
            throw StateError('Cloudinary tidak mengembalikan URL gambar.');
          }
        }

        final updatedRecord = scan.copyWith(
          cloudImageUrl: cloudImageUrl,
          isSynced: true,
        );
        await firestoreSource.saveScanRecord(updatedRecord);

        if (_apiSource != null) {
          try {
            await _apiSource.saveScan(updatedRecord);
          } catch (error) {
            debugPrint(
              'Sinkronisasi API tambahan gagal untuk ${scan.id}: $error',
            );
          }
        }

        final updatedCount = await _localDb.markAsSynced(
          scan.id,
          cloudImageUrl,
        );
        if (updatedCount != 1) {
          throw StateError(
            'Status lokal scan ${scan.id} tidak dapat diperbarui.',
          );
        }
        syncedIds.add(scan.id);
      } catch (error, stackTrace) {
        debugPrint('Sinkronisasi scan ${scan.id} gagal: $error\n$stackTrace');
        failedIds.add(scan.id);
        errors.add('${scan.id}: $error');
        try {
          await _localDb.syncQueueDao.recordFailure(
            entityType: 'scan',
            entityId: scan.id,
            operation: 'upsert',
            error: error.toString(),
          );
        } catch (queueError, queueStackTrace) {
          debugPrint(
            'Gagal mencatat retry scan ${scan.id}: '
            '$queueError\n$queueStackTrace',
          );
        }
      }
    }

    return SyncBatchResult(
      syncedIds: syncedIds,
      failedIds: failedIds,
      errors: errors,
    );
  }
}
