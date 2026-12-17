import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/database_providers.dart';
import '../../../../core/sync/sync_providers.dart';
import '../../../../core/utils/disease_label_mapper.dart';
import '../../../../data/models/scan_record_model.dart';
import '../models/plant.dart';

class PlantNotifier extends AsyncNotifier<List<Plant>> {
  @override
  Future<List<Plant>> build() async {
    ref.watch(syncRevisionProvider);
    final userId = ref.watch(currentUserIdProvider);
    final repository = ref.watch(plantRepositoryProvider);
    await repository.claimLegacyPlants(userId);
    return repository.getAll(userId: userId);
  }

  Future<void> addPlant(Plant plant) async {
    final current = state.value ?? await future;
    final userId = ref.read(currentUserIdProvider);
    final ownedPlant = plant.userId == userId
        ? plant
        : plant.copyWith(userId: userId);
    await ref.read(plantRepositoryProvider).create(ownedPlant);
    state = AsyncData([...current, ownedPlant]);
    _triggerPlantSyncIfNeeded(ownedPlant);
  }

  Future<String> nextPlantId() {
    return ref.read(plantRepositoryProvider).nextPlantId();
  }

  Future<void> deletePlant(String plantId) async {
    final current = state.value ?? await future;
    final userId = ref.read(currentUserIdProvider);
    final deleted = await ref
        .read(plantRepositoryProvider)
        .softDelete(plantId, userId: userId);
    if (deleted == 0) {
      throw StateError(
        'Tanaman $plantId tidak ditemukan di penyimpanan lokal.',
      );
    }
    state = AsyncData(current.where((plant) => plant.id != plantId).toList());
  }

  Future<void> updatePlant(Plant updatedPlant) async {
    final current = state.value ?? await future;
    final userId = ref.read(currentUserIdProvider);
    final ownedPlant = updatedPlant.userId == userId
        ? updatedPlant
        : updatedPlant.copyWith(userId: userId);
    final updated = await ref.read(plantRepositoryProvider).update(ownedPlant);
    if (updated == 0) {
      throw StateError(
        'Tanaman ${ownedPlant.id} tidak ditemukan di penyimpanan akun ini.',
      );
    }
    state = AsyncData([
      for (final plant in current)
        if (plant.id == ownedPlant.id) ownedPlant else plant,
    ]);
    _triggerPlantSyncIfNeeded(ownedPlant);
  }

  void _triggerPlantSyncIfNeeded(Plant plant) {
    final imagePath = plant.imagePath?.trim() ?? '';
    if (imagePath.isEmpty ||
        imagePath.startsWith('http://') ||
        imagePath.startsWith('https://')) {
      return;
    }
    if (!File(imagePath).existsSync()) return;
    final syncManager = ref.read(syncManagerProvider);
    if (!syncManager.usesPhpSync) return;
    unawaited(
      syncManager.syncPendingRecords(plant.userId).then((res) {
        if (res.photoUploadedCount > 0 || res.syncedIds.isNotEmpty) {
          ref.read(syncRevisionProvider.notifier).bump();
        }
      }).catchError((_) {}),
    );
  }

  Future<void> refreshPlants() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final userId = ref.read(currentUserIdProvider);
      final repository = ref.read(plantRepositoryProvider);
      await repository.claimLegacyPlants(userId);
      return repository.getAll(userId: userId);
    });
  }
}

final AsyncNotifierProvider<PlantNotifier, List<Plant>> plantProvider =
    AsyncNotifierProvider<PlantNotifier, List<Plant>>(PlantNotifier.new);

final plantByIdProvider = Provider.family<Plant?, String>((ref, plantId) {
  final plants = ref.watch(plantProvider).value;
  if (plants == null) {
    return null;
  }

  for (final plant in plants) {
    if (plant.id == plantId) {
      return plant;
    }
  }

  return null;
});

final plantScanHistoryProvider =
    FutureProvider.family<List<ScanRecordModel>, String>((ref, plantId) {
      final userId = ref.watch(currentUserIdProvider);
      return ref
          .read(scanRepositoryProvider)
          .getScansByPlantId(plantId, userId);
    });

class PlantActivityStats {
  const PlantActivityStats({
    required this.totalPlants,
    required this.healthyCount,
    required this.attentionCount,
  });

  final int totalPlants;
  final int healthyCount;
  final int attentionCount;

  static const empty = PlantActivityStats(
    totalPlants: 0,
    healthyCount: 0,
    attentionCount: 0,
  );
}

/// Sumber tunggal statistik aktivitas tanaman untuk Dashboard, Tanamanku, dan Profil.
/// - Total Tanaman: jumlah entitas tanaman unik milik user.
/// - Kondisi Sehat: jumlah tanaman dengan hasil pemeriksaan terbaru berstatus sehat.
/// - Perlu Perhatian: jumlah tanaman dengan hasil pemeriksaan terbaru perlu perhatian.
/// - Tanaman tanpa hasil pemeriksaan tetap dihitung di Total Tanaman, tetapi tidak
///   dimasukkan ke Kondisi Sehat maupun Perlu Perhatian.
final plantActivityStatsProvider = FutureProvider<PlantActivityStats>((
  ref,
) async {
  final userId = ref.watch(currentUserIdProvider);
  final plants = await ref.watch(plantProvider.future);

  var dbAvailable = true;
  List<ScanRecordModel> activeScans = const [];
  try {
    activeScans = await ref
        .read(databaseProvider)
        .getActiveScansForStats(userId);
  } catch (_) {
    dbAvailable = false;
  }

  final latestScanByPlant = <String, ScanRecordModel>{};
  for (final scan in activeScans) {
    final plantId = scan.plantId;
    if (plantId != null &&
        plantId.isNotEmpty &&
        !latestScanByPlant.containsKey(plantId)) {
      latestScanByPlant[plantId] = scan;
    }
  }

  var healthyCount = 0;
  var attentionCount = 0;
  for (final plant in plants) {
    final latestScan = latestScanByPlant[plant.id];
    if (latestScan != null) {
      if (DiseaseLabelMapper.isHealthy(latestScan.diseaseName)) {
        healthyCount++;
      } else {
        attentionCount++;
      }
      continue;
    }

    if (!dbAvailable) {
      final hasInspection =
          plant.lastInspectionDate.trim().isNotEmpty &&
          !plant.lastInspectionDate.toLowerCase().contains(
            'belum ada pemeriksaan',
          );
      if (hasInspection) {
        if (DiseaseLabelMapper.isHealthy(plant.status)) {
          healthyCount++;
        } else {
          attentionCount++;
        }
      }
    }
  }

  return PlantActivityStats(
    totalPlants: plants.length,
    healthyCount: healthyCount,
    attentionCount: attentionCount,
  );
});
