import 'package:flutter/material.dart';

enum AppFeedbackType {
  success,
  warning,
  error,
  info,
  loading,
}

abstract final class AppFeedback {
  static void showSuccess(
    BuildContext context,
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    _showSnackBar(
      context,
      message,
      AppFeedbackType.success,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  static void showWarning(
    BuildContext context,
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    _showSnackBar(
      context,
      message,
      AppFeedbackType.warning,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  static void showError(
    BuildContext context,
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    _showSnackBar(
      context,
      message,
      AppFeedbackType.error,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  static void showInfo(
    BuildContext context,
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    _showSnackBar(
      context,
      message,
      AppFeedbackType.info,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  static void showLoading(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 10),
  }) {
    _showSnackBar(
      context,
      message,
      AppFeedbackType.loading,
      duration: duration,
    );
  }

  static void hide(BuildContext context) {
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
  }

  static void _showSnackBar(
    BuildContext context,
    String message,
    AppFeedbackType type, {
    Duration duration = const Duration(seconds: 3),
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = _FeedbackPalette.of(type, isDark: isDark);

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          elevation: 4,
          backgroundColor: palette.snackBackground,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: palette.border, width: 1),
          ),
          duration: duration,
          action: (actionLabel != null && onAction != null)
              ? SnackBarAction(
                  label: actionLabel,
                  textColor: palette.snackForeground,
                  onPressed: onAction,
                )
              : null,
          content: Row(
            children: [
              if (type == AppFeedbackType.loading)
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: palette.snackForeground,
                  ),
                )
              else
                Icon(palette.icon, color: palette.snackForeground, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(
                    color: palette.snackForeground,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
  }

  static Future<bool> confirm(
    BuildContext context, {
    required String title,
    required String message,
    String confirmLabel = 'Lanjutkan',
    String cancelLabel = 'Batal',
    bool isDestructive = false,
    IconData? icon,
  }) async {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final accentColor = isDestructive
        ? (isDark ? const Color(0xFFEF5350) : const Color(0xFFD32F2F))
        : colorScheme.primary;
    final iconBg = isDestructive
        ? accentColor.withValues(alpha: isDark ? 0.2 : 0.1)
        : colorScheme.primary.withValues(alpha: isDark ? 0.2 : 0.12);

    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: colorScheme.surface,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
          contentPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
          actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
          title: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  icon ??
                      (isDestructive
                          ? Icons.warning_amber_rounded
                          : Icons.help_outline_rounded),
                  color: accentColor,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            message,
            style: TextStyle(
              fontSize: 13.5,
              height: 1.5,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(
                cancelLabel,
                style: TextStyle(
                  color: colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: accentColor,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                confirmLabel,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        );
      },
    );
    return result ?? false;
  }
}

class AppStatusBanner extends StatelessWidget {
  const AppStatusBanner({
    super.key,
    required this.message,
    this.type = AppFeedbackType.warning,
    this.title,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final AppFeedbackType type;
  final String? title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = _FeedbackPalette.of(type, isDark: isDark);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.bannerBackground,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(palette.icon, color: palette.accent, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null && title!.isNotEmpty) ...[
                  Text(
                    title!,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: palette.bannerText,
                    ),
                  ),
                  const SizedBox(height: 2),
                ],
                Text(
                  message,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.4,
                    color: palette.bannerText,
                  ),
                ),
                if (actionLabel != null && onAction != null) ...[
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: onAction,
                    style: TextButton.styleFrom(
                      foregroundColor: palette.accent,
                      padding: EdgeInsets.zero,
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      actionLabel!,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FeedbackPalette {
  const _FeedbackPalette({
    required this.icon,
    required this.accent,
    required this.border,
    required this.bannerBackground,
    required this.bannerText,
    required this.snackBackground,
    required this.snackForeground,
  });

  final IconData icon;
  final Color accent;
  final Color border;
  final Color bannerBackground;
  final Color bannerText;
  final Color snackBackground;
  final Color snackForeground;

  factory _FeedbackPalette.of(AppFeedbackType type, {required bool isDark}) {
    return switch (type) {
      AppFeedbackType.success => _FeedbackPalette(
          icon: Icons.check_circle_rounded,
          accent: isDark ? const Color(0xFF66BB6A) : const Color(0xFF2E7D32),
          border: isDark ? const Color(0xFF2E5937) : const Color(0xFFC8E6C9),
          bannerBackground:
              isDark ? const Color(0xFF16291C) : const Color(0xFFF1F8E9),
          bannerText:
              isDark ? const Color(0xFFDCEFE0) : const Color(0xFF1B5E20),
          snackBackground:
              isDark ? const Color(0xFF1D4627) : const Color(0xFF2E7D32),
          snackForeground: Colors.white,
        ),
      AppFeedbackType.warning => _FeedbackPalette(
          icon: Icons.warning_amber_rounded,
          accent: isDark ? const Color(0xFFFFB74D) : const Color(0xFFE65100),
          border: isDark ? const Color(0xFF664B22) : const Color(0xFFFFE0B2),
          bannerBackground:
              isDark ? const Color(0xFF2B2214) : const Color(0xFFFFF8E1),
          bannerText:
              isDark ? const Color(0xFFFFE6BF) : const Color(0xFF7A4B00),
          snackBackground:
              isDark ? const Color(0xFF5D3A00) : const Color(0xFFEF6C00),
          snackForeground: Colors.white,
        ),
      AppFeedbackType.error => _FeedbackPalette(
          icon: Icons.error_outline_rounded,
          accent: isDark ? const Color(0xFFEF9A9A) : const Color(0xFFD32F2F),
          border: isDark ? const Color(0xFF6B2A2A) : const Color(0xFFFFCDD2),
          bannerBackground:
              isDark ? const Color(0xFF2E1717) : const Color(0xFFFFEBEE),
          bannerText:
              isDark ? const Color(0xFFFFD8D8) : const Color(0xFFB71C1C),
          snackBackground:
              isDark ? const Color(0xFF7A1F1F) : const Color(0xFFD32F2F),
          snackForeground: Colors.white,
        ),
      AppFeedbackType.info => _FeedbackPalette(
          icon: Icons.info_outline_rounded,
          accent: isDark ? const Color(0xFF81C784) : const Color(0xFF2F7D4A),
          border: isDark ? const Color(0xFF2B4A38) : const Color(0xFFD5E6DA),
          bannerBackground:
              isDark ? const Color(0xFF19261E) : const Color(0xFFF2F8F4),
          bannerText:
              isDark ? const Color(0xFFD8E9DE) : const Color(0xFF183E2D),
          snackBackground:
              isDark ? const Color(0xFF203328) : const Color(0xFF183E2D),
          snackForeground: Colors.white,
        ),
      AppFeedbackType.loading => _FeedbackPalette(
          icon: Icons.hourglass_top_rounded,
          accent: isDark ? const Color(0xFF81C784) : const Color(0xFF2F7D4A),
          border: isDark ? const Color(0xFF2B4A38) : const Color(0xFFD5E6DA),
          bannerBackground:
              isDark ? const Color(0xFF19261E) : const Color(0xFFF2F8F4),
          bannerText:
              isDark ? const Color(0xFFD8E9DE) : const Color(0xFF183E2D),
          snackBackground:
              isDark ? const Color(0xFF203328) : const Color(0xFF183E2D),
          snackForeground: Colors.white,
        ),
    };
  }
}
