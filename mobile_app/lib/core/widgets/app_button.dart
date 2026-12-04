import 'package:flutter/material.dart';

enum AppButtonVariant { primary, secondary, destructive }

class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.isLoading = false,
    this.icon,
    this.width = double.infinity,
    this.height = 50,
    this.variant = AppButtonVariant.primary,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool isLoading;
  final IconData? icon;
  final double? width;
  final double height;
  final AppButtonVariant variant;

  Widget _buildContent(Color indicatorColor) {
    if (isLoading) {
      return SizedBox(
        width: 22,
        height: 22,
        child: CircularProgressIndicator(
          color: indicatorColor,
          strokeWidth: 2.5,
        ),
      );
    }

    final buttonText = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
    );

    if (icon == null) {
      return buttonText;
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18),
        const SizedBox(width: 8),
        Flexible(child: buttonText),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final primaryColor = colorScheme.primary;
    final destructiveColor = colorScheme.error;
    final disabledBackgroundColor = isDark
        ? primaryColor.withValues(alpha: 0.35)
        : const Color(0xFFA8CDB2);
    final disabledForegroundColor = isDark
        ? colorScheme.onSurfaceVariant
        : const Color(0xFF45624D);
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(13),
    );

    final Widget button = switch (variant) {
      AppButtonVariant.primary => ElevatedButton(
        onPressed: isLoading ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: primaryColor,
          foregroundColor: colorScheme.onPrimary,
          disabledBackgroundColor: disabledBackgroundColor,
          disabledForegroundColor: disabledForegroundColor,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          shape: buttonShape,
        ),
        child: _buildContent(
          isLoading ? disabledForegroundColor : colorScheme.onPrimary,
        ),
      ),
      AppButtonVariant.secondary => OutlinedButton(
        onPressed: isLoading ? null : onPressed,
        style: OutlinedButton.styleFrom(
          backgroundColor: colorScheme.surface,
          foregroundColor: primaryColor,
          disabledForegroundColor: disabledForegroundColor,
          side: BorderSide(color: primaryColor, width: 1),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          shape: buttonShape,
        ),
        child: _buildContent(primaryColor),
      ),
      AppButtonVariant.destructive => OutlinedButton(
        onPressed: isLoading ? null : onPressed,
        style: OutlinedButton.styleFrom(
          backgroundColor: colorScheme.surface,
          foregroundColor: destructiveColor,
          disabledForegroundColor: destructiveColor.withValues(alpha: 0.6),
          side: BorderSide(color: destructiveColor, width: 1),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          shape: buttonShape,
        ),
        child: _buildContent(destructiveColor),
      ),
    };

    return SizedBox(width: width, height: height, child: button);
  }
}
