import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/auth/auth_session_storage.dart';
import 'package:mobile_app/core/errors/exceptions.dart';
import 'package:mobile_app/core/network/api_config.dart';
import 'package:mobile_app/core/providers/auth_providers.dart';
import 'package:mobile_app/data/datasources/remote/auth_api_source.dart';
import 'package:mobile_app/data/models/user_model.dart';
import 'package:mobile_app/data/repositories/user_repository.dart';
import 'package:mobile_app/features/profile/presentation/pages/personal_information_page.dart';
import 'package:mobile_app/features/profile/presentation/pages/profile_page.dart';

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

class _FakeServerAuthApiSource
    implements AuthApiSource, ProfilePhotoApiSource {
  _FakeServerAuthApiSource({required this.serverUsers});

  final Map<String, UserModel> serverUsers;
  bool shouldFailUpload = false;
  int uploadCounter = 0;

  @override
  Future<AuthApiResult> login({
    required String email,
    required String password,
  }) async {
    final user = serverUsers[email]!;
    return AuthApiResult(
      user: user,
      accessToken: 'tok_${user.uid}'.padRight(64, 'a'),
      expiresAt: DateTime.now().toUtc().add(const Duration(days: 7)),
    );
  }

  @override
  Future<AuthApiResult> register({
    required String nama,
    required String email,
    required String password,
  }) async {
    throw UnimplementedError();
  }

  @override
  Future<void> logout(String accessToken) async {}

  @override
  Future<UserModel> me(String accessToken) async =>
      serverUsers.values.first;

  @override
  Future<UserModel> getProfile(String accessToken) async =>
      serverUsers.values.first;

  @override
  Future<UserModel> updateProfile(
    String accessToken, {
    required String nama,
    required String email,
    String? noTelepon,
    String? fotoProfil,
  }) async {
    final current = serverUsers[email] ?? serverUsers.values.first;
    final updated = UserModel(
      uid: current.uid,
      namaLengkap: nama,
      email: email,
      noTelepon: noTelepon ?? current.noTelepon,
      fotoProfil: fotoProfil ?? current.fotoProfil,
      createdAt: current.createdAt,
      updatedAt: DateTime.now().toUtc(),
    );
    serverUsers[email] = updated;
    return updated;
  }

  @override
  Future<UserModel> uploadProfilePhoto(String accessToken, File photoFile) async {
    if (shouldFailUpload) {
      throw const ServerException('Upload foto gagal.', statusCode: 502);
    }
    uploadCounter++;
    final current = serverUsers.values.first;
    final url =
        'https://res.cloudinary.com/demo/image/upload/v$uploadCounter/leafittome/profiles/${current.uid}/avatar_$uploadCounter.jpg';
    final updated = UserModel(
      uid: current.uid,
      namaLengkap: current.namaLengkap,
      email: current.email,
      noTelepon: current.noTelepon,
      fotoProfil: url,
      createdAt: current.createdAt,
      updatedAt: DateTime.now().toUtc(),
    );
    serverUsers[current.email] = updated;
    return updated;
  }

  @override
  Future<UserModel> deleteProfilePhoto(String accessToken) async {
    final current = serverUsers.values.first;
    final updated = UserModel(
      uid: current.uid,
      namaLengkap: current.namaLengkap,
      email: current.email,
      noTelepon: current.noTelepon,
      fotoProfil: '',
      createdAt: current.createdAt,
      updatedAt: DateTime.now().toUtc(),
    );
    serverUsers[current.email] = updated;
    return updated;
  }

  @override
  Future<void> changePassword(
    String accessToken, {
    required String currentPassword,
    required String newPassword,
  }) async {}
}

void main() {
  const testApiConfig = ApiConfig(baseUrl: 'https://api.example.test/api');

  testWidgets('ProfilePage menampilkan foto lokal PHP jika file tersedia dan reaktif saat berubah',
      (tester) async {
    final tempDir = Directory.systemTemp.createTempSync('leafittome_avatar_');
    addTearDown(() => tempDir.deleteSync(recursive: true));
    final localAvatar = File('${tempDir.path}/avatar.png');
    localAvatar.writeAsBytesSync(const [
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
      0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
      0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
      0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
      0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
      0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
      0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
      0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
      0x42, 0x60, 0x82,
    ]);

    final serverUsers = <String, UserModel>{
      'indhira@example.com': UserModel(
        uid: 'usr_1',
        namaLengkap: 'Indhira',
        email: 'indhira@example.com',
        fotoProfil: '',
        createdAt: DateTime.utc(2026, 12, 6),
        updatedAt: DateTime.utc(2026, 12, 6),
      ),
    };
    final api = _FakeServerAuthApiSource(serverUsers: serverUsers);
    final repo = UserRepository(
      authApiSource: api,
      sessionStorage: AuthSessionStorage(store: _InMemorySecureStore()),
      apiConfig: testApiConfig,
    );
    await repo.login('indhira@example.com', 'Password123');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [userRepositoryProvider.overrideWithValue(repo)],
        child: const MaterialApp(home: ProfilePage()),
      ),
    );
    await tester.pumpAndSettle();

    // Awalnya tanpa foto -> tidak ada Image dengan FileImage
    expect(
      find.byWidgetPredicate(
        (w) => w is Image && w.image is FileImage,
      ),
      findsNothing,
    );

    // Update foto profil ke file lokal (simulasi data lama yang masih ada di perangkat)
    await repo.updateUserProfile(
      namaLengkap: 'Indhira',
      email: 'indhira@example.com',
      fotoProfil: localAvatar.path,
    );
    await tester.pumpAndSettle();

    expect(
      find.byWidgetPredicate(
        (w) => w is Image && w.image is FileImage,
      ),
      findsOneWidget,
    );

    // Hapus foto -> langsung kembali ke avatar default tanpa logout/login
    await repo.deleteProfilePhoto();
    await tester.pumpAndSettle();

    expect(
      find.byWidgetPredicate(
        (w) => w is Image && w.image is FileImage,
      ),
      findsNothing,
    );
  });

  testWidgets('ProfilePage menampilkan avatar default jika path lokal hilang atau URL tidak valid',
      (tester) async {
    final serverUsers = <String, UserModel>{
      'missing@example.com': UserModel(
        uid: 'usr_2',
        namaLengkap: 'User Missing',
        email: 'missing@example.com',
        fotoProfil: '/data/user/0/com.example.mobile_app/cache/does_not_exist.jpg',
        createdAt: DateTime.utc(2026, 12, 6),
        updatedAt: DateTime.utc(2026, 12, 6),
      ),
    };
    final api = _FakeServerAuthApiSource(serverUsers: serverUsers);
    final repo = UserRepository(
      authApiSource: api,
      sessionStorage: AuthSessionStorage(store: _InMemorySecureStore()),
      apiConfig: testApiConfig,
    );
    await repo.login('missing@example.com', 'Password123');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [userRepositoryProvider.overrideWithValue(repo)],
        child: const MaterialApp(home: ProfilePage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('profileOverviewCard')), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) => w is Image && w.image is FileImage,
      ),
      findsNothing,
    );

    // URL dengan skema tidak valid -> juga aman jatuh ke default
    await repo.updateUserProfile(
      namaLengkap: 'User Missing',
      email: 'missing@example.com',
      fotoProfil: 'not-a-valid-url',
    );
    await tester.pumpAndSettle();

    expect(
      find.byWidgetPredicate(
        (w) => w is Image && w.image is NetworkImage,
      ),
      findsNothing,
    );
  });

  test('Upload foto profil bertahan setelah logout, login ulang, dan login di perangkat berbeda',
      () async {
    final tempDir = await Directory.systemTemp.createTemp('leafittome_upload_');
    addTearDown(() => tempDir.delete(recursive: true));
    final localAvatar = File('${tempDir.path}/avatar.jpg');
    await localAvatar.writeAsBytes(const [0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]);

    final serverUsers = <String, UserModel>{
      'chira@example.com': UserModel(
        uid: 'usr_chira',
        namaLengkap: 'Chira',
        email: 'chira@example.com',
        fotoProfil: '',
        createdAt: DateTime.utc(2026, 12, 6),
        updatedAt: DateTime.utc(2026, 12, 6),
      ),
    };
    final api = _FakeServerAuthApiSource(serverUsers: serverUsers);

    // Perangkat 1
    final device1Storage = AuthSessionStorage(store: _InMemorySecureStore());
    final repoDevice1 = UserRepository(
      authApiSource: api,
      sessionStorage: device1Storage,
      apiConfig: testApiConfig,
    );
    await repoDevice1.login('chira@example.com', 'Password123');

    // Upload berhasil -> URL persisten tersimpan
    final uploaded = await repoDevice1.uploadProfilePhoto(localAvatar);
    expect(uploaded.fotoProfil, startsWith('https://res.cloudinary.com/'));

    // Jika upload berikutnya gagal -> foto lama tetap dipertahankan
    api.shouldFailUpload = true;
    await expectLater(
      () => repoDevice1.uploadProfilePhoto(localAvatar),
      throwsA(isA<ServerException>()),
    );
    expect(repoDevice1.currentSession?.user.fotoProfil, uploaded.fotoProfil);

    // Logout & login kembali di perangkat 1
    await repoDevice1.logout();
    expect(repoDevice1.currentSession, isNull);
    await repoDevice1.login('chira@example.com', 'Password123');
    expect(repoDevice1.currentSession?.user.fotoProfil, uploaded.fotoProfil);

    // Login dengan akun yang sama di perangkat berbeda (storage baru kosong)
    final device2Storage = AuthSessionStorage(store: _InMemorySecureStore());
    final repoDevice2 = UserRepository(
      authApiSource: api,
      sessionStorage: device2Storage,
      apiConfig: testApiConfig,
    );
    await repoDevice2.login('chira@example.com', 'Password123');
    expect(repoDevice2.currentSession?.user.fotoProfil, uploaded.fotoProfil);

    // Hapus foto profil -> server & sesi kosong
    await repoDevice2.deleteProfilePhoto();
    expect(repoDevice2.currentSession?.user.fotoProfil, isEmpty);
    await repoDevice1.login('chira@example.com', 'Password123');
    expect(repoDevice1.currentSession?.user.fotoProfil, isEmpty);
  });

  testWidgets('PersonalInformationPage memuat dan menyimpan profil PHP tanpa bergantung pada Firebase',
      (tester) async {
    final serverUsers = <String, UserModel>{
      'phpuser@example.com': UserModel(
        uid: 'usr_php',
        namaLengkap: 'Petani PHP',
        email: 'phpuser@example.com',
        fotoProfil: '',
        createdAt: DateTime.utc(2026, 12, 6),
        updatedAt: DateTime.utc(2026, 12, 6),
      ),
    };
    final api = _FakeServerAuthApiSource(serverUsers: serverUsers);
    final repo = UserRepository(
      authApiSource: api,
      sessionStorage: AuthSessionStorage(store: _InMemorySecureStore()),
      apiConfig: testApiConfig,
    );
    await repo.login('phpuser@example.com', 'Password123');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [userRepositoryProvider.overrideWithValue(repo)],
        child: const MaterialApp(home: PersonalInformationPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Petani PHP'), findsOneWidget);
    expect(find.text('phpuser@example.com'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).first, 'Petani PHP Baru');
    await tester.tap(find.text('Simpan Perubahan'));
    await tester.pumpAndSettle();

    expect(repo.currentSession?.user.namaLengkap, 'Petani PHP Baru');
  });
}
