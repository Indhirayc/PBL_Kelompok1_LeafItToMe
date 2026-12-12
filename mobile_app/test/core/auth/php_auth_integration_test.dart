import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/auth/auth_session_storage.dart';
import 'package:mobile_app/core/errors/exceptions.dart';
import 'package:mobile_app/core/network/api_config.dart';
import 'package:mobile_app/data/datasources/remote/auth_api_source.dart';
import 'package:mobile_app/data/models/user_model.dart';
import 'package:mobile_app/data/repositories/user_repository.dart';

class _InMemorySecureStore implements SecureKeyValueStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

class _FakeAuthApiSource implements AuthApiSource {
  bool offline = false;
  bool revoked = false;
  bool logoutCalled = false;
  UserModel storedUser = UserModel(
    uid: 'usr_001',
    namaLengkap: 'Petani Indhira',
    email: 'indhira@example.com',
    noTelepon: '08123',
    createdAt: DateTime.utc(2026, 12, 1),
    updatedAt: DateTime.utc(2026, 12, 1),
  );
  DateTime tokenExpiry = DateTime.now().toUtc().add(const Duration(days: 7));

  @override
  Future<AuthApiResult> register({
    required String nama,
    required String email,
    required String password,
  }) async {
    if (offline) throw const NetworkException('Offline');
    storedUser = UserModel(
      uid: 'usr_reg_1',
      namaLengkap: nama,
      email: email,
      createdAt: DateTime.now().toUtc(),
      updatedAt: DateTime.now().toUtc(),
    );
    return AuthApiResult(
      user: storedUser,
      accessToken: 'a' * 64,
      expiresAt: tokenExpiry,
    );
  }

  @override
  Future<AuthApiResult> login({
    required String email,
    required String password,
  }) async {
    if (offline) throw const NetworkException('Offline');
    return AuthApiResult(
      user: storedUser,
      accessToken: 'b' * 64,
      expiresAt: tokenExpiry,
    );
  }

  @override
  Future<void> logout(String accessToken) async {
    logoutCalled = true;
    if (offline) throw const NetworkException('Offline');
    revoked = true;
  }

  @override
  Future<UserModel> me(String accessToken) async {
    if (offline) throw const NetworkException('Offline');
    if (revoked) throw const ServerException('Revoked', statusCode: 401);
    return storedUser;
  }

  @override
  Future<UserModel> getProfile(String accessToken) async {
    if (offline) throw const NetworkException('Offline');
    if (revoked) throw const ServerException('Revoked', statusCode: 401);
    return storedUser;
  }

  @override
  Future<UserModel> updateProfile(
    String accessToken, {
    required String nama,
    required String email,
    String? noTelepon,
    String? fotoProfil,
  }) async {
    if (offline) throw const NetworkException('Offline');
    if (revoked) throw const ServerException('Revoked', statusCode: 401);
    storedUser = storedUser.copyWith(
      namaLengkap: nama,
      email: email,
      noTelepon: noTelepon,
      fotoProfil: fotoProfil,
      updatedAt: DateTime.now().toUtc(),
    );
    return storedUser;
  }

  @override
  Future<void> changePassword(
    String accessToken, {
    required String currentPassword,
    required String newPassword,
  }) async {
    if (offline) throw const NetworkException('Offline');
    if (revoked) throw const ServerException('Revoked', statusCode: 401);
  }
}

void main() {
  test('register dan login menyimpan token secara aman tanpa password plaintext', () async {
    final store = _InMemorySecureStore();
    final storage = AuthSessionStorage(store: store);
    final api = _FakeAuthApiSource();
    final repo = UserRepository(
      authApiSource: api,
      sessionStorage: storage,
      apiConfig: const ApiConfig(baseUrl: 'http://127.0.0.1:8000/api'),
    );

    final registered = await repo.register(
      'baru@example.com',
      'Rahasia123',
      'Petani Baru',
    );
    expect(registered.uid, 'usr_reg_1');
    expect(store.values['leafittome_access_token'], 'a' * 64);
    expect(store.values.values.join(' '), isNot(contains('Rahasia123')));

    await repo.login('indhira@example.com', 'Rahasia123');
    expect(store.values['leafittome_access_token'], 'b' * 64);
    expect(repo.currentUserId, 'usr_reg_1');
  });

  test('restoreSession mendukung offline_authenticated dan menolak token expired/revoked', () async {
    final store = _InMemorySecureStore();
    final storage = AuthSessionStorage(store: store);
    final api = _FakeAuthApiSource();
    final repo = UserRepository(
      authApiSource: api,
      sessionStorage: storage,
      apiConfig: const ApiConfig(baseUrl: 'http://127.0.0.1:8000/api'),
    );

    await repo.login('indhira@example.com', 'Rahasia123');

    // Simulasi offline: sesi masih dalam masa berlaku -> offlineAuthenticated
    api.offline = true;
    final offlineStatus = await repo.restoreSession();
    expect(offlineStatus, AuthSessionStatus.offlineAuthenticated);
    expect(repo.currentUserId, 'usr_001');

    // Profil tetap terbaca dari cached session saat offline
    final offlineProfile = await repo.getCurrentUserProfile();
    expect(offlineProfile?.email, 'indhira@example.com');

    // Kembali online dan update profil
    api.offline = false;
    expect(await repo.restoreSession(), AuthSessionStatus.authenticated);
    await repo.updateUserProfile(namaLengkap: 'Indhira Updated');
    expect((await repo.getCurrentUserProfile())?.namaLengkap, 'Indhira Updated');

    // Token dicabut di server (401) -> harus unauthenticated & bersihkan storage
    api.revoked = true;
    expect(await repo.restoreSession(), AuthSessionStatus.unauthenticated);
    expect(store.values, isEmpty);
    expect(repo.currentUserId, isNull);
  });

  test('token expired tidak dianggap valid saat offline maupun online', () async {
    final store = _InMemorySecureStore();
    final storage = AuthSessionStorage(store: store);
    final api = _FakeAuthApiSource()
      ..tokenExpiry = DateTime.now().toUtc().subtract(const Duration(minutes: 1));
    final repo = UserRepository(
      authApiSource: api,
      sessionStorage: storage,
      apiConfig: const ApiConfig(baseUrl: 'http://127.0.0.1:8000/api'),
    );

    await repo.login('indhira@example.com', 'Rahasia123');
    api.offline = true;

    expect(await repo.restoreSession(), AuthSessionStatus.unauthenticated);
    expect(store.values, isEmpty);
  });

  test('logout memanggil server dan membersihkan secure storage', () async {
    final store = _InMemorySecureStore();
    final storage = AuthSessionStorage(store: store);
    final api = _FakeAuthApiSource();
    final repo = UserRepository(
      authApiSource: api,
      sessionStorage: storage,
      apiConfig: const ApiConfig(baseUrl: 'http://127.0.0.1:8000/api'),
    );

    await repo.login('indhira@example.com', 'Rahasia123');
    await repo.logout();

    expect(api.logoutCalled, isTrue);
    expect(store.values, isEmpty);
    expect(repo.currentUserId, isNull);
  });
}
