import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/datasources/remote/cloudinary_source.dart';
import '../../data/datasources/remote/firestore_scan_source.dart';
import '../../features/history/data/history_data.dart';
import '../providers/database_providers.dart';
import '../providers/network_providers.dart';
import 'sync_manager.dart';

final Provider<CloudinarySource> cloudinarySourceProvider =
    Provider<CloudinarySource>((ref) => CloudinarySource());

final Provider<FirestoreScanSource> firestoreScanSourceProvider =
    Provider<FirestoreScanSource>((ref) => FirestoreScanSource());

final Provider<SyncManager> syncManagerProvider = Provider<SyncManager>(
  (ref) {
    final apiConfig = ref.watch(apiConfigProvider);
    final usePhp = apiConfig.isConfigured;
    return SyncManager(
      cloudinarySource: null,
      signedCloudinaryUploader: usePhp
          ? ref.watch(cloudinarySourceProvider)
          : null,
      firestoreSource: null,
      apiSource: ref.watch(scanApiSourceProvider),
      syncApiSource: usePhp ? ref.watch(syncApiSourceProvider) : null,
      apiConfig: apiConfig,
    );
  },
);

/// Memicu sinkronisasi otomatis ketika user login atau koneksi internet kembali aktif.
final Provider<void> autoSyncCoordinatorProvider = Provider<void>((ref) {
  final userId = ref.watch(currentUserIdProvider);
  final apiConfig = ref.watch(apiConfigProvider);
  if (userId == 'user-local' ||
      (!apiConfig.isConfigured && Firebase.apps.isEmpty)) {
    return;
  }

  final syncManager = ref.watch(syncManagerProvider);
  final connectivity = ref.watch(connectivityProvider);

  Future<void> triggerIfOnline() async {
    try {
      final results = await connectivity.checkConnectivity();
      final isOnline = results.any((r) => r != ConnectivityResult.none);
      if (!isOnline) return;
      final result = await syncManager.syncPendingRecords(userId);
      if (result.syncedIds.isNotEmpty) {
        HistoryData.markScansSynced(userId: userId, scanIds: result.syncedIds);
      }
    } catch (e) {
      debugPrint('Auto-sync gagal untuk $userId: $e');
    }
  }

  unawaited(triggerIfOnline());

  final subscription = connectivity.onConnectivityChanged.listen((results) {
    if (results.any((r) => r != ConnectivityResult.none)) {
      unawaited(triggerIfOnline());
    }
  });
  ref.onDispose(subscription.cancel);
});
