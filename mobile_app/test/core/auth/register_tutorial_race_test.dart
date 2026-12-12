import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
import 'package:mobile_app/features/auth/presentation/pages/login_page.dart';
import 'package:mobile_app/features/auth/presentation/pages/register_page.dart';
import 'package:mobile_app/features/tutorial/data/tutorial_storage.dart';
import 'package:mobile_app/features/tutorial/presentation/controllers/tutorial_controller.dart';
import 'package:mobile_app/features/tutorial/presentation/widgets/tutorial_overlay.dart';
import 'package:mobile_app/features/tutorial/presentation/widgets/tutorial_target.dart';
import 'package:mobile_app/features/tutorial/data/tutorial_steps.dart';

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

class _MemoryTutorialStorage extends TutorialStorage {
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

class _FakeAuthApiSource implements AuthApiSource {
  final Map<String, UserModel> usersByEmail = {};
  final Map<String, UserModel> usersByToken = {};
  int registerCallCount = 0;
  int tokenCounter = 0;

  @override
  Future<AuthApiResult> register({
    required String nama,
    required String email,
    required String password,
  }) async {
    registerCallCount++;
    final user = UserModel(
      uid: 'usr_new_$registerCallCount',
      namaLengkap: nama,
      email: email,
      createdAt: DateTime.utc(2026, 12, 6),
      updatedAt: DateTime.utc(2026, 12, 6),
    );
    usersByEmail[email] = user;
    tokenCounter++;
    final token = 'tok_reg_$tokenCounter'.padRight(64, 'a');
    usersByToken[token] = user;
    return AuthApiResult(
      user: user,
      accessToken: token,
      expiresAt: DateTime.now().toUtc().add(const Duration(days: 7)),
    );
  }

  @override
  Future<AuthApiResult> login({
    required String email,
    required String password,
  }) async {
    final user = usersByEmail[email]!;
    tokenCounter++;
    final token = 'tok_login_$tokenCounter'.padRight(64, 'b');
    usersByToken[token] = user;
    return AuthApiResult(
      user: user,
      accessToken: token,
      expiresAt: DateTime.now().toUtc().add(const Duration(days: 7)),
    );
  }

  @override
  Future<UserModel> me(String accessToken) async => usersByToken[accessToken]!;

  @override
  Future<void> logout(String accessToken) async {
    usersByToken.remove(accessToken);
  }

  @override
  Future<UserModel> getProfile(String accessToken) async =>
      usersByToken[accessToken]!;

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

class _FakeDashboardScreen extends ConsumerWidget {
  const _FakeDashboardScreen({required this.onLogout});

  final Future<void> Function(WidgetRef ref) onLogout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = ref.watch(currentUserIdProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;
      TutorialController.instance.maybeStartFirstTime(
        context,
        userId: userId,
        hasPlants: false,
      );
    });
    return Scaffold(
      body: Column(
        children: [
          const Text('DASHBOARD_SCREEN'),
          TutorialTarget(
            id: TutorialTargetId.dashboardStats,
            child: const SizedBox(width: 80, height: 40),
          ),
          ElevatedButton(
            key: const Key('fakeLogoutButton'),
            onPressed: () => onLogout(ref),
            child: const Text('Logout'),
          ),
        ],
      ),
    );
  }
}

void main() {
  const cloudflareConfig = ApiConfig(
    baseUrl: 'https://mat-psi-assessed-via.trycloudflare.com/api',
  );

  setUp(() {
    TutorialController.instance.clearSession();
  });

  tearDown(() {
    TutorialController.instance.clearSession();
  });

  test(
    'UserRepository.register(persistSession: false) registers account without persisting session or emitting authStateChanges',
    () async {
      final store = _InMemorySecureStore();
      final storage = AuthSessionStorage(store: store);
      final api = _FakeAuthApiSource();
      final repo = UserRepository(
        authApiSource: api,
        sessionStorage: storage,
        apiConfig: cloudflareConfig,
      );

      final emittedUsers = <dynamic>[];
      final sub = repo.authStateChanges.listen(emittedUsers.add);
      addTearDown(sub.cancel);

      final user = await repo.register(
        'baru@example.com',
        'Password123',
        'Petani Baru',
        persistSession: false,
      );
      await Future<void>.delayed(Duration.zero);

      expect(api.registerCallCount, 1);
      expect(user.email, 'baru@example.com');
      expect(repo.isAuthenticated, isFalse);
      expect(repo.currentUserId, isNull);
      expect(await storage.readSession(), isNull);
      expect(emittedUsers, isEmpty);
    },
  );

  testWidgets(
    'Register -> Login without Dashboard redirect or Tutorial overlay; Login -> Dashboard starts Tutorial; Logout clears overlay; completed Tutorial does not repeat',
    (tester) async {
      final tutorialStorage = _MemoryTutorialStorage();
      TutorialController.instance.configureForTesting(storage: tutorialStorage);

      final store = _InMemorySecureStore();
      final storage = AuthSessionStorage(store: store);
      final api = _FakeAuthApiSource();
      final repo = UserRepository(
        authApiSource: api,
        sessionStorage: storage,
        apiConfig: cloudflareConfig,
      );

      var dashboardBuildCount = 0;

      final router = AppRouter.createRouter(
        userRepository: repo,
        initialLocation: '/register',
      );
      addTearDown(router.dispose);

      // Replace routes with isolated test router using AppRouter.evaluateRedirect
      final testRouter = GoRouter(
        initialLocation: '/register',
        refreshListenable: router.routeInformationProvider,
        redirect: (context, state) => AppRouter.evaluateRedirect(
          location: state.matchedLocation,
          uri: state.uri,
          userRepository: repo,
        ),
        routes: [
          GoRoute(
            path: '/register',
            name: 'register',
            builder: (_, _) => const RegisterPage(),
          ),
          GoRoute(
            path: '/login',
            name: 'login',
            builder: (_, _) => const LoginPage(),
          ),
          GoRoute(
            path: '/home',
            name: 'home',
            builder: (_, _) {
              dashboardBuildCount++;
              return _FakeDashboardScreen(
                onLogout: (ref) async {
                  await ref.read(userRepositoryProvider).logout();
                  TutorialController.instance.clearSession();
                },
              );
            },
          ),
        ],
      );
      addTearDown(testRouter.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            apiConfigProvider.overrideWithValue(cloudflareConfig),
            userRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp.router(routerConfig: testRouter),
        ),
      );
      await tester.pumpAndSettle();

      // 1-4. Register on RegisterPage -> routes directly to LoginPage without touching Dashboard or Tutorial
      await tester.enterText(find.byKey(const Key('nameField')), 'Petani Baru');
      await tester.enterText(
        find.byKey(const Key('registerEmailField')),
        'baru@example.com',
      );
      await tester.enterText(
        find.byKey(const Key('registerPasswordField')),
        'Password123',
      );
      await tester.enterText(
        find.byKey(const Key('confirmPasswordField')),
        'Password123',
      );
      final checkbox = find.byType(Checkbox);
      await tester.ensureVisible(checkbox);
      await tester.tap(checkbox);
      await tester.pump();

      await tester.ensureVisible(find.byKey(const Key('registerSubmitButton')));
      await tester.tap(find.byKey(const Key('registerSubmitButton')));
      await tester.pumpAndSettle();

      expect(api.registerCallCount, 1);
      expect(repo.isAuthenticated, isFalse);
      expect(dashboardBuildCount, 0);
      expect(find.byKey(const Key('loginButton')), findsOneWidget);
      expect(TutorialController.instance.isRunning, isFalse);
      expect(find.byType(TutorialSpotlightOverlay), findsNothing);

      // Verify TutorialController refuses to start on LoginPage
      await TutorialController.instance.maybeStartFirstTime(
        tester.element(find.byKey(const Key('loginButton'))),
        userId: 'usr_new_1',
      );
      expect(TutorialController.instance.isRunning, isFalse);
      expect(find.byType(TutorialSpotlightOverlay), findsNothing);

      // 5-6. Manual login -> navigates to Dashboard and starts Tutorial for new account
      await tester.enterText(
        find.byKey(const Key('emailField')),
        'baru@example.com',
      );
      await tester.enterText(
        find.byKey(const Key('passwordField')),
        'Password123',
      );
      await tester.ensureVisible(find.byKey(const Key('loginButton')));
      await tester.tap(find.byKey(const Key('loginButton')));
      await tester.pumpAndSettle();

      expect(repo.isAuthenticated, isTrue);
      expect(find.text('DASHBOARD_SCREEN'), findsOneWidget);
      expect(TutorialController.instance.isRunning, isTrue);
      expect(find.byType(TutorialSpotlightOverlay), findsOneWidget);

      // 7. Logout clears TutorialSpotlightOverlay and returns to LoginPage
      await repo.logout();
      await tester.pumpAndSettle();

      expect(repo.isAuthenticated, isFalse);
      expect(TutorialController.instance.isRunning, isFalse);
      expect(find.byType(TutorialSpotlightOverlay), findsNothing);

      // 8. Mark tutorial completed -> re-login does not show tutorial again
      await tutorialStorage.markTutorialCompleted('usr_new_1');
      await repo.login('baru@example.com', 'Password123');
      await tester.pumpAndSettle();

      expect(find.text('DASHBOARD_SCREEN'), findsOneWidget);
      expect(TutorialController.instance.isRunning, isFalse);
      expect(find.byType(TutorialSpotlightOverlay), findsNothing);
    },
  );

  testWidgets(
    'RegisterPage validates password requires >= 8 chars, letter, and digit without truncating on small screens',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: RegisterPage()),
        ),
      );
      await tester.pumpAndSettle();

      const expectedError =
          'Kata sandi minimal 8 karakter dan harus mengandung huruf serta angka.';

      for (final invalid in ['password', 'Password', '12345678']) {
        await tester.enterText(
          find.byKey(const Key('registerPasswordField')),
          invalid,
        );
        await tester.pump();
        final errorFinder = find.text(expectedError);
        expect(errorFinder, findsOneWidget);
        final errorText = tester.widget<Text>(errorFinder);
        expect(errorText.maxLines, greaterThanOrEqualTo(3));
        final renderParagraph = tester.renderObject<RenderParagraph>(errorFinder);
        expect(renderParagraph.didExceedMaxLines, isFalse);
      }

      await tester.enterText(
        find.byKey(const Key('registerPasswordField')),
        'Password123',
      );
      await tester.pump();
      expect(find.text(expectedError), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
