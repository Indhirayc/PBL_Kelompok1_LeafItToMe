import 'package:flutter/material.dart';

import '../providers/plant_provider.dart';

class PlantActivityStatsRow extends StatelessWidget {
  const PlantActivityStatsRow({
    super.key,
    required this.stats,
  });

  final PlantActivityStats stats;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final cards = [
      _StatData(
        title: 'Total Tanaman',
        value: '${stats.totalPlants}',
        accentColor: isDark ? const Color(0xFF55B7AE) : const Color(0xFF2F9088),
        bgColor: isDark ? const Color(0xFF1B2E2C) : const Color(0xFFEDF7F6),
        borderColor: isDark ? const Color(0xFF2E4E4A) : const Color(0xFFCBE5E2),
      ),
      _StatData(
        title: 'Kondisi Sehat',
        value: '${stats.healthyCount}',
        accentColor: isDark ? const Color(0xFF76C893) : const Color(0xFF2F7D4A),
        bgColor: isDark ? const Color(0xFF1A3024) : const Color(0xFFEFF8F1),
        borderColor: isDark ? const Color(0xFF2E523E) : const Color(0xFFC7E6CD),
      ),
      _StatData(
        title: 'Perlu Perhatian',
        value: '${stats.attentionCount}',
        accentColor: isDark ? const Color(0xFFE6B76B) : const Color(0xFFB7791F),
        bgColor: isDark ? const Color(0xFF2C2418) : const Color(0xFFFDF6EA),
        borderColor: isDark ? const Color(0xFF5A4628) : const Color(0xFFF2DCB8),
      ),
    ];

    return Row(
      children: [
        for (var i = 0; i < cards.length; i++) ...[
          Expanded(child: _StatCard(data: cards[i])),
          if (i < cards.length - 1) const SizedBox(width: 10),
        ],
      ],
    );
  }
}

class _StatData {
  const _StatData({
    required this.title,
    required this.value,
    required this.accentColor,
    required this.bgColor,
    required this.borderColor,
  });

  final String title;
  final String value;
  final Color accentColor;
  final Color bgColor;
  final Color borderColor;
}

class _StatCard extends StatelessWidget {
  const _StatCard({required this.data});

  final _StatData data;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      constraints: const BoxConstraints(minHeight: 76),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      decoration: BoxDecoration(
        color: data.bgColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: data.borderColor),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            data.value,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: data.accentColor,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            data.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}
