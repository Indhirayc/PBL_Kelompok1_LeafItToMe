import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme/app_breakpoints.dart';
import '../models/plant.dart';
import '../providers/plant_provider.dart';
import '../widgets/plant_activity_stats_row.dart';
import '../widgets/plant_card.dart';
import '../../../../core/widgets/app_content_layout.dart';
import '../../../../core/widgets/main_bottom_navigation.dart';
import '../../tutorial/data/tutorial_steps.dart';
import '../../tutorial/presentation/widgets/tutorial_target.dart';

class PlantListPage extends ConsumerWidget {
  const PlantListPage({super.key});

  Future<void> _openAddPlant(BuildContext context, WidgetRef ref) async {
    try {
      final nextId = await ref.read(plantProvider.notifier).nextPlantId();
      if (context.mounted) {
        context.pushNamed('add-plant', extra: nextId);
      }
    } catch (error, stackTrace) {
      debugPrint('Gagal menyiapkan ID tanaman: $error\n$stackTrace');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Form tambah tanaman belum dapat dibuka.'),
          ),
        );
      }
    }
  }

  Widget _buildPlantsContent(
    BuildContext context,
    WidgetRef ref,
    List<Plant> plants,
  ) {
    final stats =
        ref.watch(plantActivityStatsProvider).value ?? PlantActivityStats.empty;

    return Column(
      children: [
        PlantActivityStatsRow(stats: stats),
        const SizedBox(height: 16),
        Expanded(child: _buildPlantList(context, ref, plants)),
      ],
    );
  }

  Widget _buildPlantState(BuildContext context, WidgetRef ref) {
    final plantsAsync = ref.watch(plantProvider);
    return plantsAsync.when(
      loading: () => const Center(
        child: CircularProgressIndicator(color: Color(0xFF2F7D4A)),
      ),
      error: (error, stackTrace) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Tanaman belum dapat dimuat. Silakan coba lagi.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFF75857B), fontSize: 14),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => ref.read(plantProvider.notifier).refreshPlants(),
              child: const Text('Coba Lagi'),
            ),
          ],
        ),
      ),
      data: (plants) => _buildPlantsContent(context, ref, plants),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plantsAsync = ref.watch(plantProvider);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: AppContentLayout(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 16),
                // Bagian Header & Tombol Tambah
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "Tanamanku",
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colorScheme.onSurface,
                                fontSize: 22,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              "Pantau kondisi dan riwayat setiap tanaman.",
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colorScheme.onSurfaceVariant,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      TutorialTarget(
                        id: TutorialTargetId.addPlantButton,
                        child: SizedBox(
                          height: 36,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: colorScheme.primary,
                              foregroundColor: colorScheme.onPrimary,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                              minimumSize: const Size(0, 36),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              elevation: 1,
                              shadowColor: const Color(
                                0xFF2F7D4A,
                              ).withValues(alpha: 0.35),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                            ),
                            onPressed: plantsAsync.hasValue
                                ? () => _openAddPlant(context, ref)
                                : null,
                            icon: const Icon(Icons.add_rounded, size: 16),
                            label: const Text(
                              "Tambah",
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Expanded(child: _buildPlantState(context, ref)),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: const MainBottomNavigation(currentIndex: 2),
    );
  }

  Widget _buildPlantList(
    BuildContext context,
    WidgetRef ref,
    List<Plant> plants,
  ) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    if (plants.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: isDark
                      ? colorScheme.primary.withValues(alpha: 0.18)
                      : const Color(0xFFE8F5E9),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isDark
                        ? colorScheme.primary.withValues(alpha: 0.4)
                        : const Color(0xFFC8E6C9),
                    width: 1.5,
                  ),
                ),
                child: Icon(
                  Icons.yard_outlined,
                  size: 34,
                  color: colorScheme.primary,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                "Belum ada data tanaman.",
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                "Tekan tombol Tambah untuk membuat baru dan mulai memantau tanaman tomatmu.",
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  color: colorScheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final isTablet = MediaQuery.sizeOf(context).width >= AppBreakpoints.tablet;

    Widget buildPlantCard(Plant plant, {bool isFirst = false}) {
      final card = PlantCard(
        plant: plant,
        margin: EdgeInsets.only(bottom: isTablet ? 0 : 14),
        onTapDetail: () {
          context.pushNamed(
            'plant-detail',
            pathParameters: {'plantId': plant.id},
          );
        },
      );
      if (!isFirst) return card;
      return TutorialTarget(
        id: TutorialTargetId.inspectPlantButton,
        child: card,
      );
    }

    if (isTablet) {
      return GridView.builder(
        padding: const EdgeInsets.only(bottom: 16),
        itemCount: plants.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          mainAxisExtent: 200,
        ),
        itemBuilder: (context, index) =>
            buildPlantCard(plants[index], isFirst: index == 0),
      );
    }

    return ListView.builder(
      itemCount: plants.length,
      itemBuilder: (context, index) =>
          buildPlantCard(plants[index], isFirst: index == 0),
    );
  }
}
