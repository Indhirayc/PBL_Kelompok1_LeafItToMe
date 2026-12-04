import 'dart:io';

import 'package:flutter/material.dart';

import '../models/plant.dart';

class PlantCard extends StatelessWidget {
  final Plant plant;
  final VoidCallback onTapDetail;
  final EdgeInsetsGeometry margin;

  const PlantCard({
    super.key,
    required this.plant,
    required this.onTapDetail,
    this.margin = const EdgeInsets.only(bottom: 14),
  });

  static const Color primaryGreen = Color(0xFF2F7D4A);
  static const Color darkGreen = Color(0xFF183E2D);
  static const Color secondaryText = Color(0xFF75857B);
  static const Color borderColor = Color(0xFFE3EAE4);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final bool isHealthy = plant.status.toLowerCase() == 'sehat';
    final healthyBadgeBg =
        isDark ? const Color(0xFF193221) : const Color(0xFFE8F5E9);
    final healthyBadgeBorder =
        isDark ? const Color(0xFF2D593A) : const Color(0xFFC8E6C9);
    final healthyColor =
        isDark ? const Color(0xFF66BB6A) : const Color(0xFF2E7D32);
    final attentionBadgeBg =
        isDark ? const Color(0xFF332512) : const Color(0xFFFFF3E0);
    final attentionBadgeBorder =
        isDark ? const Color(0xFF664B22) : const Color(0xFFFFE0B2);
    final attentionColor =
        isDark ? const Color(0xFFFFB74D) : const Color(0xFFED6C02);

    return Container(
      margin: margin,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colorScheme.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // ── BARIS ATAS: Avatar + Nama + ID + Badge Status ──
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Avatar Ikon Lingkaran
              Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: isHealthy ? healthyBadgeBg : attentionBadgeBg,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color:
                        isHealthy ? healthyBadgeBorder : attentionBadgeBorder,
                    width: 1.2,
                  ),
                ),
                child: plant.imagePath != null &&
                        File(plant.imagePath!).existsSync()
                    ? Image.file(
                        File(plant.imagePath!),
                        width: 48,
                        height: 48,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) => Icon(
                          Icons.eco_rounded,
                          color: isHealthy ? healthyColor : attentionColor,
                          size: 26,
                        ),
                      )
                    : Icon(
                        Icons.eco_rounded,
                        color: isHealthy ? healthyColor : attentionColor,
                        size: 26,
                      ),
              ),
              const SizedBox(width: 14),
              // Detail Teks & Badge Status
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      plant.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        // Badge Chip Status dengan indikator dot
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color:
                                isHealthy ? healthyBadgeBg : attentionBadgeBg,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: isHealthy
                                  ? healthyBadgeBorder
                                  : attentionBadgeBorder,
                              width: 0.8,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color:
                                      isHealthy ? healthyColor : attentionColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                plant.status,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color:
                                      isHealthy ? healthyColor : attentionColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Divider(height: 1, color: colorScheme.outlineVariant),
          const SizedBox(height: 10),
          // ── BARIS BAWAH: Tanggal Pemeriksaan + Tombol 'Lihat Detail ›' ──
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Pemeriksaan terakhir',
                      style: TextStyle(
                        fontSize: 11,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      plant.lastInspectionDate,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: colorScheme.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
              // Tombol Lihat Detail Berbentuk Pill
              OutlinedButton(
                onPressed: onTapDetail,
                style: OutlinedButton.styleFrom(
                  foregroundColor: colorScheme.primary,
                  side: BorderSide(color: colorScheme.primary, width: 1),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  minimumSize: const Size(0, 36),
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: const [
                    Text(
                      'Lihat Detail',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(width: 4),
                    Icon(Icons.chevron_right_rounded, size: 16),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
