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
import 'package:mobile_app/data/datasources/remote/auth_api_source.dart';
import 'package:mobile_app/data/models/user_model.dart';
import 'package:mobile_app/data/repositories/user_repository.dart';
import 'package:mobile_app/features/onboarding/data/onboarding_slide.dart';
import 'package:mobile_app/features/onboarding/data/onboarding_storage.dart';
import 'package:mobile_app/features/onboarding/presentation/pages/onboarding_page.dart';
import 'package:mobile_app/features/splash/presentation/pages/splash_page.dart';
import 'package:mobile_app/features/tutorial/presentation/widgets/tutorial_overlay.dart';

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

class _MemoryOnboardingStorage extends OnboardingStorage {
  bool seen = false;

  @override
  Future<bool> hasSeenOnboarding() async => seen;

  @override
  Future<void> markOnboardingSeen() async {
    seen = true;
  }

  @override
  Future<void> resetOnboarding() async {
    seen = false;
  }
}

class _UnauthenticatedFakeApi implements AuthApiSource {
  final UserModel _user = UserModel(
    uid: 'usr_onb_1',
    namaLengkap: 'Petani Demo',
    email: 'demo@example.com',
    createdAt: DateTime.utc(2026, 12, 6),
    updatedAt: DateTime.utc(2026, 12, 6),
  );

  @override
  Future<AuthApiResult> login({
    required String email,
    required String password,
  }) => throw UnimplementedError();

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
  Future<UserModel> getProfile(String accessToken) => throw UnimplementedError();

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
  const cloudflareConfig = ApiConfig(
    baseUrl: 'https://mat-psi-assessed-via.trycloudflare.com/api',
  );

  test(
    'OnboardingStorage tracks seen status and resetOnboarding only removes marker file',
    () async {
      final tempDir = Directory.systemTemp.createTempSync('onb_storage_');
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      final unrelatedDbFile = File('${tempDir.path}/leafittome.db')
        ..writeAsStringSync('sqlite-data');
      final storage = OnboardingStorage(
        directoryProvider: () async => tempDir.path,
      );

      expect(await storage.hasSeenOnboarding(), isFalse);
      await storage.markOnboardingSeen();
      expect(await storage.hasSeenOnboarding(), isTrue);

      await storage.resetOnboarding();
      expect(await storage.hasSeenOnboarding(), isFalse);
      expect(unrelatedDbFile.existsSync(), isTrue);
    },
  );

  testWidgets(
    'New device routes Splash -> Onboarding -> Login, and subsequent launch routes Splash -> Login directly',
    (tester) async {
      final storage = _MemoryOnboardingStorage();
      final userRepo = UserRepository(
        authApiSource: _UnauthenticatedFakeApi(),
        sessionStorage: AuthSessionStorage(store: _InMemorySecureStore()),
        apiConfig: cloudflareConfig,
      );

      GoRouter buildRouter() => GoRouter(
        initialLocation: '/splash',
        routes: [
          GoRoute(
            path: '/splash',
            name: 'splash',
            builder: (_, _) => SplashPage(
              onboardingStorage: storage,
              minimumDisplayDuration: const Duration(milliseconds: 20),
            ),
          ),
          GoRoute(
            path: '/onboarding',
            name: 'onboarding',
            builder: (_, _) => OnboardingPage(storage: storage),
          ),
          GoRoute(
            path: '/login',
            name: 'login',
            builder: (_, _) => const Scaffold(body: Text('LOGIN_PAGE')),
          ),
          GoRoute(
            path: '/home',
            name: 'home',
            builder: (_, _) => const Scaffold(body: Text('HOME_PAGE')),
          ),
        ],
      );

      // 1. Fresh device -> Splash -> Onboarding
      final router1 = buildRouter();
      addTearDown(router1.dispose);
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

      expect(find.byType(OnboardingPage), findsOneWidget);
      expect(find.text('LOGIN_PAGE'), findsNothing);

      // Skip onboarding -> marks seen & navigates to Login
      await tester.tap(find.text('Lewati'));
      await tester.pumpAndSettle();

      expect(await storage.hasSeenOnboarding(), isTrue);
      expect(find.text('LOGIN_PAGE'), findsOneWidget);

      // 2. Second launch without active session -> Splash -> Onboarding again
      // (even though marker is already true) -> Skip -> Login (no redirect loop)
      final router2 = buildRouter();
      addTearDown(router2.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            apiConfigProvider.overrideWithValue(cloudflareConfig),
            userRepositoryProvider.overrideWithValue(userRepo),
          ],
          child: MaterialApp.router(routerConfig: router2),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();

      expect(find.byType(OnboardingPage), findsOneWidget);
      expect(find.text('LOGIN_PAGE'), findsNothing);

      await tester.tap(find.byKey(const Key('onboardingSkipButton')));
      await tester.pumpAndSettle();

      expect(find.byType(OnboardingPage), findsNothing);
      expect(find.text('LOGIN_PAGE'), findsOneWidget);
    },
  );

  testWidgets(
    'forceOnboarding: true shows OnboardingPage even when marker exists, allows advancing with Mulai to Login without Tutorial',
    (tester) async {
      final storage = _MemoryOnboardingStorage()..seen = true;
      final userRepo = UserRepository(
        authApiSource: _UnauthenticatedFakeApi(),
        sessionStorage: AuthSessionStorage(store: _InMemorySecureStore()),
        apiConfig: cloudflareConfig,
      );

      final router = GoRouter(
        initialLocation: '/splash',
        redirect: (context, state) => AppRouter.evaluateRedirect(
          location: state.matchedLocation,
          uri: state.uri,
          userRepository: userRepo,
        ),
        routes: [
          GoRoute(
            path: '/splash',
            name: 'splash',
            builder: (_, _) => SplashPage(
              onboardingStorage: storage,
              minimumDisplayDuration: const Duration(milliseconds: 20),
              forceOnboarding: true,
            ),
          ),
          GoRoute(
            path: '/onboarding',
            name: 'onboarding',
            builder: (_, state) => OnboardingPage(
              storage: storage,
              forceOnboarding:
                  state.uri.queryParameters['force'] == 'true' ||
                  kForceOnboarding,
            ),
          ),
          GoRoute(
            path: '/login',
            name: 'login',
            builder: (_, _) => const Scaffold(body: Text('LOGIN_PAGE')),
          ),
          GoRoute(
            path: '/home',
            name: 'home',
            builder: (_, _) => const Scaffold(body: Text('HOME_PAGE')),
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
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();

      // Verify OnboardingPage is visibly rendered (not redirected to Login)
      expect(find.byType(OnboardingPage), findsOneWidget);
      expect(find.byType(PageView), findsOneWidget);
      expect(find.byKey(const Key('onboardingSkipButton')), findsOneWidget);
      expect(find.byKey(const Key('onboardingPrimaryButton')), findsOneWidget);
      expect(find.text('LOGIN_PAGE'), findsNothing);

      // Advance through all slides and tap Mulai on the last slide
      for (int i = 0; i < kOnboardingSlides.length; i++) {
        await tester.tap(find.byKey(const Key('onboardingPrimaryButton')));
        await tester.pumpAndSettle();
      }

      expect(find.text('LOGIN_PAGE'), findsOneWidget);
      expect(find.byType(TutorialSpotlightOverlay), findsNothing);
    },
  );

  testWidgets(
    'Valid PHP session routes Splash -> Dashboard even when forceOnboarding is true',
    (tester) async {
      final storage = _MemoryOnboardingStorage()..seen = false;
      final store = _InMemorySecureStore();
      final sessionStorage = AuthSessionStorage(store: store);
      final api = _UnauthenticatedFakeApi();
      await sessionStorage.saveSession(
        user: api._user,
        accessToken: 'a' * 64,
        expiresAt: DateTime.now().toUtc().add(const Duration(days: 7)),
      );
      final userRepo = UserRepository(
        authApiSource: api,
        sessionStorage: sessionStorage,
        apiConfig: cloudflareConfig,
      );

      final router = GoRouter(
        initialLocation: '/splash',
        redirect: (context, state) => AppRouter.evaluateRedirect(
          location: state.matchedLocation,
          uri: state.uri,
          userRepository: userRepo,
        ),
        routes: [
          GoRoute(
            path: '/splash',
            name: 'splash',
            builder: (_, _) => SplashPage(
              onboardingStorage: storage,
              minimumDisplayDuration: const Duration(milliseconds: 20),
              forceOnboarding: true,
            ),
          ),
          GoRoute(
            path: '/onboarding',
            name: 'onboarding',
            builder: (_, _) => OnboardingPage(storage: storage, forceOnboarding: true),
          ),
          GoRoute(
            path: '/login',
            name: 'login',
            builder: (_, _) => const Scaffold(body: Text('LOGIN_PAGE')),
          ),
          GoRoute(
            path: '/home',
            name: 'home',
            builder: (_, _) => const Scaffold(body: Text('HOME_PAGE')),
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
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();

      expect(find.text('HOME_PAGE'), findsOneWidget);
      expect(find.byType(OnboardingPage), findsNothing);
    },
  );
}
