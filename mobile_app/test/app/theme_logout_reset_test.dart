import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_app/app/router/app_router.dart';
import 'package:mobile_app/app/theme/app_theme.dart';
import 'package:mobile_app/app/theme/theme_provider.dart';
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
import 'package:mobile_app/features/onboarding/presentation/pages/onboarding_page.dart';
import 'package:mobile_app/features/plants/models/plant.dart';
import 'package:mobile_app/features/profile/presentation/pages/profile_page.dart';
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

class _FakeAuthApiSource implements AuthApiSource {
  final UserModel _user = UserModel(
    uid: 'usr_theme_1',
    namaLengkap: 'Petani Tema',
    email: 'tema@example.com',
    createdAt: DateTime.utc(2026, 12, 6),
    updatedAt: DateTime.utc(2026, 12, 6),
  );

  @override
  Future<AuthApiResult> login({
    required String email,
    required String password,
  }) async {
    return AuthApiResult(
      user: _user,
      accessToken: 'tok_theme'.padRight(64, 'x'),
      expiresAt: DateTime.now().toUtc().add(const Duration(days: 7)),
    );
  }

  @override
  Future<AuthApiResult> register({
    required String nama,
    required String email,
    required String password,
  }) => throw UnimplementedError();

  @override
  Future<void> logout(String accessToken) async {}

  @override
  Future<UserModel> me(String accessToken) async => _user;

  @override
  Future<UserModel> getProfile(String accessToken) async => _user;

  @override
  Future<UserModel> updateProfile(
    String accessToken, {
    required String nama,
    String? noTelepon,
    String? fotoProfil,
    required String email,
  }) => throw UnimplementedError();

  @override
  Future<void> changePassword(
    String accessToken, {
    required String currentPassword,
    required String newPassword,
  }) => throw UnimplementedError();
}

void main() {
  setUpAll(sqfliteFfiInit);

  const cloudflareConfig = ApiConfig(
    baseUrl: 'https://mat-psi-assessed-via.trycloudflare.com/api',
  );

  setUp(() {
    ThemeModeNotifier.initialMode = ThemeMode.light;
  });

  tearDown(() {
    ThemeModeNotifier.initialMode = ThemeMode.light;
  });

  test(
    'AppDatabase.deleteMetaValue and ThemeModeNotifier reset theme_mode to Light without touching scan history or unrelated meta',
    () async {
      final tempDir = Directory.systemTemp.createTempSync('leaf_theme_db_');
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

      await db.setMetaValue('unrelated_flag', 'keep-me');
      final plantRepo = PlantRepository(database: db);
      await plantRepo.create(
        const Plant(
          id: 'plt-theme',
          name: 'Tomat Tema',
          location: 'Teras',
          plantedDate: '2026-12-01',
          lastInspectionDate: '2026-12-01',
          status: 'Sehat',
          userId: 'usr_theme_1',
        ),
      );
      await db.saveScanResult(
        ScanRecordModel(
          id: 'scn-theme-1',
          userId: 'usr_theme_1',
          plantId: 'plt-theme',
          diseaseName: 'Healthy',
          confidence: 0.95,
          localImagePath: '',
          scannedAt: DateTime.utc(2026, 12, 6),
        ),
      );

      final store = _InMemorySecureStore();
      final storage = AuthSessionStorage(store: store);
      final api = _FakeAuthApiSource();
      final userRepo = UserRepository(
        authApiSource: api,
        sessionStorage: storage,
        apiConfig: cloudflareConfig,
      );

      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          apiConfigProvider.overrideWithValue(cloudflareConfig),
          userRepositoryProvider.overrideWithValue(userRepo),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(themeModeProvider), ThemeMode.light);

      await userRepo.login('tema@example.com', 'Password123');
      await Future<void>.delayed(Duration.zero);

      await container
          .read(themeModeProvider.notifier)
          .setThemeMode(ThemeMode.dark);
      expect(container.read(themeModeProvider), ThemeMode.dark);
      expect(await db.getMetaValue(kThemeModeMetaKey), 'dark');

      // Logout triggers automatic theme reset to Light Mode & removes theme_mode
      await userRepo.logout();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.read(themeModeProvider), ThemeMode.light);
      expect(await db.getMetaValue(kThemeModeMetaKey), isNull);

      // Unrelated meta and SQLite scan history are preserved
      expect(await db.getMetaValue('unrelated_flag'), 'keep-me');
      expect(
        (await db.getScansByUser('usr_theme_1')).map((s) => s.id),
        ['scn-theme-1'],
      );

      // App restart keeps Light Mode default
      final preloaded = await ThemeModeNotifier.preloadTheme(
        reader: () => db.getMetaValue(kThemeModeMetaKey),
      );
      expect(preloaded, ThemeMode.light);

      final restarted = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          apiConfigProvider.overrideWithValue(cloudflareConfig),
          userRepositoryProvider.overrideWithValue(userRepo),
        ],
      );
      addTearDown(restarted.dispose);
      expect(restarted.read(themeModeProvider), ThemeMode.light);

      // Re-login keeps Light Mode initially, and user can choose Dark Mode again
      await userRepo.login('tema@example.com', 'Password123');
      await Future<void>.delayed(Duration.zero);
      expect(restarted.read(themeModeProvider), ThemeMode.light);

      await restarted
          .read(themeModeProvider.notifier)
          .setThemeMode(ThemeMode.dark);
      expect(restarted.read(themeModeProvider), ThemeMode.dark);
      expect(await db.getMetaValue(kThemeModeMetaKey), 'dark');
    },
  );

  testWidgets(
    'selecting Dark Mode updates UI immediately and ProfilePage logout resets LoginPage to Light Mode',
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
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            apiConfigProvider.overrideWithValue(cloudflareConfig),
            userRepositoryProvider.overrideWithValue(userRepo),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              final themeMode = ref.watch(themeModeProvider);
              return MaterialApp.router(
                theme: AppTheme.light,
                darkTheme: AppTheme.dark,
                themeMode: themeMode,
                routerConfig: router,
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        Theme.of(tester.element(find.byType(LoginPage))).brightness,
        Brightness.light,
      );

      await userRepo.login('tema@example.com', 'Password123');
      router.goNamed('home');
      await tester.pumpAndSettle();
      expect(find.byType(ProfilePage), findsOneWidget);

      final profileContainer = ProviderScope.containerOf(
        tester.element(find.byType(ProfilePage)),
      );
      await profileContainer
          .read(themeModeProvider.notifier)
          .setThemeMode(ThemeMode.dark);
      await tester.pumpAndSettle();

      expect(profileContainer.read(themeModeProvider), ThemeMode.dark);
      expect(
        Theme.of(tester.element(find.byType(ProfilePage))).brightness,
        Brightness.dark,
      );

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

      expect(find.byType(OnboardingPage), findsOneWidget);
      expect(profileContainer.read(themeModeProvider), ThemeMode.light);
      expect(
        Theme.of(tester.element(find.byType(OnboardingPage))).brightness,
        Brightness.light,
      );

      await tester.tap(find.byKey(const Key('onboardingSkipButton')));
      await tester.pumpAndSettle();

      expect(find.byType(LoginPage), findsOneWidget);
      expect(
        Theme.of(tester.element(find.byType(LoginPage))).brightness,
        Brightness.light,
      );
    },
  );
}
