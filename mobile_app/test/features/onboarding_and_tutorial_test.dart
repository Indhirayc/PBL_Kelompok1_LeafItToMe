import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_app/core/providers/database_providers.dart';
import 'package:mobile_app/core/sync/sync_manager.dart';
import 'package:mobile_app/data/models/scan_record_model.dart';
import 'package:mobile_app/data/repositories/scan_repository.dart';
import 'package:mobile_app/features/dashboard/presentation/pages/dashboard_page.dart';
import 'package:mobile_app/features/guide/data/guide_data.dart';
import 'package:mobile_app/features/guide/presentation/pages/daily_care_detail_page.dart';
import 'package:mobile_app/features/guide/presentation/pages/guide_detail_page.dart';
import 'package:mobile_app/features/guide/presentation/pages/guide_list_page.dart';
import 'package:mobile_app/features/guide/presentation/pages/planting_stage_detail_page.dart';
import 'package:mobile_app/features/onboarding/data/onboarding_storage.dart';
import 'package:mobile_app/features/onboarding/presentation/pages/onboarding_page.dart';
import 'package:mobile_app/features/plants/models/plant.dart';
import 'package:mobile_app/features/plants/providers/plant_provider.dart';
import 'package:mobile_app/features/plants/views/plant_list_page.dart';
import 'package:mobile_app/features/profile/presentation/pages/help_and_about_page.dart';
import 'package:mobile_app/features/profile/presentation/pages/profile_page.dart';
import 'package:mobile_app/features/reminders/models/plant_reminder.dart';
import 'package:mobile_app/features/reminders/providers/reminder_provider.dart';
import 'package:mobile_app/features/reminders/views/notification_settings_page.dart';
import 'package:mobile_app/features/reminders/views/reminders_page.dart';
import 'package:mobile_app/features/tutorial/data/tutorial_steps.dart';
import 'package:mobile_app/features/tutorial/data/tutorial_storage.dart';
import 'package:mobile_app/features/tutorial/presentation/controllers/tutorial_controller.dart';

class _TestPlantNotifier extends PlantNotifier {
  _TestPlantNotifier(this._plants);

  final List<Plant> _plants;

  @override
  Future<List<Plant>> build() async => _plants;
}

class _TestUserIdNotifier extends CurrentUserIdNotifier {
  _TestUserIdNotifier(this._uid);

  final String _uid;

  @override
  String build() => _uid;
}

class _TestReminderNotifier extends ReminderNotifier {
  @override
  Future<List<PlantReminder>> build() async => const [];
}

class _TestScanRepo implements ScanRepository {
  @override
  Future<void> deleteScan(String id) async {}

  @override
  Future<int> deleteScanLocally(String id, {String? userId}) async => 0;

  @override
  Future<int> deleteScanPermanently(String id, {String? userId}) async => 0;

  @override
  Future<List<ScanRecordModel>> getScansByPlantId(
    String plantId,
    String userId,
  ) async => [];

  @override
  Future<List<ScanRecordModel>> getUnsyncedScans(String userId) async => [];

  @override
  Future<List<ScanRecordModel>> getUserHistory(String userId) async => [];

  @override
  Future<void> restoreCloudScans(String userId) async {}

  @override
  Future<bool> restoreCloudScansWithResult(String userId) async => true;

  @override
  Future<void> saveScanResult(ScanRecordModel record) async {}

  @override
  Future<SyncBatchResult> triggerSync(String userId) async =>
      const SyncBatchResult(syncedIds: [], failedIds: []);
}

class _MemoryOnboardingStorage extends OnboardingStorage {
  bool seen = false;

  @override
  Future<bool> hasSeenOnboarding() async => seen;

  @override
  Future<void> markOnboardingSeen() async {
    seen = true;
  }
}

class _MemoryTutorialStorage extends TutorialStorage {
  final Set<String> completedUsers = <String>{};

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
  late Directory tempDir;
  late _MemoryOnboardingStorage onboardingStorage;
  late _MemoryTutorialStorage tutorialStorage;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('leafittome_onboard_test_');
    onboardingStorage = _MemoryOnboardingStorage();
    tutorialStorage = _MemoryTutorialStorage();
    TutorialController.instance.dismiss();
    TutorialController.instance.configureForTesting(storage: tutorialStorage);
  });

  tearDown(() async {
    TutorialController.instance.dismiss();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('OnboardingStorage & OnboardingPage', () {
    test('kegagalan membaca storage tidak dianggap sudah selesai', () async {
      final brokenStorage = OnboardingStorage(
        directoryProvider: () async => throw Exception('Storage unreadable'),
      );
      expect(await brokenStorage.hasSeenOnboarding(), isFalse);
    });

    testWidgets(
      'pengguna baru melihat 3 slide, dapat Lanjut hingga Mulai, dan status tersimpan persisten',
      (tester) async {
        final router = GoRouter(
          initialLocation: '/onboarding',
          routes: [
            GoRoute(
              path: '/onboarding',
              name: 'onboarding',
              builder: (_, _) => OnboardingPage(storage: onboardingStorage),
            ),
            GoRoute(
              path: '/login',
              name: 'login',
              builder: (_, _) => const Scaffold(body: Text('LOGIN_SCREEN')),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(MaterialApp.router(routerConfig: router));
        await tester.pumpAndSettle();

        expect(find.text('Kenali Daun Tomatmu'), findsOneWidget);
        expect(find.text('Lanjut'), findsOneWidget);
        expect(find.text('Lewati'), findsOneWidget);

        await tester.tap(find.byKey(const Key('onboardingPrimaryButton')));
        await tester.pumpAndSettle();
        expect(find.text('Rawat dengan Langkah Tepat'), findsOneWidget);

        await tester.tap(find.byKey(const Key('onboardingPrimaryButton')));
        await tester.pumpAndSettle();
        expect(find.text('Simpan Cerita Tanamanmu'), findsOneWidget);
        expect(find.text('Mulai'), findsOneWidget);

        await tester.tap(find.byKey(const Key('onboardingPrimaryButton')));
        await tester.pumpAndSettle();

        expect(find.text('LOGIN_SCREEN'), findsOneWidget);
        expect(await onboardingStorage.hasSeenOnboarding(), isTrue);

        // Re-opening onboarding without active session still displays OnboardingPage
        final router2 = GoRouter(
          initialLocation: '/onboarding',
          routes: [
            GoRoute(
              path: '/onboarding',
              name: 'onboarding',
              builder: (_, _) => OnboardingPage(storage: onboardingStorage),
            ),
            GoRoute(
              path: '/login',
              name: 'login',
              builder: (_, _) => const Scaffold(body: Text('LOGIN_SCREEN')),
            ),
          ],
        );
        addTearDown(router2.dispose);
        await tester.pumpWidget(MaterialApp.router(routerConfig: router2));
        await tester.pumpAndSettle();
        expect(find.text('Kenali Daun Tomatmu'), findsOneWidget);
        await tester.tap(find.byKey(const Key('onboardingSkipButton')));
        await tester.pumpAndSettle();
        expect(find.text('LOGIN_SCREEN'), findsOneWidget);
      },
    );

    testWidgets('tombol Lewati langsung menyelesaikan onboarding', (tester) async {
      final router = GoRouter(
        initialLocation: '/onboarding',
        routes: [
          GoRoute(
            path: '/onboarding',
            name: 'onboarding',
            builder: (_, _) => OnboardingPage(storage: onboardingStorage),
          ),
          GoRoute(
            path: '/login',
            name: 'login',
            builder: (_, _) => const Scaffold(body: Text('LOGIN_SCREEN')),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('onboardingSkipButton')));
      await tester.pumpAndSettle();

      expect(find.text('LOGIN_SCREEN'), findsOneWidget);
      expect(await onboardingStorage.hasSeenOnboarding(), isTrue);
    });
  });

  group('TutorialStorage & Interactive App Tutorial', () {
    test('status tutorial terpisah per akun dan bertahan setelah logout', () async {
      final diskTutorialStorage = TutorialStorage(
        directoryProvider: () async => tempDir.path,
      );
      expect(await diskTutorialStorage.hasCompletedTutorial('uid-A'), isFalse);
      expect(await diskTutorialStorage.hasCompletedTutorial('uid-B'), isFalse);

      await diskTutorialStorage.markTutorialCompleted('uid-A');

      expect(await diskTutorialStorage.hasCompletedTutorial('uid-A'), isTrue);
      expect(await diskTutorialStorage.hasCompletedTutorial('uid-B'), isFalse);
    });

    testWidgets(
      'tutorial muncul saat login pertama, mendukung Sebelumnya/Selanjutnya/multi-halaman, dan tidak muncul ulang setelah selesai',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final router = GoRouter(
          initialLocation: '/home',
          routes: [
            GoRoute(
              path: '/home',
              name: 'home',
              builder: (_, _) => const DashboardPage(),
            ),
            GoRoute(
              path: '/plants',
              name: 'plants',
              builder: (_, _) => const PlantListPage(),
            ),
            GoRoute(
              path: '/guides',
              name: 'guides',
              builder: (_, _) => const GuideListPage(),
            ),
            GoRoute(
              path: '/guides/detail',
              name: 'guide-detail',
              builder: (_, state) => GuideDetailPage(
                initialTabIndex: state.extra is int ? state.extra! as int : 0,
              ),
            ),
            GoRoute(
              path: '/guides/planting-stage-detail',
              name: 'planting-stage-detail',
              builder: (_, state) => PlantingStageDetailPage(
                stage: state.extra is PlantingStageModel
                    ? state.extra! as PlantingStageModel
                    : GuideData.plantingStages.first,
              ),
            ),
            GoRoute(
              path: '/guides/daily-care-detail',
              name: 'daily-care-detail',
              builder: (_, state) => DailyCareDetailPage(
                care: state.extra is DailyCareModel
                    ? state.extra! as DailyCareModel
                    : GuideData.dailyCares.first,
              ),
            ),
            GoRoute(
              path: '/reminders',
              name: 'reminders',
              builder: (_, _) => const RemindersPage(),
            ),
            GoRoute(
              path: '/notification-settings',
              name: 'notification-settings',
              builder: (_, _) => const NotificationSettingsPage(),
            ),
            GoRoute(
              path: '/profile',
              name: 'profile',
              builder: (_, _) => const ProfilePage(),
            ),
            GoRoute(
              path: '/help-about',
              name: 'help-about',
              builder: (_, _) => const HelpAndAboutPage(),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserIdProvider.overrideWith(() => _TestUserIdNotifier('uid-A')),
              plantProvider.overrideWith(() => _TestPlantNotifier(const [])),
              reminderProvider.overrideWith(_TestReminderNotifier.new),
              scanRepositoryProvider.overrideWithValue(_TestScanRepo()),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        expect(kTutorialSteps, hasLength(7));

        // Step 1: Dashboard
        expect(find.byKey(const Key('tutorialCard')), findsOneWidget);
        expect(find.text('Langkah 1 dari 7'), findsOneWidget);
        expect(find.text('Dashboard'), findsAtLeastNWidgets(1));

        // Step 2: Tanamanku
        await tester.tap(find.byKey(const Key('tutorialNextButton')));
        await tester.pumpAndSettle();
        expect(find.text('Langkah 2 dari 7'), findsOneWidget);
        expect(find.text('Tanamanku'), findsAtLeastNWidgets(1));

        // Previous back to Step 1
        await tester.tap(find.byKey(const Key('tutorialPrevButton')));
        await tester.pumpAndSettle();
        expect(find.text('Langkah 1 dari 7'), findsOneWidget);

        // Step 2 -> 3: Pemeriksaan Tanaman (empty plants fallback)
        await tester.tap(find.byKey(const Key('tutorialNextButton')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('tutorialNextButton')));
        await tester.pumpAndSettle();
        expect(find.text('Langkah 3 dari 7'), findsOneWidget);
        expect(find.text('Pemeriksaan Tanaman'), findsOneWidget);

        // Step 4: Panduan
        await tester.tap(find.byKey(const Key('tutorialNextButton')));
        await tester.pumpAndSettle();
        expect(find.text('Langkah 4 dari 7'), findsOneWidget);
        expect(find.text('Panduan'), findsAtLeastNWidgets(1));

        // Step 5: Pengingat dan Jadwal Perawatan
        await tester.tap(find.byKey(const Key('tutorialNextButton')));
        await tester.pumpAndSettle();
        expect(find.text('Langkah 5 dari 7'), findsOneWidget);
        expect(find.text('Pengingat dan Jadwal Perawatan'), findsOneWidget);

        // Step 6: Profil dan Pengaturan Aplikasi
        await tester.tap(find.byKey(const Key('tutorialNextButton')));
        await tester.pumpAndSettle();
        expect(find.text('Langkah 6 dari 7'), findsOneWidget);
        expect(find.text('Profil dan Pengaturan Aplikasi'), findsOneWidget);

        // Step 7: Penutup — Selesai
        await tester.tap(find.byKey(const Key('tutorialNextButton')));
        await tester.pumpAndSettle();
        expect(find.text('Langkah 7 dari 7'), findsOneWidget);
        expect(find.text('Siap Menggunakan LeafItToMe!'), findsOneWidget);
        expect(find.text('Mulai Menggunakan Aplikasi'), findsOneWidget);

        // Finish tutorial
        await tester.tap(find.byKey(const Key('tutorialNextButton')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('tutorialCard')), findsNothing);
        expect(await tutorialStorage.hasCompletedTutorial('uid-A'), isTrue);

        // Simulate logout + re-login as uid-A: tutorial does NOT reappear
        TutorialController.instance.clearSession();
        router.goNamed('home');
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('tutorialCard')), findsNothing);

        // Replay manually from ProfilePage -> Bantuan & Tentang -> Tutorial Penggunaan
        router.goNamed('profile');
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(find.text('Bantuan & Tentang'), 200);
        await tester.tap(find.text('Bantuan & Tentang'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Tutorial Penggunaan'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('tutorialCard')), findsOneWidget);
        expect(find.text('Langkah 1 dari ${kTutorialSteps.length}'), findsOneWidget);

        // Skip tutorial
        await tester.tap(find.byKey(const Key('tutorialSkipButton')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('tutorialCard')), findsNothing);
      },
    );

    testWidgets(
      'menutup aplikasi sebelum tutorial selesai tidak menandai tutorial sebagai selesai',
      (tester) async {
        final router = GoRouter(
          initialLocation: '/home',
          routes: [
            GoRoute(
              path: '/home',
              name: 'home',
              builder: (_, _) => const DashboardPage(),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserIdProvider.overrideWith(() => _TestUserIdNotifier('uid-mid')),
              plantProvider.overrideWith(() => _TestPlantNotifier(const [])),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('tutorialCard')), findsOneWidget);
        // Simulate app closed without tapping Skip or Finish
        TutorialController.instance.dismiss();
        expect(await tutorialStorage.hasCompletedTutorial('uid-mid'), isFalse);
      },
    );
  });
}
