import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/auth/auth_session_storage.dart';
import 'package:mobile_app/core/network/api_client.dart';
import 'package:mobile_app/core/network/api_config.dart';
import 'package:mobile_app/data/datasources/remote/auth_api_source.dart';
import 'package:mobile_app/data/repositories/user_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final liveBaseUrl =
      const String.fromEnvironment('LEAFITTOME_LIVE_API_URL').isNotEmpty
      ? const String.fromEnvironment('LEAFITTOME_LIVE_API_URL')
      : (Platform.environment['LEAFITTOME_LIVE_API_URL'] ?? '');

  test('Flutter E2E Auth & Profile against Live PHP + MySQL backend', () async {
    if (liveBaseUrl.trim().isEmpty) {
      // Only runs against live PHP + MySQL server when LEAFITTOME_LIVE_API_URL is provided.
      return;
    }

    // Allow real HTTP connections in flutter test for live E2E verification.
    HttpOverrides.global = null;
    FlutterSecureStorage.setMockInitialValues({});

    final secureStore = FlutterSecureKeyValueStore();
    final sessionStorage = AuthSessionStorage(store: secureStore);
    final apiConfig = ApiConfig(baseUrl: liveBaseUrl);
    final authApi = AuthApiSourceImpl(
      createApiClient(config: apiConfig),
      apiConfig: apiConfig,
    );
    final repo = UserRepository(
      authApiSource: authApi,
      sessionStorage: sessionStorage,
      apiConfig: apiConfig,
    );

    final uniqueSuffix = DateTime.now().microsecondsSinceEpoch;
    final email = 'flutter.e2e.$uniqueSuffix@example.com';
    const password = 'Password123!';

    // 1. Register dari Flutter & verifikasi token tersimpan di flutter_secure_storage
    final registered = await repo.register(
      email,
      password,
      'Flutter E2E User',
    );
    expect(registered.email, email);
    expect(repo.currentUserId, registered.uid);

    final savedSession = await sessionStorage.readSession();
    expect(savedSession, isNotNull);
    expect(savedSession!.accessToken.length, 64);

    // 2. Pengambilan profil dari backend MySQL nyata
    final fetchedProfile = await repo.getCurrentUserProfile();
    expect(fetchedProfile, isNotNull);
    expect(fetchedProfile!.uid, registered.uid);
    expect(fetchedProfile.namaLengkap, 'Flutter E2E User');

    // 3. Update profil ke backend MySQL nyata
    await repo.updateUserProfile(
      namaLengkap: 'Flutter E2E Updated',
      email: email,
      noTelepon: '081299998888',
    );

    final refetchedAfterUpdate = await repo.getCurrentUserProfile();
    expect(refetchedAfterUpdate, isNotNull);
    expect(refetchedAfterUpdate!.namaLengkap, 'Flutter E2E Updated');
    expect(refetchedAfterUpdate.noTelepon, '081299998888');

    // 4. Logout & verifikasi token dibersihkan dari flutter_secure_storage
    await repo.logout();
    expect(repo.currentUserId, isNull);
    expect(await sessionStorage.readSession(), isNull);

    // 5. Login kembali dari Flutter
    await repo.login(email, password);
    expect(repo.currentUserId, registered.uid);
    final activeSession = await sessionStorage.readSession();
    expect(activeSession, isNotNull);
    expect(activeSession!.user.namaLengkap, 'Flutter E2E Updated');

    // 6. Membuka aplikasi tanpa internet menggunakan cached session -> offlineAuthenticated
    const offlineConfig = ApiConfig(baseUrl: 'http://127.0.0.1:59999/api');
    final offlineRepo = UserRepository(
      authApiSource: AuthApiSourceImpl(
        createApiClient(config: offlineConfig),
        apiConfig: offlineConfig,
      ),
      sessionStorage: sessionStorage,
      apiConfig: offlineConfig,
    );
    final offlineRestore = await offlineRepo.restoreSession();
    expect(offlineRestore, AuthSessionStatus.offlineAuthenticated);
    expect(offlineRepo.currentUserId, registered.uid);
    final offlineCachedProfile = await offlineRepo.getCurrentUserProfile();
    expect(offlineCachedProfile?.namaLengkap, 'Flutter E2E Updated');

    // 7. Token expired saat offline -> unauthenticated & sesi dibersihkan
    await sessionStorage.saveSession(
      user: activeSession.user,
      accessToken: activeSession.accessToken,
      expiresAt: DateTime.now().toUtc().subtract(const Duration(minutes: 5)),
      validatedAt: activeSession.lastValidatedAt,
    );
    final expiredOfflineRestore = await offlineRepo.restoreSession();
    expect(expiredOfflineRestore, AuthSessionStatus.unauthenticated);
    expect(offlineRepo.currentUserId, isNull);
    expect(await sessionStorage.readSession(), isNull);

    // 8. Token expired / invalid ketika internet tersedia -> unauthenticated & sesi dibersihkan
    await sessionStorage.saveSession(
      user: activeSession.user,
      accessToken: 'f' * 64, // invalid/expired token on live server
      expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
      validatedAt: DateTime.now().toUtc(),
    );
    final invalidOnlineRestore = await repo.restoreSession();
    expect(invalidOnlineRestore, AuthSessionStatus.unauthenticated);
    expect(repo.currentUserId, isNull);
    expect(await sessionStorage.readSession(), isNull);
  });
}
