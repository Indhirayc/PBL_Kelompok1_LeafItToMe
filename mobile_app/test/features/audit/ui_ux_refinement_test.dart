import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_app/app/theme/app_colors.dart';
import 'package:mobile_app/app/theme/app_theme.dart';
import 'package:mobile_app/app/theme/theme_provider.dart';
import 'package:mobile_app/core/providers/database_providers.dart';
import 'package:mobile_app/core/services/tflite_service.dart';
import 'package:mobile_app/core/utils/auth_error_mapper.dart';
import 'package:mobile_app/core/widgets/app_feedback.dart';
import 'package:mobile_app/core/widgets/main_bottom_navigation.dart';
import 'package:mobile_app/data/datasources/local/app_database.dart';
import 'package:mobile_app/features/auth/presentation/pages/forgot_password_page.dart';
import 'package:mobile_app/features/auth/presentation/pages/login_page.dart';
import 'package:mobile_app/features/auth/presentation/pages/register_page.dart';
import 'package:mobile_app/features/dashboard/presentation/pages/dashboard_page.dart';
import 'package:mobile_app/features/detection/presentation/pages/data_inspection_page.dart';
import 'package:mobile_app/features/detection/presentation/pages/detection_result_page.dart';
import 'package:mobile_app/features/detection/presentation/pages/photo_preview_page.dart';
import 'package:mobile_app/features/detection/presentation/pages/photo_source_page.dart';
import 'package:mobile_app/features/guide/data/guide_data.dart';
import 'package:mobile_app/features/guide/presentation/pages/daily_care_detail_page.dart';
import 'package:mobile_app/features/guide/presentation/pages/disease_detail_page.dart';
import 'package:mobile_app/features/guide/presentation/pages/guide_detail_page.dart';
import 'package:mobile_app/features/guide/presentation/pages/guide_list_page.dart';
import 'package:mobile_app/features/guide/presentation/pages/planting_stage_detail_page.dart';
import 'package:mobile_app/features/history/data/history_data.dart';
import 'package:mobile_app/features/history/views/history_page.dart';
import 'package:mobile_app/features/history/views/treatment_recommendation_page.dart';
import 'package:mobile_app/features/plants/models/plant.dart';
import 'package:mobile_app/features/plants/providers/plant_provider.dart';
import 'package:mobile_app/features/plants/views/add_plant_page.dart';
import 'package:mobile_app/features/plants/views/plant_list_page.dart';
import 'package:mobile_app/features/profile/presentation/pages/about_page.dart';
import 'package:mobile_app/features/profile/presentation/pages/change_password_page.dart';
import 'package:mobile_app/features/profile/presentation/pages/help_faq_page.dart';
import 'package:mobile_app/features/profile/presentation/pages/personal_information_page.dart';
import 'package:mobile_app/features/profile/presentation/pages/profile_page.dart';
import 'package:mobile_app/features/reminders/models/plant_reminder.dart';
import 'package:mobile_app/features/reminders/providers/reminder_provider.dart';
import 'package:mobile_app/features/reminders/views/notification_settings_page.dart';
import 'package:mobile_app/features/reminders/views/reminder_form_page.dart';
import 'package:mobile_app/features/reminders/views/reminders_page.dart';
import 'package:mobile_app/features/splash/presentation/pages/splash_page.dart';
import 'package:mobile_app/features/sync/views/sync_status_page.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _InMemoryMetaDatabase extends AppDatabase {
  _InMemoryMetaDatabase()
    : super.forTesting(
        databaseFactory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );

  final Map<String, String> _meta = {};

  @override
  Future<String?> getMetaValue(String key) async => _meta[key];

  @override
  Future<void> setMetaValue(String key, String value) async {
    _meta[key] = value;
  }
}

class _DarkTestPlantNotifier extends PlantNotifier {
  @override
  Future<List<Plant>> build() async => const [];
}

class _DarkTestReminderNotifier extends ReminderNotifier {
  @override
  Future<List<PlantReminder>> build() async => const [];
}

void main() {
  group('AuthErrorMapper', () {
    test('maps FirebaseAuthException codes to clear Indonesian messages', () {
      expect(
        AuthErrorMapper.message(
          FirebaseAuthException(code: 'user-not-found'),
          action: AuthAction.login,
        ),
        contains('belum terdaftar'),
      );
      expect(
        AuthErrorMapper.message(
          FirebaseAuthException(code: 'invalid-credential'),
          action: AuthAction.login,
        ),
        contains('Akun belum terdaftar atau kata sandi tidak sesuai'),
      );
      expect(
        AuthErrorMapper.message(
          FirebaseAuthException(code: 'wrong-password'),
          action: AuthAction.login,
        ),
        contains('tidak sesuai'),
      );
      expect(
        AuthErrorMapper.message(
          FirebaseAuthException(code: 'invalid-email'),
          action: AuthAction.register,
        ),
        'Format email tidak valid.',
      );
      expect(
        AuthErrorMapper.message(
          FirebaseAuthException(code: 'weak-password'),
          action: AuthAction.register,
        ),
        contains('terlalu pendek'),
      );
      expect(
        AuthErrorMapper.message(
          FirebaseAuthException(code: 'network-request-failed'),
          action: AuthAction.login,
        ),
        contains('Koneksi internet bermasalah'),
      );
      expect(
        AuthErrorMapper.message(
          Exception('RAW_INTERNAL_STACK_123'),
          action: AuthAction.login,
        ),
        isNot(contains('RAW_INTERNAL_STACK_123')),
      );
    });
  });

  group('GuideData Cara Menanam & Perawatan Harian', () {
    test('8 planting stages and 7 daily care categories are complete', () {
      expect(GuideData.plantingStages, hasLength(8));
      for (final stage in GuideData.plantingStages) {
        expect(stage.toolsAndMaterials, isNotEmpty);
        expect(stage.steps, isNotEmpty);
        expect(stage.tips, isNotEmpty);
        expect(stage.mistakesToAvoid, isNotEmpty);
        expect(stage.needs, isNotEmpty);
        for (final need in stage.needs) {
          expect(need.shopeeSearchUri.scheme, 'https');
          expect(need.tokopediaSearchUri.scheme, 'https');
        }
      }

      expect(GuideData.dailyCares, hasLength(7));
      for (final care in GuideData.dailyCares) {
        expect(care.purpose, isNotEmpty);
        expect(care.frequency, isNotEmpty);
        expect(care.steps, isNotEmpty);
        expect(care.toolsAndMaterials, isNotEmpty);
        expect(care.tips, isNotEmpty);
        expect(care.avoidances, isNotEmpty);
        expect(care.marketplaceNeed.shopeeSearchUri.scheme, 'https');
      }

      expect(ReminderType.fromDailyCareId('penyiraman'), ReminderType.watering);
      expect(ReminderType.fromDailyCareId('pemupukan'), ReminderType.fertilizing);
      expect(ReminderType.fromDailyCareId('pemangkasan'), ReminderType.pruning);
      expect(
        ReminderType.fromDailyCareId('pemeriksaan-daun'),
        ReminderType.inspection,
      );
      expect(
        ReminderType.fromDailyCareId('pengendalian-hama'),
        ReminderType.pestControl,
      );

      // Verify distinctness & existence of every guide asset image
      final stageImages = GuideData.plantingStages
          .map((s) => s.imageAssetPath)
          .whereType<String>()
          .toList();
      expect(stageImages, hasLength(8));
      expect(stageImages.toSet(), hasLength(8));

      final careImages = GuideData.dailyCares
          .map((c) => c.imageAssetPath)
          .whereType<String>()
          .toList();
      expect(careImages, hasLength(7));
      expect(careImages.toSet(), hasLength(7));
      expect(careImages.contains('assets/images/bacterial_spot.jpg'), isFalse);

      final allAssetPaths = <String>{
        ...stageImages,
        ...careImages,
        ...GuideData.tools.map((t) => t.imageAssetPath).whereType<String>(),
        ...GuideData.diseases.map((d) => d.imageAssetPath),
      };
      for (final assetPath in allAssetPaths) {
        expect(File(assetPath).existsSync(), isTrue, reason: '$assetPath missing');
      }
    });

    testWidgets('PlantingStageDetailPage renders single marketplace button without Tokopedia', (
      tester,
    ) async {
      final stage = GuideData.plantingStages.first;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: PlantingStageDetailPage(stage: stage),
        ),
      );

      expect(find.text('Tahap 1: ${stage.title}'), findsOneWidget);
      expect(find.text('Kebutuhan pada Tahap Ini'), findsOneWidget);
      expect(
        find.text('Lihat di Marketplace'),
        findsNWidgets(stage.needs.length),
      );
      expect(find.text('Tokopedia'), findsNothing);
    });

    testWidgets('DailyCareDetailPage renders full care details and single marketplace button', (
      tester,
    ) async {
      final care = GuideData.dailyCares.first;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: DailyCareDetailPage(care: care),
        ),
      );

      expect(find.text(care.title), findsAtLeastNWidgets(1));
      expect(find.text('Tujuan Perawatan'), findsOneWidget);
      expect(find.text('Hal yang Harus Dihindari'), findsOneWidget);
      expect(find.text('Lihat di Marketplace'), findsOneWidget);
      expect(find.text('Tokopedia'), findsNothing);
      expect(find.text('Buat Pengingat'), findsNothing);
    });
  });

  group('ThemeModeNotifier & AppTheme', () {
    test('persists ThemeMode across container rebuilds', () async {
      final fakeDb = _InMemoryMetaDatabase();
      ThemeModeNotifier.initialMode = ThemeMode.light;

      final container1 = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(fakeDb)],
      );
      await container1.read(themeModeProvider.notifier).setThemeMode(
        ThemeMode.dark,
      );
      expect(container1.read(themeModeProvider), ThemeMode.dark);
      container1.dispose();

      final container2 = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(fakeDb)],
      );
      addTearDown(container2.dispose);
      container2.read(themeModeProvider);
      await Future<void>.delayed(Duration.zero);
      expect(container2.read(themeModeProvider), ThemeMode.dark);
      expect(AppTheme.dark.brightness, Brightness.dark);
    });
  });

  group('Profile & Password & BottomNav & Feedback UI', () {
    testWidgets('PersonalInformationPage hides phone number input field', (
      tester,
    ) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: PersonalInformationPage()),
        ),
      );

      expect(find.text('Nama Lengkap'), findsOneWidget);
      expect(find.text('Email'), findsOneWidget);
      expect(find.text('Nomor Telepon'), findsNothing);
    });

    testWidgets('ChangePasswordPage validates mismatched confirmation', (
      tester,
    ) async {
      await tester.pumpWidget(const MaterialApp(home: ChangePasswordPage()));

      const ruleWarning =
          'Kata sandi harus minimal 8 karakter dan mengandung kombinasi huruf dan angka.';
      expect(find.text('Minimal 8 karakter'), findsNothing);
      expect(
        find.text('Mengandung kombinasi huruf dan angka'),
        findsNothing,
      );
      expect(find.text(ruleWarning), findsNothing);

      await tester.enterText(
        find.byKey(const Key('currentPasswordField')),
        'OldPass123',
      );
      await tester.enterText(
        find.byKey(const Key('newPasswordField')),
        'lemah',
      );
      await tester.pump();
      expect(find.text(ruleWarning), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('newPasswordField')),
        'NewPass123',
      );
      await tester.pump();
      expect(find.text(ruleWarning), findsNothing);

      await tester.enterText(
        find.byKey(const Key('confirmNewPasswordField')),
        'Different123',
      );
      await tester.ensureVisible(find.byKey(const Key('savePasswordButton')));
      await tester.tap(find.byKey(const Key('savePasswordButton')));
      await tester.pumpAndSettle();

      expect(
        find.text('Konfirmasi kata sandi baru tidak sama'),
        findsOneWidget,
      );
    });

    testWidgets('MainBottomNavigation renders floating pill in Light/Dark Mode, small phones, tablets, and GoRouter', (
      tester,
    ) async {
      for (final size in const [Size(320, 640), Size(900, 1024)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          final router = GoRouter(
            initialLocation: '/',
            routes: [
              GoRoute(
                path: '/',
                name: 'home',
                builder: (context, state) => const Scaffold(
                  bottomNavigationBar: MainBottomNavigation(currentIndex: 0),
                ),
              ),
              GoRoute(
                path: '/guides',
                name: 'guides',
                builder: (context, state) => const Scaffold(
                  bottomNavigationBar: MainBottomNavigation(currentIndex: 1),
                ),
              ),
              GoRoute(
                path: '/plants',
                name: 'plants',
                builder: (context, state) => const Scaffold(
                  bottomNavigationBar: MainBottomNavigation(currentIndex: 2),
                ),
              ),
              GoRoute(
                path: '/profile',
                name: 'profile',
                builder: (context, state) => const Scaffold(
                  bottomNavigationBar: MainBottomNavigation(currentIndex: 3),
                ),
              ),
            ],
          );

          await tester.pumpWidget(
            MaterialApp.router(
              theme: theme,
              routerConfig: router,
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.byKey(const Key('floatingBottomNavDock')), findsOneWidget);
          expect(find.byKey(const Key('bottomNavActivePill')), findsOneWidget);
          expect(find.text('Beranda'), findsOneWidget);
          expect(find.text('Panduan'), findsOneWidget);
          expect(find.text('Tanamanku'), findsOneWidget);
          expect(find.text('Profil'), findsOneWidget);

          await tester.tap(find.text('Panduan'));
          await tester.pumpAndSettle();
          expect(router.routeInformationProvider.value.uri.path, '/guides');

          await tester.tap(find.text('Tanamanku'));
          await tester.pumpAndSettle();
          expect(router.routeInformationProvider.value.uri.path, '/plants');
          final tanamankuStyle = tester.widget<AnimatedDefaultTextStyle>(
            find.ancestor(
              of: find.text('Tanamanku'),
              matching: find.byType(AnimatedDefaultTextStyle),
            ).first,
          );
          expect(tanamankuStyle.style.color, const Color(0xFFE53935));

          await tester.tap(find.text('Profil'));
          await tester.pumpAndSettle();
          expect(router.routeInformationProvider.value.uri.path, '/profile');
          final profilStyle = tester.widget<AnimatedDefaultTextStyle>(
            find.ancestor(
              of: find.text('Profil'),
              matching: find.byType(AnimatedDefaultTextStyle),
            ).first,
          );
          expect(profilStyle.style.color, theme.colorScheme.primary);
        }
      }
      addTearDown(tester.view.resetPhysicalSize);
    });

    testWidgets('AppFeedback shows snackbar and confirmation dialog', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  ElevatedButton(
                    onPressed: () =>
                        AppFeedback.showSuccess(context, 'Data berhasil disimpan'),
                    child: const Text('Trigger Snack'),
                  ),
                  ElevatedButton(
                    onPressed: () => AppFeedback.confirm(
                      context,
                      title: 'Hapus?',
                      message: 'Yakin ingin menghapus?',
                      isDestructive: true,
                    ),
                    child: const Text('Trigger Confirm'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Trigger Snack'));
      await tester.pumpAndSettle();
      expect(find.text('Data berhasil disimpan'), findsOneWidget);

      await tester.tap(find.text('Trigger Confirm'));
      await tester.pumpAndSettle();
      expect(find.text('Hapus?'), findsOneWidget);
      expect(find.text('Yakin ingin menghapus?'), findsOneWidget);
    });

    testWidgets('All major pages render with Light Mode and Dark Mode (#101A15) without exceptions', (
      tester,
    ) async {
      final pages = <Widget>[
        const LoginPage(),
        const RegisterPage(),
        const ForgotPasswordPage(),
        const DashboardPage(),
        const PlantListPage(),
        const AddPlantPage(),
        const GuideListPage(),
        const GuideDetailPage(),
        PlantingStageDetailPage(stage: GuideData.plantingStages.first),
        DailyCareDetailPage(care: GuideData.dailyCares.first),
        const HistoryPage(),
        const ProfilePage(),
        const PersonalInformationPage(),
        const ChangePasswordPage(),
        const AboutPage(),
        const HelpFaqPage(),
        const RemindersPage(),
        const ReminderFormPage(),
        const NotificationSettingsPage(),
        const SyncStatusPage(),
      ];

      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        for (final page in pages) {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                plantProvider.overrideWith(_DarkTestPlantNotifier.new),
                reminderProvider.overrideWith(_DarkTestReminderNotifier.new),
                plantActivityStatsProvider.overrideWith(
                  (ref) async => PlantActivityStats.empty,
                ),
              ],
              child: MaterialApp(
                theme: AppTheme.light,
                darkTheme: AppTheme.dark,
                themeMode: mode,
                home: page,
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
          if (mode == ThemeMode.dark) {
            expect(
              scaffold.backgroundColor,
              AppColors.darkBackground,
              reason: '${page.runtimeType} should use darkBackground #101A15',
            );
          } else {
            expect(
              scaffold.backgroundColor,
              isNot(AppColors.darkBackground),
              reason: '${page.runtimeType} should use Light Mode background',
            );
          }
        }
      }
    });

    testWidgets('SplashPage uses dark mode background asset when ThemeMode.dark is active', (
      tester,
    ) async {
      final router = GoRouter(
        initialLocation: '/splash',
        routes: [
          GoRoute(
            path: '/splash',
            name: 'splash',
            builder: (context, state) => const SplashPage(),
          ),
          GoRoute(
            path: '/login',
            name: 'login',
            builder: (context, state) => const Scaffold(),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        MaterialApp.router(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: ThemeMode.dark,
          routerConfig: router,
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      final bgImage = tester.widget<Image>(
        find.byWidgetPredicate(
          (w) =>
              w is Image &&
              w.image is AssetImage &&
              (w.image as AssetImage).assetName.contains('splash_background'),
        ),
      );
      expect(
        (bgImage.image as AssetImage).assetName,
        'assets/images/splash/splash_background_dark.png',
      );

      // Advance past the 3s splash timer cleanly
      await tester.pump(const Duration(seconds: 3));
    });

    test('AppTheme.dark menerapkan palet baru multi-surface dan aksen harmonis tanpa mengubah Light Mode', () {
      expect(AppTheme.dark.scaffoldBackgroundColor, const Color(0xFF101A18));
      expect(AppTheme.dark.colorScheme.surface, const Color(0xFF202E29));
      expect(
        AppTheme.dark.colorScheme.surfaceContainerLow,
        const Color(0xFF17231F),
      );
      expect(
        AppTheme.dark.colorScheme.surfaceContainerHigh,
        const Color(0xFF283A33),
      );
      expect(AppTheme.dark.colorScheme.primary, const Color(0xFF76C893));
      expect(AppTheme.dark.colorScheme.secondary, const Color(0xFF55B7AE));
      expect(AppTheme.dark.colorScheme.tertiary, const Color(0xFFE6B76B));
      expect(AppTheme.dark.colorScheme.outlineVariant, const Color(0xFF35483F));

      // Light Mode menggunakan palet harmonis baru
      expect(AppTheme.light.scaffoldBackgroundColor, const Color(0xFFF6FAF6));
      expect(
        AppTheme.light.colorScheme.surfaceContainerLow,
        const Color(0xFFEEF5EF),
      );
      expect(
        AppTheme.light.colorScheme.surfaceContainerHigh,
        const Color(0xFFEAF2EC),
      );
      expect(AppTheme.light.colorScheme.primary, const Color(0xFF2F7D4A));
      expect(AppTheme.light.colorScheme.secondary, const Color(0xFF2F9088));
      expect(AppTheme.light.colorScheme.tertiary, const Color(0xFFB7791F));
      expect(
        AppTheme.light.colorScheme.outlineVariant,
        const Color(0xFFDCE7DE),
      );
    });

    testWidgets(
      'Header 7 halaman pemeriksaan, penanganan, riwayat, & sinkronisasi identik dengan Detail Penyakit di Light & Dark Mode',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        const plant = InspectionPlant(
          name: 'Tomat Cherry',
          id: 'P-1',
          location: 'Kebun',
        );
        final draft = InspectionDraft(
          plant: plant,
          inspectionDate: DateTime(2026, 6, 1, 9, 0),
          note: '',
        );
        final selection = InspectionPhotoSelection(
          draft: draft,
          source: 'galeri',
          predictionResult: const PredictionResult(
            label: 'Early_Blight',
            confidence: 0.91,
            allScores: {'Early_Blight': 0.91},
          ),
        );
        final historyRecord = HistoryRecord(
          id: 'H-HDR-1',
          plantId: 'P-1',
          plantName: 'Tomat Cherry',
          diseaseName: 'Early_Blight',
          latinName: 'Alternaria solani',
          date: DateTime(2026, 6, 1, 9, 0),
          accuracy: 91,
          isHealthy: false,
          note: '',
        );

        final targetPages = <(String, Widget)>[
          ('Data Pemeriksaan', const DataInspectionPage(plant: plant)),
          ('Deteksi Daun Tomat', PhotoSourcePage(draft: draft)),
          ('Preview Foto', PhotoPreviewPage(selection: selection)),
          ('Hasil Deteksi', DetectionResultPage(selection: selection)),
          (
            'Rekomendasi Penanganan',
            TreatmentRecommendationPage(record: historyRecord),
          ),
          (
            'Riwayat Pemeriksaan',
            const HistoryPage(
              plant: HistoryPlant(
                id: 'P-1',
                name: 'Tomat Cherry',
                location: 'Kebun',
              ),
            ),
          ),
          ('Sinkronisasi Data', const SyncStatusPage()),
        ];

        for (final mode in [ThemeMode.light, ThemeMode.dark]) {
          await tester.pumpWidget(
            ProviderScope(
              key: ValueKey('refDetail-${mode.name}'),
              child: MaterialApp(
                theme: AppTheme.light,
                darkTheme: AppTheme.dark,
                themeMode: mode,
                home: DiseaseDetailPage(disease: GuideData.diseases.first),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final refAppBarRect = tester.getRect(find.byType(AppBar));
          final refBackRect = tester.getRect(
            find.byIcon(Icons.arrow_back_ios_new_rounded),
          );
          final refTitleRect = tester.getRect(find.text('Detail Penyakit'));

          for (final (title, page) in targetPages) {
            await tester.pumpWidget(
              ProviderScope(
                key: ValueKey('target-$title-${mode.name}'),
                overrides: [
                  plantProvider.overrideWith(_DarkTestPlantNotifier.new),
                  reminderProvider.overrideWith(_DarkTestReminderNotifier.new),
                  persistedHistoryProvider.overrideWith((ref, userId) async {}),
                ],
                child: MaterialApp(
                  theme: AppTheme.light,
                  darkTheme: AppTheme.dark,
                  themeMode: mode,
                  home: page,
                ),
              ),
            );
            await tester.pumpAndSettle();

            final appBarRect = tester.getRect(find.byType(AppBar));
            final backRect = tester.getRect(
              find.byIcon(Icons.arrow_back_ios_new_rounded),
            );
            final titleFinder = find.text(title);
            final titleRect = tester.getRect(titleFinder);
            final titleWidget = tester.widget<Text>(titleFinder);

            expect(appBarRect, refAppBarRect, reason: '$title ($mode)');
            expect(backRect, refBackRect, reason: '$title ($mode)');
            expect(titleRect.left, refTitleRect.left, reason: '$title ($mode)');
            expect(titleRect.top, refTitleRect.top, reason: '$title ($mode)');
            expect(titleWidget.style?.fontSize, 20);
            expect(titleWidget.style?.fontWeight, FontWeight.bold);
            if (title == 'Data Pemeriksaan') {
              final firstScrollChildTop = tester
                  .getTopLeft(
                    find.descendant(
                      of: find.byType(SingleChildScrollView),
                      matching: find.byType(Column).first,
                    ),
                  )
                  .dy;
              expect(firstScrollChildTop - appBarRect.bottom, 16.0);
            }
          }
        }
      },
    );
  });
}
