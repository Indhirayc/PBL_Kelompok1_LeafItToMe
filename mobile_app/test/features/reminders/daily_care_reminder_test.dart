import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/providers/database_providers.dart';
import 'package:mobile_app/core/services/notification_service.dart';
import 'package:mobile_app/features/guide/data/guide_data.dart';
import 'package:mobile_app/features/guide/presentation/pages/daily_care_detail_page.dart';
import 'package:mobile_app/features/plants/models/plant.dart';
import 'package:mobile_app/features/plants/providers/plant_provider.dart';
import 'package:mobile_app/features/reminders/data/reminder_repository.dart';
import 'package:mobile_app/features/reminders/models/plant_reminder.dart';
import 'package:mobile_app/features/reminders/providers/reminder_provider.dart';
import 'package:mobile_app/features/reminders/utils/daily_care_reminder_preset.dart';

class _FakeNotificationGateway implements NotificationGateway {
  bool permissionGranted = true;
  int requestPermissionCalls = 0;
  final Map<int, PlantReminder> scheduled = {};
  final List<int> cancelledIds = [];

  @override
  Future<void> initialize({
    void Function(String? payload)? onNotificationTap,
  }) async {}

  @override
  Future<bool> areNotificationsEnabled() async => permissionGranted;

  @override
  Future<bool> requestPermission() async {
    requestPermissionCalls++;
    return permissionGranted;
  }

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
    scheduled.clear();
  }

  @override
  Future<String?> getLaunchPayload() async => null;
}

class _TestUserIdNotifier extends CurrentUserIdNotifier {
  @override
  String build() => 'uid-care-test';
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
  Future<void> create(PlantReminder reminder) async {
    items.removeWhere((r) => r.id == reminder.id);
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
  Future<int> delete({required String id, required String userId}) async {
    final before = items.length;
    items.removeWhere((r) => r.id == id && r.userId == userId);
    return before - items.length;
  }
}

void main() {
  group('DailyCareReminderPreset', () {
    test('memetakan seluruh 7 jenis perawatan harian dengan tepat', () {
      final byId = {for (final c in GuideData.dailyCares) c.id: c};

      final watering = DailyCareReminderPreset.fromDailyCare(
        byId['penyiraman']!,
      );
      expect(watering.type, ReminderType.watering);
      expect(watering.isSpecificFrequency, isTrue);
      expect(watering.suggestedRepeatType, ReminderRepeatType.daily);
      expect(watering.suggestedTime, const TimeOfDay(hour: 7, minute: 0));

      final fertilizing = DailyCareReminderPreset.fromDailyCare(
        byId['pemupukan']!,
      );
      expect(fertilizing.type, ReminderType.fertilizing);
      expect(fertilizing.isSpecificFrequency, isFalse);
      expect(fertilizing.suggestedRepeatType, ReminderRepeatType.none);
      expect(fertilizing.guidanceNote, isNotNull);

      final pruning = DailyCareReminderPreset.fromDailyCare(
        byId['pemangkasan']!,
      );
      expect(pruning.type, ReminderType.pruning);
      expect(pruning.isSpecificFrequency, isFalse);
      expect(pruning.suggestedRepeatType, ReminderRepeatType.none);
      expect(pruning.quickIntervals, hasLength(2));

      final weeding = DailyCareReminderPreset.fromDailyCare(
        byId['pembersihan-gulma']!,
      );
      expect(weeding.type, ReminderType.weedCleaning);
      expect(weeding.isSpecificFrequency, isTrue);
      expect(weeding.suggestedRepeatType, ReminderRepeatType.daily);

      final pest = DailyCareReminderPreset.fromDailyCare(
        byId['pengendalian-hama']!,
      );
      expect(pest.type, ReminderType.pestControl);
      expect(pest.isSpecificFrequency, isFalse);
      expect(pest.suggestedRepeatType, ReminderRepeatType.none);

      final leaf = DailyCareReminderPreset.fromDailyCare(
        byId['pemeriksaan-daun']!,
      );
      expect(leaf.type, ReminderType.inspection);
      expect(leaf.isSpecificFrequency, isFalse);
      expect(leaf.suggestedRepeatType, ReminderRepeatType.none);

      final growth = DailyCareReminderPreset.fromDailyCare(
        byId['pemantauan-pertumbuhan']!,
      );
      expect(growth.type, ReminderType.growthMonitoring);
      expect(growth.isSpecificFrequency, isTrue);
      expect(growth.suggestedRepeatType, ReminderRepeatType.weekly);
    });

    test('mengenali pola frekuensi eksplisit Setiap 14 hari & Setiap minggu', () {
      final base = GuideData.dailyCares.first;
      final fourteenDays = DailyCareReminderPreset.fromDailyCare(
        DailyCareModel(
          id: 'pemupukan',
          title: 'Pemupukan',
          subtitle: base.subtitle,
          description: base.description,
          purpose: base.purpose,
          steps: base.steps,
          toolsAndMaterials: base.toolsAndMaterials,
          tips: base.tips,
          avoidances: base.avoidances,
          frequency: 'Setiap 14 hari.',
          icon: base.icon,
          imageAssetPath: base.imageAssetPath,
          marketplaceNeed: base.marketplaceNeed,
        ),
      );
      expect(fourteenDays.type, ReminderType.fertilizing);
      expect(fourteenDays.isSpecificFrequency, isTrue);
      expect(
        fourteenDays.suggestedRepeatType,
        ReminderRepeatType.customInterval,
      );
      expect(fourteenDays.suggestedCustomIntervalDays, 14);
    });
  });

  group('DailyCareDetailPage & DailyCareReminderSheet', () {
    late _MemoryReminderRepository repo;
    late _FakeNotificationGateway gateway;
    late List<Plant> plants;

    setUp(() {
      repo = _MemoryReminderRepository();
      gateway = _FakeNotificationGateway();
      plants = [
        const Plant(
          id: 'plant-1',
          userId: 'uid-care-test',
          name: 'Tomat Ceri',
          location: 'Teras Belakang',
          plantedDate: '2026-01-01',
          lastInspectionDate: '-',
          status: 'Belum Diperiksa',
        ),
      ];
    });

    Widget buildApp(DailyCareModel care) {
      return ProviderScope(
        overrides: [
          currentUserIdProvider.overrideWith(_TestUserIdNotifier.new),
          plantProvider.overrideWith(() => _TestPlantNotifier(plants)),
          reminderRepositoryProvider.overrideWithValue(repo),
          notificationServiceProvider.overrideWithValue(gateway),
        ],
        child: MaterialApp(home: DailyCareDetailPage(care: care)),
      );
    }

    testWidgets(
      'urutan tombol Atur Pengingat di bawah Frekuensi dan di atas Marketplace',
      (tester) async {
        final care = GuideData.dailyCares.first;
        await tester.pumpWidget(buildApp(care));
        await tester.pumpAndSettle();

        final freqFinder = find.text('Frekuensi & Waktu Pelaksanaan');
        final reminderFinder = find.byKey(
          const Key('dailyCareSetReminderButton'),
        );
        final marketFinder = find.text('Lihat di Marketplace');

        await tester.scrollUntilVisible(marketFinder, 300);
        await tester.pumpAndSettle();

        final freqY = tester.getTopLeft(freqFinder).dy;
        final reminderY = tester.getTopLeft(reminderFinder).dy;
        final marketY = tester.getTopLeft(marketFinder).dy;

        expect(freqY, lessThan(reminderY));
        expect(reminderY, lessThan(marketY));
      },
    );

    testWidgets(
      'menekan Atur Pengingat mengisi kategori/frekuensi, menyimpan tanpa duplikat, dan menjadwalkan notifikasi',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final wateringCare = GuideData.dailyCares.firstWhere(
          (c) => c.id == 'penyiraman',
        );
        await tester.pumpWidget(buildApp(wateringCare));
        await tester.pumpAndSettle();

        final btn = find.byKey(const Key('dailyCareSetReminderButton'));
        await tester.scrollUntilVisible(btn, 300);
        await tester.tap(btn);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('dailyCareReminderSheet')), findsOneWidget);
        expect(find.text('Kategori: Penyiraman'), findsOneWidget);

        // Simpan pengingat pertama
        final saveBtn = find.byKey(const Key('saveDailyCareReminderButton'));
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        expect(
          find.text('Pengingat perawatan berhasil dibuat!'),
          findsOneWidget,
        );
        expect(repo.items, hasLength(1));
        expect(repo.items.single.type, ReminderType.watering);
        expect(repo.items.single.repeatType, ReminderRepeatType.daily);
        expect(gateway.scheduled, hasLength(1));

        // Tekan Atur Pengingat lagi untuk kategori & tanaman yang sama -> tidak duplikat
        await tester.tap(btn);
        await tester.pumpAndSettle();
        expect(find.text('Perbarui Pengingat'), findsOneWidget);

        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        expect(repo.items, hasLength(1));
        expect(gateway.scheduled, hasLength(1));
      },
    );

    testWidgets(
      'frekuensi fleksibel menampilkan panduan & opsi cepat, serta meminta izin saat belum aktif',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        gateway.permissionGranted = false;
        final fertilizingCare = GuideData.dailyCares.firstWhere(
          (c) => c.id == 'pemupukan',
        );
        await tester.pumpWidget(buildApp(fertilizingCare));
        await tester.pumpAndSettle();

        final btn = find.byKey(const Key('dailyCareSetReminderButton'));
        await tester.scrollUntilVisible(btn, 300);
        await tester.tap(btn);
        await tester.pumpAndSettle();

        expect(find.text('Kategori: Pemupukan'), findsOneWidget);
        expect(find.text('Setiap 14 Hari'), findsOneWidget);

        final quickChip = find.text('Setiap 14 Hari');
        await tester.ensureVisible(quickChip);
        await tester.tap(quickChip);
        await tester.pumpAndSettle();

        final saveBtn = find.byKey(const Key('saveDailyCareReminderButton'));
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        expect(gateway.requestPermissionCalls, 1);
        expect(repo.items, hasLength(1));
        expect(repo.items.single.type, ReminderType.fertilizing);
        expect(
          repo.items.single.repeatType,
          ReminderRepeatType.customInterval,
        );
        expect(repo.items.single.customIntervalDays, 14);
        expect(
          find.textContaining('izin notifikasi perangkat belum aktif'),
          findsOneWidget,
        );
      },
    );
  });
}
