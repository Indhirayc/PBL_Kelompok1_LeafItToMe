import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/app/theme/app_theme.dart';
import 'package:mobile_app/app/theme/theme_provider.dart';
import 'package:mobile_app/core/providers/database_providers.dart';
import 'package:mobile_app/core/services/notification_service.dart';
import 'package:mobile_app/core/sync/sync_manager.dart';
import 'package:mobile_app/core/widgets/app_button.dart';
import 'package:mobile_app/core/widgets/app_content_layout.dart';
import 'package:mobile_app/data/models/scan_record_model.dart';
import 'package:mobile_app/data/repositories/scan_repository.dart';
import 'package:mobile_app/features/history/data/history_data.dart';
import 'package:mobile_app/features/history/views/treatment_recommendation_page.dart';
import 'package:mobile_app/features/profile/presentation/pages/about_page.dart';
import 'package:mobile_app/features/profile/presentation/pages/account_security_page.dart';
import 'package:mobile_app/features/profile/presentation/pages/app_preferences_page.dart';
import 'package:mobile_app/features/profile/presentation/pages/change_password_page.dart';
import 'package:mobile_app/features/profile/presentation/pages/help_and_about_page.dart';
import 'package:mobile_app/features/profile/presentation/pages/help_faq_page.dart';
import 'package:mobile_app/features/profile/presentation/pages/personal_information_page.dart';
import 'package:mobile_app/features/profile/presentation/pages/profile_page.dart';
import 'package:mobile_app/features/profile/presentation/widgets/profile_menu_tile.dart';
import 'package:mobile_app/features/reminders/models/plant_reminder.dart';
import 'package:mobile_app/features/reminders/providers/reminder_provider.dart';
import 'package:mobile_app/features/reminders/views/reminders_page.dart';
import 'package:mobile_app/features/reminders/views/notifications_and_reminders_page.dart';

class _EmptyScanRepository implements ScanRepository {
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
  ) async => const [];

  @override
  Future<List<ScanRecordModel>> getUnsyncedScans(String userId) async =>
      const [];

  @override
  Future<List<ScanRecordModel>> getUserHistory(String userId) async => const [];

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

class _FakeNotificationGateway implements NotificationGateway {
  @override
  Future<bool> areNotificationsEnabled() async => true;

  @override
  Future<void> cancelAll() async {}

  @override
  Future<void> cancelReminder(int notificationId) async {}

  @override
  Future<String?> getLaunchPayload() async => null;

  @override
  Future<void> initialize({
    void Function(String? payload)? onNotificationTap,
  }) async {}

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<void> scheduleReminder(PlantReminder reminder) async {}
}

class _EmptyReminderNotifier extends ReminderNotifier {
  @override
  Future<List<PlantReminder>> build() async => const [];
}

void main() {
  group('TreatmentRecommendationPage UI/UX Refinement', () {
    final record = HistoryRecord(
      id: 'REC-1',
      plantId: 'P-1',
      diseaseName: 'Early_Blight',
      latinName: 'Alternaria solani',
      date: DateTime(2026, 5, 1),
      accuracy: 92,
      isHealthy: false,
      note: '-',
      plantName: 'Tomat Balkon',
      userId: 'uid-test',
    );

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      for (final size in [const Size(360, 760), const Size(840, 900)]) {
        testWidgets(
          'menampilkan 1 tombol Marketplace dan Langkah Selanjutnya dalam scroll (${mode.name}, ${size.width.toInt()}x${size.height.toInt()})',
          (tester) async {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.reset);

            await tester.pumpWidget(
              MaterialApp(
                theme: AppTheme.light,
                darkTheme: AppTheme.dark,
                themeMode: mode,
                home: TreatmentRecommendationPage(record: record),
              ),
            );
            await tester.pumpAndSettle();

            expect(tester.takeException(), isNull);
            await tester.scrollUntilVisible(
              find.byKey(const Key('treatmentNextStepsSection')),
              250,
              scrollable: find.byType(Scrollable).first,
            );
            await tester.pumpAndSettle();
            expect(find.text('Lihat di Marketplace'), findsOneWidget);
            expect(find.text('Langkah Selanjutnya'), findsOneWidget);
            expect(
              find.descendant(
                of: find.byType(ListView),
                matching: find.byKey(const Key('treatmentNextStepsSection')),
              ),
              findsOneWidget,
            );
            expect(find.text('Lihat Detail Penyakit'), findsOneWidget);
            expect(find.text('Selesai & Lihat Riwayat'), findsOneWidget);

            final finishBtn = tester.widget<AppButton>(
              find.byKey(const Key('finishAndViewHistoryButton')),
            );
            expect(finishBtn.variant, AppButtonVariant.primary);
          },
        );
      }
    }
  });

  group('ProfilePage 4 Kategori Utama & Halaman Terkelompok', () {
    testWidgets('ProfilePage hanya menampilkan tepat 4 kategori utama', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            scanRepositoryProvider.overrideWithValue(_EmptyScanRepository()),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            themeMode: ThemeMode.dark,
            home: const ProfilePage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ProfileMenuTile), findsNWidgets(4));
      expect(find.text('Informasi & Keamanan'), findsOneWidget);
      expect(find.text('Preferensi Aplikasi'), findsOneWidget);
      expect(find.text('Notifikasi & Pengingat'), findsOneWidget);
      expect(find.text('Bantuan & Tentang'), findsOneWidget);

      // Pastikan sub-menu terpisah tidak tampil langsung di Profil
      expect(find.text('Ganti Kata Sandi'), findsNothing);
      expect(find.text('Pengaturan Notifikasi'), findsNothing);
      expect(find.text('Tentang LeafItToMe'), findsNothing);
    });

    testWidgets(
      'AccountSecurityPage menggabungkan Informasi Pribadi dan Ganti Kata Sandi',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: AppTheme.dark,
              home: const AccountSecurityPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Informasi & Keamanan'), findsOneWidget);
        expect(find.text('Informasi Pribadi'), findsOneWidget);
        expect(find.text('Keamanan Akun'), findsAtLeastNWidgets(1));
        expect(find.byKey(const Key('currentPasswordField')), findsOneWidget);
        expect(find.byKey(const Key('newPasswordField')), findsOneWidget);
        expect(find.byKey(const Key('confirmNewPasswordField')), findsOneWidget);
      },
    );

    testWidgets('AppPreferencesPage mengubah tema secara dinamis', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      ThemeModeNotifier.initialMode = ThemeMode.light;

      await tester.pumpWidget(
        ProviderScope(
          child: Consumer(
            builder: (context, ref, _) {
              final mode = ref.watch(themeModeProvider);
              return MaterialApp(
                theme: AppTheme.light,
                darkTheme: AppTheme.dark,
                themeMode: mode,
                home: const AppPreferencesPage(),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Mode aktif saat ini: Terang'), findsOneWidget);

      await tester.tap(find.byKey(const Key('themeOptionDark')));
      await tester.pumpAndSettle();
      expect(find.text('Mode aktif saat ini: Gelap'), findsOneWidget);

      await tester.tap(find.byKey(const Key('themeOptionSystem')));
      await tester.pumpAndSettle();
      expect(find.text('Mode aktif saat ini: Ikuti Sistem'), findsOneWidget);

      ThemeModeNotifier.initialMode = ThemeMode.light;
    });

    testWidgets(
      'NotificationsAndRemindersPage menampilkan pengaturan notifikasi & daftar pengingat',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('notificationsAndRemindersScope'),
            overrides: [
              notificationServiceProvider.overrideWithValue(
                _FakeNotificationGateway(),
              ),
              reminderProvider.overrideWith(_EmptyReminderNotifier.new),
            ],
            child: MaterialApp(
              theme: AppTheme.dark,
              home: const NotificationsAndRemindersPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Notifikasi & Pengingat'), findsOneWidget);
        expect(
          find.byKey(const Key('notificationsToggleSwitch')),
          findsOneWidget,
        );
        expect(find.text('Izin notifikasi perangkat aktif'), findsOneWidget);

        // Pastikan header memakai AppBar yang sama dengan Preferensi Aplikasi (tanpa tombol Tambah)
        expect(find.byType(AppBar), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.byKey(const Key('addReminderButton')),
          ),
          findsNothing,
        );
        final addBtn = find.byKey(const Key('addReminderButton'));
        expect(addBtn, findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(RemindersPage),
            matching: addBtn,
          ),
          findsOneWidget,
        );
        expect(find.text('Tambah Pengingat'), findsOneWidget);
        expect(
          tester.getTopLeft(addBtn).dy,
          greaterThan(tester.getBottomLeft(find.byType(AppBar)).dy),
        );
        final notifBtnSize = tester.getSize(addBtn);

        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('remindersStandaloneComparison'),
            overrides: [
              notificationServiceProvider.overrideWithValue(
                _FakeNotificationGateway(),
              ),
              reminderProvider.overrideWith(_EmptyReminderNotifier.new),
            ],
            child: MaterialApp(
              theme: AppTheme.dark,
              home: const RemindersPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          tester.getSize(find.byKey(const Key('addReminderButton'))),
          notifBtnSize,
        );
      },
    );

    testWidgets(
      'HelpAndAboutPage menampilkan Tutorial Penggunaan, FAQ, dan Tentang',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: AppTheme.dark,
              home: const HelpAndAboutPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Bantuan & Tentang'), findsOneWidget);
        expect(find.text('Tutorial Penggunaan'), findsOneWidget);
        expect(find.text('Bantuan & FAQ'), findsOneWidget);
        expect(find.text('Tentang LeafItToMe'), findsOneWidget);
      },
    );

    testWidgets(
      'seluruh subhalaman Profil memakai AppPageSpacing.pagePadding dan tidak overflow di HP maupun tablet',
      (tester) async {
        addTearDown(tester.view.reset);

        final pages = <Widget>[
          const AccountSecurityPage(),
          const PersonalInformationPage(),
          const ChangePasswordPage(),
          const AppPreferencesPage(),
          const HelpAndAboutPage(),
          const HelpFaqPage(),
          const AboutPage(),
        ];

        for (final size in [const Size(360, 760), const Size(840, 900)]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          for (final page in pages) {
            await tester.pumpWidget(
              ProviderScope(
                child: MaterialApp(
                  theme: AppTheme.light,
                  darkTheme: AppTheme.dark,
                  themeMode: ThemeMode.dark,
                  home: page,
                ),
              ),
            );
            await tester.pumpAndSettle();

            expect(tester.takeException(), isNull);
            final scrollView = tester.widget<SingleChildScrollView>(
              find.byType(SingleChildScrollView).first,
            );
            expect(scrollView.padding, AppPageSpacing.pagePadding);
          }
        }
      },
    );

    testWidgets(
      'AppPreferencesPage dan HelpAndAboutPage menempel di atas (gap 20px dari AppBar) di Light & Dark Mode',
      (tester) async {
        addTearDown(tester.view.reset);
        for (final size in [const Size(360, 760), const Size(412, 915)]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          for (final mode in [ThemeMode.light, ThemeMode.dark]) {
            await tester.pumpWidget(
              ProviderScope(
                child: MaterialApp(
                  theme: AppTheme.light,
                  darkTheme: AppTheme.dark,
                  themeMode: mode,
                  home: const AppPreferencesPage(),
                ),
              ),
            );
            await tester.pumpAndSettle();
            final appBarBottom =
                tester.getBottomLeft(find.byType(AppBar)).dy;
            final firstTitleTop =
                tester.getTopLeft(find.text('Tampilan Aplikasi')).dy;
            expect(firstTitleTop - appBarBottom, closeTo(20, 1));

            await tester.pumpWidget(
              ProviderScope(
                child: MaterialApp(
                  theme: AppTheme.light,
                  darkTheme: AppTheme.dark,
                  themeMode: mode,
                  home: const HelpAndAboutPage(),
                ),
              ),
            );
            await tester.pumpAndSettle();
            final helpAppBarBottom =
                tester.getBottomLeft(find.byType(AppBar)).dy;
            final firstTileTop =
                tester.getTopLeft(find.text('Tutorial Penggunaan')).dy;
            // 20px pagePadding.top + 1px border + ProfileMenuTile internal padding
            expect(firstTileTop - helpAppBarBottom, lessThan(48));
          }
        }
      },
    );
  });
}
