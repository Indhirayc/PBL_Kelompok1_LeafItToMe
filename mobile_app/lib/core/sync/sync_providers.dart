import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/datasources/remote/cloudinary_source.dart';
import '../../data/datasources/remote/firestore_scan_source.dart';
import '../../data/repositories/scan_repository.dart';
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
      plantApiSource: ref.watch(plantApiSourceProvider),
      syncApiSource: usePhp ? ref.watch(syncApiSourceProvider) : null,
      apiConfig: apiConfig,
    );
  },
);

final Provider<ScanRepository> scanRepositoryProvider = Provider<ScanRepository>(
  (ref) {
    return ScanRepository(
      localDb: ref.watch(databaseProvider),
      syncManager: ref.watch(syncManagerProvider),
    );
  },
);

class SyncRevisionNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final NotifierProvider<SyncRevisionNotifier, int> syncRevisionProvider =
    NotifierProvider<SyncRevisionNotifier, int>(SyncRevisionNotifier.new);

/// Memicu sinkronisasi otomatis ketika user login atau koneksi internet kembali aktif.
final Provider<void> autoSyncCoordinatorProvider = Provider<void>((ref) {
  ref.listen<String>(currentUserIdProvider, (previous, next) {
    if (previous != null && previous != 'user-local' && next == 'user-local') {
      unawaited(ref.read(databaseProvider).resetScanCursorIfResyncNeeded(previous));
    }
  });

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
      if (!HistoryData.hasCloudSynced(userId)) {
        await ref.read(databaseProvider).resetScanCursorIfResyncNeeded(userId);
      }
      final result = await syncManager.syncPendingRecords(userId);
      final pullFailed = result.errors.any((e) => e.startsWith('Pull gagal:'));
      debugPrint(
        '[ScanSync] autoSync user=$userId pulled=${result.pulledCount} '
        'pushed=${result.syncedIds.length} pullFailed=$pullFailed',
      );
      if (!pullFailed) {
        HistoryData.markCloudSynced(userId);
      }
      if (result.syncedIds.isNotEmpty) {
        HistoryData.markScansSynced(userId: userId, scanIds: result.syncedIds);
      }
      if (result.pulledCount > 0 ||
          result.syncedIds.isNotEmpty ||
          result.conflictCount > 0) {
        await HistoryData.loadPersistedRecords(
          userId: userId,
          scanRepository: ref.read(scanRepositoryProvider),
          plantRepository: ref.read(plantRepositoryProvider),
        );
        ref.read(syncRevisionProvider.notifier).bump();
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
