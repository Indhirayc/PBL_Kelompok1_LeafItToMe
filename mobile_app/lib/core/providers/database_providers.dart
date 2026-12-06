import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/datasources/local/app_database.dart';
import '../../data/datasources/remote/plant_api_source.dart';
import '../../data/datasources/remote/scan_api_source.dart';
import '../../data/datasources/remote/sync_api_source.dart';
import '../../data/repositories/plant_repository.dart';
import '../../data/repositories/scan_repository.dart';
import '../../data/repositories/user_repository.dart';
import '../utils/signed_photo_url_cache.dart';
import 'auth_providers.dart';
import 'network_providers.dart';

export 'auth_providers.dart';

// Provider untuk AppDatabase instance
final databaseProvider = Provider<AppDatabase>((ref) {
  return AppDatabase.instance;
});

// Provider untuk PlantApiSource & ScanApiSource (Stage 3B)
final plantApiSourceProvider = Provider<PlantApiSource>((ref) {
  return PlantApiSourceImpl(
    ref.watch(dioProvider),
    apiConfig: ref.watch(apiConfigProvider),
    sessionStorage: ref.watch(authSessionStorageProvider),
  );
});

final scanApiSourceProvider = Provider<ScanApiSource>((ref) {
  return ScanApiSourceImpl(
    ref.watch(dioProvider),
    apiConfig: ref.watch(apiConfigProvider),
    sessionStorage: ref.watch(authSessionStorageProvider),
  );
});

final syncApiSourceProvider = Provider<SyncApiSource>((ref) {
  return SyncApiSourceImpl(
    ref.watch(dioProvider),
    apiConfig: ref.watch(apiConfigProvider),
    sessionStorage: ref.watch(authSessionStorageProvider),
  );
});

// Provider untuk PlantRepository
final plantRepositoryProvider = Provider<PlantRepository>((ref) {
  return PlantRepository();
});

// Provider untuk ScanRepository
final scanRepositoryProvider = Provider<ScanRepository>((ref) {
  return ScanRepository();
});

// Cache in-memory untuk signed photo URL private Cloudinary (dibersihkan saat ganti akun / logout).
final signedPhotoUrlCacheProvider = Provider<SignedPhotoUrlCache>((ref) {
  final cache = SignedPhotoUrlCache.instance;
  UserRepository.addSessionClearedListener(cache.clearAll);
  ref.onDispose(() {
    UserRepository.removeSessionClearedListener(cache.clearAll);
  });
  ref.listen<String>(currentUserIdProvider, (previous, next) {
    if (previous != null && previous != next) {
      cache.clearUser(previous);
      cache.clearAll();
    }
  });
  return cache;
});
