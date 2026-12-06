import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_app/app/router/app_router.dart';
import 'package:mobile_app/app/theme/app_theme.dart';
import 'package:mobile_app/app/theme/theme_provider.dart';
import 'package:mobile_app/features/onboarding/data/onboarding_storage.dart';
import 'package:mobile_app/features/onboarding/presentation/pages/onboarding_page.dart';
import 'package:mobile_app/features/splash/presentation/pages/splash_page.dart';

class _MemoryOnboardingStorage extends OnboardingStorage {
  _MemoryOnboardingStorage({this.seen = false});

  bool seen;

  @override
  Future<bool> hasSeenOnboarding() async => seen;

  @override
  Future<void> markOnboardingSeen() async {
    seen = true;
  }
}

GoRouter _buildStartupTestRouter({
  required OnboardingStorage storage,
  Future<void> Function()? ensureFirebaseInitialized,
  required bool Function() isLoggedInChecker,
  Duration minDuration = const Duration(milliseconds: 120),
}) {
  return GoRouter(
    initialLocation: '/splash',
    routes: [
      GoRoute(
        path: '/splash',
        name: 'splash',
        builder: (_, _) => SplashPage(
          onboardingStorage: storage,
          ensureFirebaseInitialized: ensureFirebaseInitialized ?? () async {},
          isLoggedInChecker: isLoggedInChecker,
          minimumDisplayDuration: minDuration,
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
        builder: (_, _) => const Scaffold(body: Text('DASHBOARD_PAGE')),
      ),
    ],
  );
}

void main() {
  test('AppRouter initialLocation mengarah ke /splash terlebih dahulu', () {
    expect(
      AppRouter.router.routeInformationProvider.value.uri.path,
      '/splash',
    );
  });

  group('Alur Pembukaan Aplikasi melalui SplashPage', () {
    testWidgets(
      'pengguna baru melihat Splash Screen dulu, lalu Onboarding, lalu Login tanpa Splash berulang',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final storage = _MemoryOnboardingStorage(seen: false);
        final router = _buildStartupTestRouter(
          storage: storage,
          isLoggedInChecker: () => false,
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(MaterialApp.router(routerConfig: router));
        await tester.pump();

        // Splash Screen wajib tampil lebih dulu
        expect(find.text('LeafItToMe'), findsOneWidget);
        expect(find.text('Kenali Daunnya, Jaga Tanamannya'), findsOneWidget);
        expect(find.text('Memuat...'), findsOneWidget);

        await tester.pump(const Duration(milliseconds: 160));
        await tester.pumpAndSettle();

        // Diarahkan ke Onboarding
        expect(find.text('Kenali Daun Tomatmu'), findsOneWidget);

        // Selesaikan onboarding lewat tombol Lewati -> langsung Login (bukan Splash ulang)
        await tester.tap(find.byKey(const Key('onboardingSkipButton')));
        await tester.pumpAndSettle();

        expect(find.text('LOGIN_PAGE'), findsOneWidget);
        expect(await storage.hasSeenOnboarding(), isTrue);
      },
    );

    testWidgets(
      'pengguna lama yang belum login (atau setelah logout) tetap melihat Splash Screen lalu Onboarding sebelum Login',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final storage = _MemoryOnboardingStorage(seen: true);
        final router = _buildStartupTestRouter(
          storage: storage,
          isLoggedInChecker: () => false,
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(MaterialApp.router(routerConfig: router));
        await tester.pump();

        expect(find.text('LeafItToMe'), findsOneWidget);

        await tester.pump(const Duration(milliseconds: 160));
        await tester.pumpAndSettle();

        expect(find.text('Kenali Daun Tomatmu'), findsOneWidget);

        await tester.tap(find.byKey(const Key('onboardingSkipButton')));
        await tester.pumpAndSettle();

        expect(find.text('LOGIN_PAGE'), findsOneWidget);
      },
    );

    testWidgets(
      'pengguna dengan session login valid melihat Splash Screen lalu langsung ke Dashboard',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final storage = _MemoryOnboardingStorage(seen: true);
        final router = _buildStartupTestRouter(
          storage: storage,
          isLoggedInChecker: () => true,
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(MaterialApp.router(routerConfig: router));
        await tester.pump();

        expect(find.text('LeafItToMe'), findsOneWidget);

        await tester.pump(const Duration(milliseconds: 160));
        await tester.pumpAndSettle();

        expect(find.text('DASHBOARD_PAGE'), findsOneWidget);
      },
    );

    testWidgets(
      'menunggu inisialisasi Firebase yang lambat sebelum navigasi dan tetap aman saat gagal',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final initCompleter = Completer<void>();
        final storage = _MemoryOnboardingStorage(seen: true);
        final router = _buildStartupTestRouter(
          storage: storage,
          minDuration: const Duration(milliseconds: 50),
          ensureFirebaseInitialized: () => initCompleter.future,
          isLoggedInChecker: () => false,
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(MaterialApp.router(routerConfig: router));
        await tester.pump(const Duration(milliseconds: 100));

        // Masih di Splash Screen selama Firebase belum selesai inisialisasi
        expect(find.text('LeafItToMe'), findsOneWidget);
        expect(find.text('LOGIN_PAGE'), findsNothing);

        // Simulasikan Firebase gagal diinisialisasi
        initCompleter.completeError(Exception('Firebase init failed'));
        await tester.pumpAndSettle();

        // Tetap aman diarahkan ke Onboarding tanpa crash, lalu ke Login
        expect(find.text('Kenali Daun Tomatmu'), findsOneWidget);
        await tester.tap(find.byKey(const Key('onboardingSkipButton')));
        await tester.pumpAndSettle();

        expect(find.text('LOGIN_PAGE'), findsOneWidget);
      },
    );

    testWidgets('SplashPage menyesuaikan Light Mode dan Dark Mode', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: ThemeMode.dark,
          home: SplashPage(
            onboardingStorage: _MemoryOnboardingStorage(seen: true),
            ensureFirebaseInitialized: () async {},
            isLoggedInChecker: () => false,
          ),
        ),
      );
      await tester.pump();

      final titleDark = tester.widget<Text>(find.text('LeafItToMe'));
      expect(titleDark.style?.color, const Color(0xFF34A853));

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: ThemeMode.light,
          home: SplashPage(
            onboardingStorage: _MemoryOnboardingStorage(seen: true),
            ensureFirebaseInitialized: () async {},
            isLoggedInChecker: () => false,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));

      final titleLight = tester.widget<Text>(find.text('LeafItToMe'));
      expect(titleLight.style?.color, const Color(0xFF0F402B));

      // Dispose sebelum timer selesai tidak menimbulkan error
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets(
      'ThemeModeNotifier.preloadTheme memuat dark/system sebelum frame pertama dan aman saat storage gagal',
      (tester) async {
        // 1. Preload dark theme sebelum widget dibangun
        final darkMode = await ThemeModeNotifier.preloadTheme(
          reader: () async => 'dark',
        );
        expect(darkMode, ThemeMode.dark);
        expect(ThemeModeNotifier.initialMode, ThemeMode.dark);

        await tester.pumpWidget(
          ProviderScope(
            child: Consumer(
              builder: (context, ref, _) {
                return MaterialApp(
                  theme: AppTheme.light,
                  darkTheme: AppTheme.dark,
                  themeMode: ref.watch(themeModeProvider),
                  home: SplashPage(
                    onboardingStorage: _MemoryOnboardingStorage(seen: true),
                    ensureFirebaseInitialized: () async {},
                    isLoggedInChecker: () => false,
                  ),
                );
              },
            ),
          ),
        );
        await tester.pump();

        // Langsung Dark Mode pada frame pertama tanpa kilatan Light Mode
        final titleDark = tester.widget<Text>(find.text('LeafItToMe'));
        expect(titleDark.style?.color, const Color(0xFF34A853));

        // 2. Preload system mode
        final systemMode = await ThemeModeNotifier.preloadTheme(
          reader: () async => 'system',
        );
        expect(systemMode, ThemeMode.system);

        // 3. Fallback aman bila pembacaan storage gagal
        ThemeModeNotifier.initialMode = ThemeMode.light;
        final fallbackMode = await ThemeModeNotifier.preloadTheme(
          reader: () async => throw Exception('DB error'),
        );
        expect(fallbackMode, ThemeMode.light);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  });
}
