import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/auth/auth_session_storage.dart';
import 'package:mobile_app/core/network/api_client.dart';
import 'package:mobile_app/core/network/api_config.dart';
import 'package:mobile_app/data/datasources/remote/auth_api_source.dart';
import 'package:mobile_app/data/repositories/user_repository.dart';
import 'package:mobile_app/features/tutorial/data/tutorial_storage.dart';
import 'package:mobile_app/features/tutorial/presentation/controllers/tutorial_controller.dart';
import 'package:mobile_app/features/tutorial/presentation/widgets/tutorial_overlay.dart';

class _InMemorySecureStore implements SecureKeyValueStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}

class _StubTutorialApiAdapter implements HttpClientAdapter {
  final Map<String, bool> tutorialDoneByEmail = {
    'lama@example.com': false,
    'baru@example.com': false,
  };
  String activeEmail = 'lama@example.com';

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path == '/auth/login') {
      final body = options.data as Map<String, dynamic>;
      activeEmail = body['email'] as String;
      return ResponseBody.fromString(
        jsonEncode({
          'user': _userJson(activeEmail),
          'access_token': 'tok_$activeEmail'.padRight(64, 'a'),
          'expires_at':
              DateTime.now().toUtc().add(const Duration(days: 7)).toIso8601String(),
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }

    if (options.path == '/profile' && options.method == 'PUT') {
      final body = options.data as Map<String, dynamic>;
      if (body['tutorial_completed'] == true) {
        tutorialDoneByEmail[activeEmail] = true;
      }
      return ResponseBody.fromString(
        jsonEncode({'user': _userJson(activeEmail)}),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }

    if (options.path == '/auth/me' || options.path == '/profile') {
      return ResponseBody.fromString(
        jsonEncode({'user': _userJson(activeEmail)}),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }

    return ResponseBody.fromString('{}', 200);
  }

  Map<String, dynamic> _userJson(String email) => {
    'id_pengguna': email == 'lama@example.com' ? 'usr_lama' : 'usr_baru',
    'nama': email == 'lama@example.com' ? 'Akun Lama' : 'Akun Baru',
    'email': email,
    'no_telepon': '',
    'foto_profil': '',
    'tutorial_completed': tutorialDoneByEmail[email] ?? false,
    'role': 'user',
    'created_at': '2026-12-01T00:00:00Z',
    'updated_at': '2026-12-06T00:00:00Z',
  };

  @override
  void close({bool force = false}) {}
}

class _InMemoryTutorialStorage extends TutorialStorage {
  final Set<String> completedUsers = {};

  @override
  Future<bool> hasCompletedTutorial(String userId) async =>
      completedUsers.contains(userId);

  @override
  Future<void> markTutorialCompleted(String userId) async {
    completedUsers.add(userId);
  }

  @override
  Future<void> resetTutorial(String userId) async {
    completedUsers.remove(userId);
  }
}

void main() {
  testWidgets(
    'Interactive Tutorial tampil untuk akun baru & akun lama yang belum selesai, dan tidak mengulang jika serverCompleted true',
    (tester) async {
      final storage = _InMemoryTutorialStorage();
      final controller = TutorialController(storage: storage);
      addTearDown(controller.dismiss);

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Column(
                children: [
                  ElevatedButton(
                    key: const Key('oldUncompletedBtn'),
                    onPressed: () => controller.maybeStartFirstTime(
                      context,
                      userId: 'usr_old_account',
                      hasPlants: true,
                      serverCompleted: false,
                    ),
                    child: const Text('Old Uncompleted'),
                  ),
                  ElevatedButton(
                    key: const Key('oldCompletedAfterReinstallBtn'),
                    onPressed: () => controller.maybeStartFirstTime(
                      context,
                      userId: 'usr_old_completed_reinstalled',
                      hasPlants: true,
                      serverCompleted: true,
                    ),
                    child: const Text('Old Completed'),
                  ),
                  ElevatedButton(
                    key: const Key('newAccountBtn'),
                    onPressed: () => controller.maybeStartFirstTime(
                      context,
                      userId: 'usr_new_account',
                      hasPlants: false,
                      serverCompleted: false,
                    ),
                    child: const Text('New Account'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      // 1. Akun lama yang belum pernah menyelesaikan tutorial tetap mendapatkan tutorial
      await tester.tap(find.byKey(const Key('oldUncompletedBtn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(TutorialSpotlightOverlay), findsOneWidget);

      // Selesaikan via tombol Lewati -> tersimpan untuk usr_old_account saja
      await tester.tap(find.byKey(const Key('tutorialSkipButton')));
      await tester.pumpAndSettle();
      expect(find.byType(TutorialSpotlightOverlay), findsNothing);
      expect(await storage.hasCompletedTutorial('usr_old_account'), isTrue);
      expect(await storage.hasCompletedTutorial('usr_new_account'), isFalse);

      // 2. Akun baru yang belum menyelesaikan tutorial tetap mendapatkan tutorial (isolasi antar-user)
      await tester.tap(find.byKey(const Key('newAccountBtn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(TutorialSpotlightOverlay), findsOneWidget);
      await tester.tap(find.byKey(const Key('tutorialSkipButton')));
      await tester.pumpAndSettle();

      // 3. Simulasi reinstall untuk akun lama yang SUDAH menyelesaikan tutorial di server (serverCompleted: true, marker lokal kosong)
      await tester.tap(find.byKey(const Key('oldCompletedAfterReinstallBtn')));
      await tester.pumpAndSettle();
      expect(find.byType(TutorialSpotlightOverlay), findsNothing);
      expect(
        await storage.hasCompletedTutorial('usr_old_completed_reinstalled'),
        isTrue,
      );
    },
  );

  test(
    'API PUT /profile tutorial_completed=true bertahan setelah logout & reinstall (login ulang tanpa storage lokal)',
    () async {
      const apiConfig = ApiConfig(baseUrl: 'https://api.example.test/api');
      final adapter = _StubTutorialApiAdapter();
      final dio = createApiClient(config: apiConfig);
      dio.httpClientAdapter = adapter;
      addTearDown(() => dio.close(force: true));

      // Instalasi 1: akun lama belum menyelesaikan tutorial -> markTutorialCompleted -> server simpan true
      final repoInstall1 = UserRepository(
        authApiSource: AuthApiSourceImpl(dio, apiConfig: apiConfig),
        sessionStorage: AuthSessionStorage(store: _InMemorySecureStore()),
        apiConfig: apiConfig,
      );
      await repoInstall1.login('lama@example.com', 'Password123');
      expect(repoInstall1.currentSession?.user.tutorialCompleted, isFalse);

      await repoInstall1.markTutorialCompleted();
      expect(adapter.tutorialDoneByEmail['lama@example.com'], isTrue);
      expect(repoInstall1.currentSession?.user.tutorialCompleted, isTrue);

      await repoInstall1.logout();

      // Simulasi Reinstall (AuthSessionStorage baru kosong) + login ulang akun lama
      final repoInstall2 = UserRepository(
        authApiSource: AuthApiSourceImpl(dio, apiConfig: apiConfig),
        sessionStorage: AuthSessionStorage(store: _InMemorySecureStore()),
        apiConfig: apiConfig,
      );
      await repoInstall2.login('lama@example.com', 'Password123');
      expect(repoInstall2.currentSession?.user.tutorialCompleted, isTrue);
      final meProfile = await repoInstall2.getCurrentUserProfile();
      expect(meProfile?.tutorialCompleted, isTrue);

      // Akun lain yang belum menyelesaikan tutorial tetap false (isolasi antar akun)
      final repoNew = UserRepository(
        authApiSource: AuthApiSourceImpl(dio, apiConfig: apiConfig),
        sessionStorage: AuthSessionStorage(store: _InMemorySecureStore()),
        apiConfig: apiConfig,
      );
      await repoNew.login('baru@example.com', 'Password123');
      expect(repoNew.currentSession?.user.tutorialCompleted, isFalse);
    },
  );
}
