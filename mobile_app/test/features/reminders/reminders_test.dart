import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/app/theme/app_theme.dart';
import 'package:mobile_app/core/providers/database_providers.dart';
import 'package:mobile_app/core/services/notification_service.dart';
import 'package:mobile_app/data/datasources/local/app_database.dart';
import 'package:mobile_app/data/repositories/plant_repository.dart';
import 'package:mobile_app/features/plants/models/plant.dart';
import 'package:mobile_app/features/plants/providers/plant_provider.dart';
import 'package:mobile_app/features/profile/presentation/pages/app_preferences_page.dart';
import 'package:mobile_app/features/reminders/data/reminder_repository.dart';
import 'package:mobile_app/features/reminders/models/plant_reminder.dart';
import 'package:mobile_app/features/reminders/providers/reminder_provider.dart';
import 'package:mobile_app/features/reminders/views/reminder_form_page.dart';
import 'package:mobile_app/features/reminders/views/reminders_page.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeNotificationGateway implements NotificationGateway {
  bool permissionGranted = true;
  final Map<int, PlantReminder> scheduled = {};
  final List<int> cancelledIds = [];
  int cancelAllCalls = 0;

  @override
  Future<void> initialize({
    void Function(String? payload)? onNotificationTap,
  }) async {}

  @override
  Future<bool> areNotificationsEnabled() async => permissionGranted;

  @override
  Future<bool> requestPermission() async => permissionGranted;

  @override
  Future<void> scheduleReminder(PlantReminder reminder) async {
    scheduled[reminder.notificationId] = reminder;
  }

  @override
  Future<void> cancelReminder(int notificationId) async {
    cancelledIds.add(notificationId);
    scheduled.remove(notificationId);
  }

  @override
  Future<void> cancelAll() async {
    cancelAllCalls++;
    scheduled.clear();
  }

  @override
  Future<String?> getLaunchPayload() async => null;
}

class _TestUserIdNotifier extends CurrentUserIdNotifier {
  String current = 'user-A';

  @override
  String build() => current;

  void switchUser(String uid) {
    current = uid;
    state = uid;
  }
}

class _TestPlantNotifier extends PlantNotifier {
  _TestPlantNotifier(this._plants);

  final List<Plant> _plants;

  @override
  Future<List<Plant>> build() async => _plants;
}

class _MemoryReminderRepository extends ReminderRepository {
  final List<PlantReminder> items = [];

  @override
  Future<List<PlantReminder>> getAll(String userId) async =>
      items.where((r) => r.userId == userId).toList();

  @override
  Future<PlantReminder?> getById(String id, String userId) async {
    for (final r in items) {
      if (r.id == id && r.userId == userId) return r;
    }
    return null;
  }

  @override
  Future<List<PlantReminder>> getActive(String userId) async =>
      items.where((r) => r.userId == userId && r.isActive).toList();

  @override
  Future<void> create(PlantReminder reminder) async {
    items.add(reminder);
  }

  @override
  Future<int> update(PlantReminder reminder) async {
    final idx = items.indexWhere(
      (r) => r.id == reminder.id && r.userId == reminder.userId,
    );
    if (idx == -1) return 0;
    items[idx] = reminder;
    return 1;
  }

  @override
  Future<int> toggleActive({
    required String id,
    required String userId,
    required bool isActive,
  }) async {
    final idx = items.indexWhere((r) => r.id == id && r.userId == userId);
    if (idx == -1) return 0;
    items[idx] = items[idx].copyWith(isActive: isActive);
    return 1;
  }

  @override
  Future<int> delete({required String id, required String userId}) async {
    final before = items.length;
    items.removeWhere((r) => r.id == id && r.userId == userId);
    return before - items.length;
  }
}

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late ReminderRepository repo;
  late PlantRepository plantRepo;

  setUpAll(() {
    sqfliteFfiInit();
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('leafittome_reminders_');
    db = AppDatabase.forTesting(
      databaseFactory: databaseFactoryFfi,
      databasePath: p.join(tempDir.path, 'reminders.db'),
    );
    repo = ReminderRepository(database: db);
    plantRepo = PlantRepository(database: db);
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('PlantReminder model & nextOccurrence', () {
    test('menghitung jadwal berikutnya untuk sekali, harian, mingguan, dan khusus', () {
      final base = DateTime(2026, 12, 3, 8, 0);
      final afterBase = DateTime(2026, 12, 3, 10, 0);

      final once = PlantReminder(
        id: 'r1',
        userId: 'u1',
        title: 'Siram',
        type: ReminderType.watering,
        scheduledAt: base,
        repeatType: ReminderRepeatType.none,
        notificationId: 1,
        createdAt: base,
        updatedAt: base,
      );
      expect(once.nextOccurrence(from: afterBase), isNull);

      final daily = once.copyWith(repeatType: ReminderRepeatType.daily);
      expect(daily.nextOccurrence(from: afterBase), DateTime(2026, 12, 4, 8, 0));

      final weekly = once.copyWith(repeatType: ReminderRepeatType.weekly);
      expect(
        weekly.nextOccurrence(from: afterBase),
        DateTime(2026, 12, 10, 8, 0),
      );

      final custom = once.copyWith(
        repeatType: ReminderRepeatType.customInterval,
        customIntervalDays: 3,
      );
      expect(
        custom.nextOccurrence(from: afterBase),
        DateTime(2026, 12, 6, 8, 0),
      );
    });
  });

  group('ReminderRepository & Account Isolation', () {
    test('CRUD lokal, isolasi antar akun, dan tidak masuk sync_queue', () async {
      await plantRepo.create(
        Plant(
          id: 'TMT-001',
          userId: 'user-A',
          name: 'Tomat Teras',
          location: 'Teras',
          plantedDate: '1 Des 2026',
          lastInspectionDate: 'Belum ada pemeriksaan',
          status: 'Sehat',
        ),
      );

      final now = DateTime.now().add(const Duration(hours: 2));
      final remA = PlantReminder(
        id: 'rem-A1',
        userId: 'user-A',
        plantId: 'TMT-001',
        title: 'Siram Pagi',
        description: 'Gunakan air secukupnya',
        type: ReminderType.watering,
        scheduledAt: now,
        repeatType: ReminderRepeatType.daily,
        isActive: true,
        notificationId: PlantReminder.stableNotificationId('rem-A1'),
        createdAt: now,
        updatedAt: now,
      );

      await repo.create(remA);

      final listA = await repo.getAll('user-A');
      final listB = await repo.getAll('user-B');
      expect(listA.length, 1);
      expect(listA.first.plantName, 'Tomat Teras');
      expect(listB, isEmpty);

      // Pastikan tidak ada entri sync_queue untuk pengingat lokal
      final sqlDb = await db.database;
      final queueRows = await sqlDb.query(
        'sync_queue',
        where: 'entity_type = ?',
        whereArgs: ['reminder'],
      );
      expect(queueRows, isEmpty);

      // Update waktu & nonaktifkan
      final updated = remA.copyWith(
        title: 'Siram Sore',
        isActive: false,
      );
      await repo.update(updated);
      expect((await repo.getById('rem-A1', 'user-A'))?.title, 'Siram Sore');
      expect(await repo.getActive('user-A'), isEmpty);

      // Delete
      await repo.delete(id: 'rem-A1', userId: 'user-A');
      expect(await repo.getAll('user-A'), isEmpty);
    });

    test('lifecycle coordinator membatalkan notifikasi saat logout dan menjadwalkan ulang saat login kembali', () async {
      final fakeGateway = _FakeNotificationGateway();
      final userNotifier = _TestUserIdNotifier();
      final future = DateTime.now().add(const Duration(hours: 3));

      await repo.create(
        PlantReminder(
          id: 'rem-A1',
          userId: 'user-A',
          title: 'Pupuk Mingguan',
          type: ReminderType.fertilizing,
          scheduledAt: future,
          repeatType: ReminderRepeatType.weekly,
          isActive: true,
          notificationId: 101,
          createdAt: future,
          updatedAt: future,
        ),
      );
      await repo.create(
        PlantReminder(
          id: 'rem-B1',
          userId: 'user-B',
          title: 'Periksa Daun B',
          type: ReminderType.inspection,
          scheduledAt: future,
          repeatType: ReminderRepeatType.daily,
          isActive: true,
          notificationId: 202,
          createdAt: future,
          updatedAt: future,
        ),
      );

      final container = ProviderContainer(
        overrides: [
          currentUserIdProvider.overrideWith(() => userNotifier),
          reminderRepositoryProvider.overrideWithValue(repo),
          notificationServiceProvider.overrideWithValue(fakeGateway),
        ],
      );
      addTearDown(container.dispose);

      container.read(reminderLifecycleCoordinatorProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(fakeGateway.scheduled.keys, [101]);

      // Logout -> semua notifikasi dibatalkan, data SQLite tetap ada
      userNotifier.switchUser('user-local');
      container.read(reminderLifecycleCoordinatorProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(fakeGateway.scheduled, isEmpty);
      expect((await repo.getAll('user-A')).length, 1);

      // Akun berbeda (user-B) login -> hanya jadwal user-B yang aktif
      userNotifier.switchUser('user-B');
      container.read(reminderLifecycleCoordinatorProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(fakeGateway.scheduled.keys, [202]);

      // Akun user-A login kembali -> jadwal user-A dipulihkan
      userNotifier.switchUser('user-A');
      container.read(reminderLifecycleCoordinatorProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(fakeGateway.scheduled.keys, [101]);
    });
  });

  group('RemindersPage & ReminderFormPage UI', () {
    testWidgets('menampilkan peringatan jika izin ditolak namun tetap bisa mengelola pengingat tanpa menampilkan ID tanaman', (tester) async {
      final fakeGateway = _FakeNotificationGateway()..permissionGranted = false;
      final memRepo = _MemoryReminderRepository();
      final future = DateTime.now().add(const Duration(hours: 2));

      await memRepo.create(
        PlantReminder(
          id: 'rem-ui-1',
          userId: 'user-A',
          plantId: 'TMT-009',
          plantName: 'Tomat Cherry',
          title: 'Cek Daun Pagi',
          type: ReminderType.inspection,
          scheduledAt: future,
          repeatType: ReminderRepeatType.daily,
          isActive: true,
          notificationId: 901,
          createdAt: future,
          updatedAt: future,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserIdProvider.overrideWith(() => _TestUserIdNotifier()),
            reminderRepositoryProvider.overrideWithValue(memRepo),
            notificationServiceProvider.overrideWithValue(fakeGateway),
          ],
          child: const MaterialApp(home: RemindersPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('notificationPermissionBanner')),
        findsOneWidget,
      );
      expect(find.text('Cek Daun Pagi'), findsOneWidget);
      expect(find.textContaining('Tomat Cherry'), findsOneWidget);
      expect(find.textContaining('TMT-009'), findsNothing);
      expect(find.byType(AppBar), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byKey(const Key('addReminderButton')),
        ),
        findsNothing,
      );
      expect(find.byKey(const Key('addReminderButton')), findsOneWidget);
      expect(find.text('Tambah Pengingat'), findsOneWidget);
    });

    testWidgets(
      'RemindersPage menampilkan tombol Tambah Pengingat di bawah daftar saat pengingat banyak & saat kosong',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final fakeGateway = _FakeNotificationGateway();
        final emptyRepo = _MemoryReminderRepository();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserIdProvider.overrideWith(() => _TestUserIdNotifier()),
              reminderRepositoryProvider.overrideWithValue(emptyRepo),
              notificationServiceProvider.overrideWithValue(fakeGateway),
            ],
            child: MaterialApp(
              theme: ThemeData.light(),
              home: const RemindersPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(AppBar), findsOneWidget);
        expect(find.text('Pengingat Tanaman'), findsOneWidget);
        expect(find.text('Belum ada pengingat'), findsOneWidget);
        expect(find.byKey(const Key('addReminderButton')), findsOneWidget);

        final fullRepo = _MemoryReminderRepository();
        final future = DateTime.now().add(const Duration(hours: 2));
        for (var i = 1; i <= 8; i++) {
          await fullRepo.create(
            PlantReminder(
              id: 'rem-many-$i',
              userId: 'user-A',
              plantName: 'Tomat #$i',
              title: 'Pengingat #$i',
              type: ReminderType.watering,
              scheduledAt: future.add(Duration(minutes: i)),
              repeatType: ReminderRepeatType.daily,
              isActive: true,
              notificationId: 910 + i,
              createdAt: future,
              updatedAt: future,
            ),
          );
        }

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserIdProvider.overrideWith(() => _TestUserIdNotifier()),
              reminderRepositoryProvider.overrideWithValue(fullRepo),
              notificationServiceProvider.overrideWithValue(fakeGateway),
            ],
            child: MaterialApp(
              theme: ThemeData.dark(),
              home: const RemindersPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final addBtnFinder = find.byKey(const Key('addReminderButton'));
        await tester.scrollUntilVisible(
          addBtnFinder,
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(addBtnFinder, findsOneWidget);
        expect(
          tester.getTopLeft(addBtnFinder).dy,
          greaterThan(tester.getBottomLeft(find.byType(AppBar)).dy),
        );
      },
    );

    testWidgets('form pengingat memvalidasi judul wajib diisi', (tester) async {
      final fakeGateway = _FakeNotificationGateway();
      final memRepo = _MemoryReminderRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserIdProvider.overrideWith(() => _TestUserIdNotifier()),
            reminderRepositoryProvider.overrideWithValue(memRepo),
            notificationServiceProvider.overrideWithValue(fakeGateway),
            plantProvider.overrideWith(() => _TestPlantNotifier(const [])),
          ],
          child: const MaterialApp(home: ReminderFormPage()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('saveReminderButton')));
      await tester.tap(find.byKey(const Key('saveReminderButton')));
      await tester.pumpAndSettle();

      expect(find.text('Judul pengingat wajib diisi.'), findsOneWidget);
    });

    testWidgets(
      'Header ReminderFormPage identik dengan AppPreferencesPage di Light Mode & Dark Mode',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final fakeGateway = _FakeNotificationGateway();
        final memRepo = _MemoryReminderRepository();

        for (final mode in [ThemeMode.light, ThemeMode.dark]) {
          await tester.pumpWidget(
            ProviderScope(
              key: ValueKey('prefScope-${mode.name}'),
              child: MaterialApp(
                theme: AppTheme.light,
                darkTheme: AppTheme.dark,
                themeMode: mode,
                home: const AppPreferencesPage(),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final prefAppBarRect = tester.getRect(find.byType(AppBar));
          final prefBackRect = tester.getRect(
            find.byIcon(Icons.arrow_back_ios_new_rounded),
          );
          final prefTitleRect = tester.getRect(find.text('Preferensi Aplikasi'));
          final prefFirstContentTop = tester
              .getTopLeft(find.text('Tampilan Aplikasi'))
              .dy;

          await tester.pumpWidget(
            ProviderScope(
              key: ValueKey('formScope-${mode.name}'),
              overrides: [
                currentUserIdProvider.overrideWith(() => _TestUserIdNotifier()),
                reminderRepositoryProvider.overrideWithValue(memRepo),
                notificationServiceProvider.overrideWithValue(fakeGateway),
                plantProvider.overrideWith(() => _TestPlantNotifier(const [])),
              ],
              child: MaterialApp(
                theme: AppTheme.light,
                darkTheme: AppTheme.dark,
                themeMode: mode,
                home: const ReminderFormPage(),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final formAppBarRect = tester.getRect(find.byType(AppBar));
          final formBackRect = tester.getRect(
            find.byIcon(Icons.arrow_back_ios_new_rounded),
          );
          final formTitleFinder = find.text('Tambah Pengingat');
          final formTitleRect = tester.getRect(formTitleFinder);
          final formTitleWidget = tester.widget<Text>(formTitleFinder);
          final formFirstContentTop = tester
              .getTopLeft(find.text('Jenis Pengingat'))
              .dy;

          expect(formAppBarRect.height, prefAppBarRect.height);
          expect(formAppBarRect.top, prefAppBarRect.top);
          expect(formBackRect, prefBackRect);
          expect(formTitleRect.left, prefTitleRect.left);
          expect(formTitleRect.top, prefTitleRect.top);
          expect(formTitleWidget.style?.fontSize, 19);
          expect(formTitleWidget.style?.fontWeight, FontWeight.w700);
          expect(
            formFirstContentTop - formAppBarRect.bottom,
            prefFirstContentTop - prefAppBarRect.bottom,
          );
        }
      },
    );

    test(
      'ReminderNotifier melaporkan kegagalan scheduling tanpa menelan error diam-diam',
      () async {
        final failingGateway = _FailingScheduleGateway();
        final memRepo = _MemoryReminderRepository();
        final container = ProviderContainer(
          overrides: [
            currentUserIdProvider.overrideWith(() => _TestUserIdNotifier()),
            reminderRepositoryProvider.overrideWithValue(memRepo),
            notificationServiceProvider.overrideWithValue(failingGateway),
          ],
        );
        addTearDown(container.dispose);

        await container.read(reminderProvider.future);
        final now = DateTime.now();
        final reminder = PlantReminder(
          id: 'rem-fail-1',
          userId: 'user-A',
          title: 'Penyiraman Pagi',
          type: ReminderType.watering,
          scheduledAt: now.add(const Duration(minutes: 3)),
          repeatType: ReminderRepeatType.daily,
          notificationId: PlantReminder.stableNotificationId('rem-fail-1'),
          createdAt: now,
          updatedAt: now,
        );

        final ok = await container
            .read(reminderProvider.notifier)
            .addReminder(reminder);
        expect(ok, isFalse);
        expect(memRepo.items, hasLength(1));
      },
    );

    test(
      'PlantReminder.nextOccurrence menghitung pengulangan harian, mingguan, interval 14 hari, dan menolak jadwal lalu',
      () {
        final now = DateTime(2026, 6, 1, 10, 0);

        final pastOnce = PlantReminder(
          id: 'r1',
          userId: 'u1',
          title: 'Sekali Lalu',
          type: ReminderType.watering,
          scheduledAt: DateTime(2026, 6, 1, 9, 0),
          repeatType: ReminderRepeatType.none,
          notificationId: 1,
          createdAt: now,
          updatedAt: now,
        );
        expect(pastOnce.nextOccurrence(from: now), isNull);

        final dailyPastHour = PlantReminder(
          id: 'r2',
          userId: 'u1',
          title: 'Harian',
          type: ReminderType.watering,
          scheduledAt: DateTime(2026, 6, 1, 7, 0),
          repeatType: ReminderRepeatType.daily,
          notificationId: 2,
          createdAt: now,
          updatedAt: now,
        );
        expect(
          dailyPastHour.nextOccurrence(from: now),
          DateTime(2026, 6, 2, 7, 0),
        );

        final weekly = PlantReminder(
          id: 'r3',
          userId: 'u1',
          title: 'Mingguan',
          type: ReminderType.inspection,
          scheduledAt: DateTime(2026, 6, 1, 8, 0),
          repeatType: ReminderRepeatType.weekly,
          notificationId: 3,
          createdAt: now,
          updatedAt: now,
        );
        expect(weekly.nextOccurrence(from: now), DateTime(2026, 6, 8, 8, 0));

        final every14 = PlantReminder(
          id: 'r4',
          userId: 'u1',
          title: 'Pemupukan 14 Hari',
          type: ReminderType.fertilizing,
          scheduledAt: DateTime(2026, 6, 1, 8, 0),
          repeatType: ReminderRepeatType.customInterval,
          customIntervalDays: 14,
          notificationId: 4,
          createdAt: now,
          updatedAt: now,
        );
        expect(every14.nextOccurrence(from: now), DateTime(2026, 6, 15, 8, 0));
      },
    );
  });
}

class _FailingScheduleGateway extends _FakeNotificationGateway {
  @override
  Future<void> scheduleReminder(PlantReminder reminder) async {
    throw StateError('Exact alarm not permitted');
  }
}
