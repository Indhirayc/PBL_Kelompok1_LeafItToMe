import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_app/app/router/app_router.dart';
import 'package:mobile_app/core/auth/auth_session_storage.dart';
import 'package:mobile_app/core/network/api_config.dart';
import 'package:mobile_app/core/providers/database_providers.dart';
import 'package:mobile_app/core/providers/network_providers.dart';
import 'package:mobile_app/data/datasources/local/app_database.dart';
import 'package:mobile_app/data/datasources/remote/auth_api_source.dart';
import 'package:mobile_app/data/models/scan_record_model.dart';
import 'package:mobile_app/data/models/user_model.dart';
import 'package:mobile_app/data/repositories/plant_repository.dart';
import 'package:mobile_app/data/repositories/user_repository.dart';
import 'package:mobile_app/features/auth/presentation/pages/login_page.dart';
import 'package:mobile_app/features/onboarding/data/onboarding_storage.dart';
import 'package:mobile_app/features/onboarding/presentation/pages/onboarding_page.dart';
import 'package:mobile_app/features/plants/models/plant.dart';
import 'package:mobile_app/features/profile/presentation/pages/profile_page.dart';
import 'package:mobile_app/features/splash/presentation/pages/splash_page.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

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

class _SeenOnboardingStorage extends OnboardingStorage {
  const _SeenOnboardingStorage();

  @override
  Future<bool> hasSeenOnboarding() async => true;
}

class _FakeAuthApiSource implements AuthApiSource {
  bool logoutCalled = false;
  int loginCount = 0;

  final Map<String, UserModel> _usersByEmail = {
    'indhira@example.com': UserModel(
      uid: 'usr_001',
      namaLengkap: 'Petani Indhira',
      email: 'indhira@example.com',
      createdAt: DateTime.utc(2026, 12, 1),
      updatedAt: DateTime.utc(2026, 12, 1),
    ),
    'budi@example.com': UserModel(
      uid: 'usr_002',
      namaLengkap: 'Petani Budi',
      email: 'budi@example.com',
      createdAt: DateTime.utc(2026, 12, 1),
      updatedAt: DateTime.utc(2026, 12, 1),
    ),
  };

  final Map<String, UserModel> _usersByToken = {};

  @override
  Future<AuthApiResult> login({
    required String email,
    required String password,
  }) async {
    loginCount++;
    final user = _usersByEmail[email]!;
    final token = 'tok_${user.uid}_$loginCount'.padRight(64, 'x');
    _usersByToken[token] = user;
    return AuthApiResult(
      user: user,
      accessToken: token,
      expiresAt: DateTime.now().toUtc().add(const Duration(days: 7)),
    );
  }

  @override
  Future<AuthApiResult> register({
    required String nama,
    required String email,
    required String password,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<UserModel> me(String accessToken) async => _usersByToken[accessToken]!;

  @override
  Future<void> logout(String accessToken) async {
    logoutCalled = true;
    _usersByToken.remove(accessToken);
  }

  @override
  Future<UserModel> getProfile(String accessToken) async =>
      _usersByToken[accessToken]!;

  @override
  Future<UserModel> updateProfile(
    String accessToken, {
    required String nama,
    String? noTelepon,
    String? fotoProfil,
    required String email,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<void> changePassword(
    String accessToken, {
    required String currentPassword,
    required String newPassword,
  }) {
    throw UnimplementedError();
  }
}

void main() {
  setUpAll(sqfliteFfiInit);

  const cloudflareConfig = ApiConfig(
    baseUrl: 'https://mat-psi-assessed-via.trycloudflare.com/api',
  );

  test(
    'session persistence, logout, manual re-login, and SQLite scan history isolation under PHP API',
    () async {
      final tempDir = Directory.systemTemp.createTempSync('leaf_auth_hist_');
      final db = AppDatabase.forTesting(
        databaseFactory: databaseFactoryFfi,
        databasePath: path.join(tempDir.path, 'test.db'),
      );
      addTearDown(() async {
        await db.close();
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      final secureStore = _InMemorySecureStore();
      final storage = AuthSessionStorage(store: secureStore);
      final api = _FakeAuthApiSource();

      // 1. Fresh app startup without session -> unauthenticated -> /login
      final repo1 = UserRepository(
        authApiSource: api,
        sessionStorage: storage,
        apiConfig: cloudflareConfig,
      );
      expect(await repo1.restoreSession(), AuthSessionStatus.unauthenticated);
      expect(repo1.isAuthenticated, isFalse);
      expect(
        AppRouter.evaluateRedirect(
          location: '/home',
          uri: Uri.parse('/home'),
          userRepository: repo1,
        ),
        '/onboarding',
      );

      // 2. Manual login -> session saved -> redirect to /home
      await repo1.login('indhira@example.com', 'Password123!');
      expect(repo1.isAuthenticated, isTrue);
      expect(repo1.currentUserId, 'usr_001');
      expect(
        AppRouter.evaluateRedirect(
          location: '/login',
          uri: Uri.parse('/login'),
          userRepository: repo1,
        ),
        '/home',
      );

      // Save plant + scan history for usr_001 and usr_002
      final plantRepo = PlantRepository(database: db);
      await plantRepo.create(
        const Plant(
          id: 'p1',
          name: 'Tomat Indhira',
          location: 'Teras',
          plantedDate: '2026-12-01',
          lastInspectionDate: '2026-12-01',
          status: 'Sehat',
          userId: 'usr_001',
        ),
      );
      await db.saveScanResult(
        ScanRecordModel(
          id: 'scn-u1',
          userId: 'usr_001',
          plantId: 'p1',
          diseaseName: 'Healthy',
          confidence: 0.95,
          localImagePath: '',
          scannedAt: DateTime.utc(2026, 12, 1),
        ),
      );
      await plantRepo.create(
        const Plant(
          id: 'p2',
          name: 'Tomat Budi',
          location: 'Kebun',
          plantedDate: '2026-12-01',
          lastInspectionDate: '2026-12-01',
          status: 'Sehat',
          userId: 'usr_002',
        ),
      );
      await db.saveScanResult(
        ScanRecordModel(
          id: 'scn-u2',
          userId: 'usr_002',
          plantId: 'p2',
          diseaseName: 'Early Blight',
          confidence: 0.88,
          localImagePath: '',
          scannedAt: DateTime.utc(2026, 12, 1),
        ),
      );

      // 3. App restarted -> new UserRepository restores valid PHP session
      final repo2 = UserRepository(
        authApiSource: api,
        sessionStorage: storage,
        apiConfig: cloudflareConfig,
      );
      final container = ProviderContainer(
        overrides: [
          apiConfigProvider.overrideWithValue(cloudflareConfig),
          userRepositoryProvider.overrideWithValue(repo2),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(currentUserIdProvider), 'user-local');
      expect(await repo2.restoreSession(), AuthSessionStatus.authenticated);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(currentUserIdProvider), 'usr_001');

      // 4 & 5 & 6. Logout -> clears session, resets currentUserIdProvider, stays on /login
      await repo2.logout();
      await Future<void>.delayed(Duration.zero);
      expect(api.logoutCalled, isTrue);
      expect(await storage.readSession(), isNull);
      expect(repo2.isAuthenticated, isFalse);
      expect(container.read(currentUserIdProvider), 'user-local');
      expect(
        AppRouter.evaluateRedirect(
          location: '/login',
          uri: Uri.parse('/login'),
          userRepository: repo2,
        ),
        isNull,
      );
      expect(
        AppRouter.evaluateRedirect(
          location: '/home',
          uri: Uri.parse('/home'),
          userRepository: repo2,
        ),
        '/onboarding',
      );

      // 7 & 8 & 9. Re-login manually -> scan history preserved & isolated per account
      await repo2.login('indhira@example.com', 'Password123!');
      await Future<void>.delayed(Duration.zero);
      expect(container.read(currentUserIdProvider), 'usr_001');
      final u1Scans = await db.getScansByUser('usr_001');
      final u2Scans = await db.getScansByUser('usr_002');
      expect(u1Scans.map((s) => s.id), ['scn-u1']);
      expect(u2Scans.map((s) => s.id), ['scn-u2']);
    },
  );

  testWidgets(
    'SplashPage routes to /onboarding when PHP session is absent and /home when valid',
    (tester) async {
      final store = _InMemorySecureStore();
      final storage = AuthSessionStorage(store: store);
      final api = _FakeAuthApiSource();
      final userRepo = UserRepository(
        authApiSource: api,
        sessionStorage: storage,
        apiConfig: cloudflareConfig,
      );

      final router1 = GoRouter(
        initialLocation: '/splash',
        routes: [
          GoRoute(
            path: '/splash',
            name: 'splash',
            builder: (_, _) => const SplashPage(
              onboardingStorage: _SeenOnboardingStorage(),
              minimumDisplayDuration: Duration(milliseconds: 20),
            ),
          ),
          GoRoute(
            path: '/onboarding',
            name: 'onboarding',
            builder: (_, _) => const Scaffold(body: Text('ONBOARDING_SCREEN')),
          ),
          GoRoute(
            path: '/login',
            name: 'login',
            builder: (_, _) => const Scaffold(body: Text('LOGIN_SCREEN')),
          ),
          GoRoute(
            path: '/home',
            name: 'home',
            builder: (_, _) => const Scaffold(body: Text('HOME_SCREEN')),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            apiConfigProvider.overrideWithValue(cloudflareConfig),
            userRepositoryProvider.overrideWithValue(userRepo),
          ],
          child: MaterialApp.router(routerConfig: router1),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();
      expect(find.text('ONBOARDING_SCREEN'), findsOneWidget);

      // Now log in, restart SplashPage -> restores session and navigates to /home
      await userRepo.login('indhira@example.com', 'Password123!');
      final restoredRepo = UserRepository(
        authApiSource: api,
        sessionStorage: storage,
        apiConfig: cloudflareConfig,
      );
      final router2 = GoRouter(
        initialLocation: '/splash',
        routes: [
          GoRoute(
            path: '/splash',
            name: 'splash',
            builder: (_, _) => const SplashPage(
              onboardingStorage: _SeenOnboardingStorage(),
              minimumDisplayDuration: Duration(milliseconds: 20),
            ),
          ),
          GoRoute(
            path: '/onboarding',
            name: 'onboarding',
            builder: (_, _) => const Scaffold(body: Text('ONBOARDING_SCREEN')),
          ),
          GoRoute(
            path: '/login',
            name: 'login',
            builder: (_, _) => const Scaffold(body: Text('LOGIN_SCREEN')),
          ),
          GoRoute(
            path: '/home',
            name: 'home',
            builder: (_, _) => const Scaffold(body: Text('HOME_SCREEN')),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            apiConfigProvider.overrideWithValue(cloudflareConfig),
            userRepositoryProvider.overrideWithValue(restoredRepo),
          ],
          child: MaterialApp.router(routerConfig: router2),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();
      expect(find.text('HOME_SCREEN'), findsOneWidget);
    },
  );

  testWidgets(
    'LoginPage logs in via UserRepository and ProfilePage logout clears session without bouncing back to home',
    (tester) async {
      final store = _InMemorySecureStore();
      final storage = AuthSessionStorage(store: store);
      final api = _FakeAuthApiSource();
      final userRepo = UserRepository(
        authApiSource: api,
        sessionStorage: storage,
        apiConfig: cloudflareConfig,
      );

      final router = GoRouter(
        initialLocation: '/login',
        redirect: (context, state) => AppRouter.evaluateRedirect(
          location: state.matchedLocation,
          uri: state.uri,
          userRepository: userRepo,
        ),
        routes: [
          GoRoute(
            path: '/onboarding',
            name: 'onboarding',
            builder: (_, _) => const OnboardingPage(),
          ),
          GoRoute(
            path: '/login',
            name: 'login',
            builder: (_, _) => const LoginPage(),
          ),
          GoRoute(
            path: '/home',
            name: 'home',
            builder: (_, _) => const ProfilePage(),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            apiConfigProvider.overrideWithValue(cloudflareConfig),
            userRepositoryProvider.overrideWithValue(userRepo),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('emailField')),
        'indhira@example.com',
      );
      await tester.enterText(
        find.byKey(const Key('passwordField')),
        'Password123!',
      );
      await tester.ensureVisible(find.byKey(const Key('loginButton')));
      await tester.tap(find.byKey(const Key('loginButton')));
      await tester.pumpAndSettle();

      expect(userRepo.isAuthenticated, isTrue);
      expect(find.text('Petani Indhira'), findsOneWidget);

      await tester.pump(const Duration(seconds: 4));
      await tester.scrollUntilVisible(
        find.text('Keluar'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keluar'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Keluar').last);
      await tester.pumpAndSettle();

      expect(userRepo.isAuthenticated, isFalse);
      expect(await storage.readSession(), isNull);
      expect(find.byType(OnboardingPage), findsOneWidget);
      expect(find.text('Petani Indhira'), findsNothing);

      await tester.tap(find.byKey(const Key('onboardingSkipButton')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('loginButton')), findsOneWidget);
      expect(find.byType(OnboardingPage), findsNothing);
    },
  );
}
