import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers/database_providers.dart';
import '../../../core/widgets/app_content_layout.dart';
import '../../../core/widgets/app_detail_app_bar.dart';

import '../../../../core/widgets/main_bottom_navigation.dart';
import '../../plants/providers/plant_provider.dart';
import '../data/history_data.dart';
import '../widgets/history_card.dart';

final persistedHistoryProvider = FutureProvider.autoDispose.family<void, String>((
  ref,
  userId,
) async {
  ref.watch(syncRevisionProvider);
  await HistoryData.loadPersistedRecords(
    userId: userId,
    scanRepository: ref.read(scanRepositoryProvider),
    plantRepository: ref.read(plantRepositoryProvider),
  );
});

class HistoryPage extends ConsumerWidget {
  const HistoryPage({super.key, this.plant});

  final HistoryPlant? plant;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = ref.watch(currentUserIdProvider);
    return ref
        .watch(persistedHistoryProvider(userId))
        .when(
          data: (_) {
            final selected = plant?.userId == userId
                ? plant
                : plant == null
                ? _firstPlantForUser(userId)
                : null;
            if (selected == null) {
              return _buildNoPlantsPage(context);
            }

            final records = HistoryData.recordsByPlantId(
              selected.id,
              userId: userId,
            );
            final plantEntity = ref.watch(plantByIdProvider(selected.id));
            final imagePath = plantEntity?.imagePath ?? selected.imagePath;
            final plantName = plantEntity?.name ?? selected.name;
            final plantLocation = plantEntity?.location ?? selected.location;
            return _buildHistoryPage(
              context,
              selected,
              records,
              imagePath: imagePath,
              plantName: plantName,
              plantLocation: plantLocation,
            );
          },
          loading: () => _buildLoadingPage(context),
          error: (error, stackTrace) => _buildErrorPage(context),
        );
  }

  HistoryPlant? _firstPlantForUser(String userId) {
    for (final plant in HistoryData.plantsForUser(userId)) {
      return plant;
    }
    return null;
  }

  Widget _buildLoadingPage(BuildContext context) => Scaffold(
    backgroundColor: Theme.of(context).scaffoldBackgroundColor,
    body: const Center(child: CircularProgressIndicator()),
    bottomNavigationBar: const MainBottomNavigation(currentIndex: 2),
  );

  Widget _buildErrorPage(BuildContext context) => Scaffold(
    backgroundColor: Theme.of(context).scaffoldBackgroundColor,
    body: Center(
      child: Text(
        'Riwayat belum dapat dimuat.',
        style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
      ),
    ),
    bottomNavigationBar: const MainBottomNavigation(currentIndex: 2),
  );

  Widget _buildNoPlantsPage(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Belum ada tanaman di akun ini.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: theme.colorScheme.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => context.goNamed('plants'),
                child: const Text('Buka Tanamanku'),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: const MainBottomNavigation(currentIndex: 2),
    );
  }

  Widget _buildHistoryPage(
    BuildContext context,
    HistoryPlant selected,
    List<HistoryRecord> records, {
    String? imagePath,
    String? plantName,
    String? plantLocation,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppDetailAppBar(
        title: 'Riwayat Pemeriksaan',
        fallbackRoute: 'plant-detail',
        onBack: () {
          context.goNamed(
            'plant-detail',
            pathParameters: {'plantId': selected.id},
          );
        },
        actions: [
          IconButton(
            tooltip: 'Sinkronisasi Data',
            onPressed: () {
              context.pushNamed('sync-status', extra: selected);
            },
            color: colorScheme.primary,
            icon: const Icon(Icons.sync_rounded, size: 22),
          ),
        ],
      ),
      body: AppContentLayout(
        child: SafeArea(
          top: false,
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            children: [
                    _buildPlantBanner(
                      context,
                      selected,
                      imagePath: imagePath,
                      plantName: plantName,
                      plantLocation: plantLocation,
                      historyCount: records.length,
                    ),
                    const SizedBox(height: 22),
                    _buildSectionHeader(context, records.length),
                    const SizedBox(height: 12),
                    if (records.isEmpty)
                      _buildEmptyState(context)
                    else
                      ...records.map(
                        (record) => HistoryCard(
                          record: record,
                          onTap: () {
                            context.pushNamed('history-detail', extra: record);
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
            bottomNavigationBar: const MainBottomNavigation(currentIndex: 2),
          );
        }

  Widget _buildPlantAvatar(
    BuildContext context,
    String? imagePath, {
    double size = 58,
  }) {
    if (imagePath != null && File(imagePath).existsSync()) {
      return Container(
        width: size,
        height: size,
        clipBehavior: Clip.antiAlias,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
        ),
        child: Image.file(
          File(imagePath),
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) =>
              _buildDefaultPlantAvatar(context, size: size),
        ),
      );
    }
    return _buildDefaultPlantAvatar(context, size: size);
  }

  Widget _buildDefaultPlantAvatar(BuildContext context, {double size = 58}) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: isDark
            ? colorScheme.primary.withValues(alpha: 0.22)
            : const Color(0xFFDCEFD9),
        shape: BoxShape.circle,
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(
            Icons.eco_rounded,
            color: colorScheme.primary,
            size: size * 0.55,
          ),
          Positioned(
            right: size * 0.28,
            bottom: size * 0.25,
            child: Container(
              width: size * 0.18,
              height: size * 0.18,
              decoration: BoxDecoration(
                color: colorScheme.error,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlantBanner(
    BuildContext context,
    HistoryPlant selected, {
    String? imagePath,
    String? plantName,
    String? plantLocation,
    required int historyCount,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final name = plantName ?? selected.name;
    final location = plantLocation ?? selected.location;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark
            ? colorScheme.primary.withValues(alpha: 0.14)
            : const Color(0xFFE8F5E9),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildPlantAvatar(context, imagePath, size: 60),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colorScheme.onSurface,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  location,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colorScheme.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '$historyCount hasil pemeriksaan',
                  style: TextStyle(
                    color: colorScheme.primary,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(BuildContext context, int historyCount) {
    final colorScheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: Text(
            'Semua Riwayat',
            style: TextStyle(
              color: colorScheme.onSurface,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: colorScheme.outlineVariant),
          ),
          child: Text(
            '$historyCount scan',
            style: TextStyle(
              color: colorScheme.primary,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 42),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        children: [
          Icon(
            Icons.history_rounded,
            size: 48,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Text(
            'Belum ada riwayat pemeriksaan.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colorScheme.onSurface,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            'Lakukan scan daun untuk menambahkan riwayat.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colorScheme.onSurfaceVariant,
              fontSize: 12,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}
