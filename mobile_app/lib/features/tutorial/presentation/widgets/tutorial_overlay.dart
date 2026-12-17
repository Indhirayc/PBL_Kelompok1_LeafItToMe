import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/tutorial_steps.dart';

class TutorialSpotlightOverlay extends StatelessWidget {
  const TutorialSpotlightOverlay({
    super.key,
    required this.step,
    required this.stepIndex,
    required this.totalSteps,
    required this.description,
    this.targetRect,
    required this.onNext,
    required this.onPrevious,
    required this.onSkip,
  });

  final TutorialStep step;
  final int stepIndex;
  final int totalSteps;
  final String description;
  final Rect? targetRect;
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final VoidCallback onSkip;

  static const Color _highlightGreen = Color(0xFF66BB6A);

  bool get _isFirst => stepIndex == 0;
  bool get _isLast => stepIndex >= totalSteps - 1;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final screenSize = media.size;
    final safePadding = media.padding;
    final paddedRect = targetRect?.inflate(6);

    return Material(
      type: MaterialType.transparency,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Backdrop gelap dengan lubang transparan pada area target
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {},
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0.0, end: 1.0),
              duration: const Duration(milliseconds: 220),
              builder: (context, opacity, _) {
                return CustomPaint(
                  size: screenSize,
                  painter: _SpotlightPainter(
                    targetRect: paddedRect,
                    borderRadius: step.borderRadius,
                    overlayColor: Colors.black.withValues(alpha: 0.72 * opacity),
                    borderColor: _highlightGreen.withValues(alpha: opacity),
                  ),
                );
              },
            ),
          ),

          // Kartu penjelasan tutorial yang selalu aman di dalam layar
          _buildPositionedCard(screenSize, safePadding, paddedRect),
        ],
      ),
    );
  }

  Widget _buildPositionedCard(
    Size screenSize,
    EdgeInsets safePadding,
    Rect? paddedRect,
  ) {
    final maxCardWidth = math.min(400.0, screenSize.width - 32);
    final horizontalMargin = (screenSize.width - maxCardWidth) / 2;

    if (paddedRect == null) {
      return SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxCardWidth),
              child: _buildCard(),
            ),
          ),
        ),
      );
    }

    final topSpace = paddedRect.top - safePadding.top - 16;
    final bottomSpace =
        screenSize.height - safePadding.bottom - paddedRect.bottom - 16;
    final placeAbove = topSpace >= bottomSpace;

    return Positioned(
      left: horizontalMargin,
      right: horizontalMargin,
      top: placeAbove ? safePadding.top + 12 : paddedRect.bottom + 14,
      bottom: placeAbove
          ? (screenSize.height - paddedRect.top + 14)
          : safePadding.bottom + 12,
      child: Align(
        alignment: placeAbove ? Alignment.bottomCenter : Alignment.topCenter,
        child: SingleChildScrollView(
          child: _buildCard(),
        ),
      ),
    );
  }

  Widget _buildCard() {
    return Builder(
      builder: (context) {
        final theme = Theme.of(context);
        final colorScheme = theme.colorScheme;
        final isDark = theme.brightness == Brightness.dark;

        return Container(
          key: const Key('tutorialCard'),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: colorScheme.outlineVariant, width: 1.2),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.22),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? colorScheme.primary.withValues(alpha: 0.2)
                            : const Color(0xFFE8F5E9),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        'Langkah ${stepIndex + 1} dari $totalSteps',
                        style: TextStyle(
                          color: colorScheme.primary,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (!_isLast)
                      TextButton(
                        key: const Key('tutorialSkipButton'),
                        onPressed: onSkip,
                        style: TextButton.styleFrom(
                          foregroundColor: colorScheme.onSurfaceVariant,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          minimumSize: const Size(0, 30),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text(
                          'Lewati Tutorial',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(
                step.title,
                style: TextStyle(
                  color: colorScheme.onSurface,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                description,
                style: TextStyle(
                  color: colorScheme.onSurfaceVariant,
                  fontSize: 13.5,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  for (int i = 0; i < totalSteps; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      margin: const EdgeInsets.only(right: 5),
                      width: i == stepIndex ? 18 : 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: i == stepIndex
                            ? colorScheme.primary
                            : colorScheme.outlineVariant,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  if (!_isFirst) ...[
                    OutlinedButton(
                      key: const Key('tutorialPrevButton'),
                      onPressed: onPrevious,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colorScheme.primary,
                        side: BorderSide(color: colorScheme.outlineVariant),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                      ),
                      child: const Text(
                        'Sebelumnya',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: ElevatedButton(
                      key: const Key('tutorialNextButton'),
                      onPressed: onNext,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: colorScheme.primary,
                        foregroundColor: colorScheme.onPrimary,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                      ),
                      child: Text(
                        _isLast ? 'Mulai Menggunakan Aplikasi' : 'Selanjutnya',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SpotlightPainter extends CustomPainter {
  _SpotlightPainter({
    required this.targetRect,
    required this.borderRadius,
    required this.overlayColor,
    required this.borderColor,
  });

  final Rect? targetRect;
  final double borderRadius;
  final Color overlayColor;
  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    final fullPath = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height));

    if (targetRect == null) {
      canvas.drawPath(fullPath, Paint()..color = overlayColor);
      return;
    }

    final rrect = RRect.fromRectAndRadius(
      targetRect!,
      Radius.circular(borderRadius),
    );
    final holePath = Path()..addRRect(rrect);
    final combined = Path.combine(PathOperation.difference, fullPath, holePath);

    canvas.drawPath(combined, Paint()..color = overlayColor);

    final glowPaint = Paint()
      ..color = borderColor.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6;
    canvas.drawRRect(rrect.inflate(2), glowPaint);

    final borderPaint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;
    canvas.drawRRect(rrect, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _SpotlightPainter oldDelegate) {
    return oldDelegate.targetRect != targetRect ||
        oldDelegate.overlayColor != overlayColor ||
        oldDelegate.borderColor != borderColor;
  }
}
