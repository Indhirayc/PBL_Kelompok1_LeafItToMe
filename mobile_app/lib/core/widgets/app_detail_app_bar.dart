import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// AppBar standar untuk halaman detail dan alur pemeriksaan/penanganan,
/// menyamakan ukuran, jarak, tipografi, dan tombol kembali dengan Detail Penyakit.
class AppDetailAppBar extends StatelessWidget implements PreferredSizeWidget {
  const AppDetailAppBar({
    super.key,
    required this.title,
    this.onBack,
    this.fallbackRoute,
    this.fallbackExtra,
    this.actions,
  });

  final String title;
  final VoidCallback? onBack;
  final String? fallbackRoute;
  final Object? fallbackExtra;
  final List<Widget>? actions;

  @override
  Size get preferredSize => const Size.fromHeight(56);

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return AppBar(
      toolbarHeight: 56,
      backgroundColor: colorScheme.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      leading: IconButton(
        tooltip: 'Kembali',
        icon: Icon(
          Icons.arrow_back_ios_new_rounded,
          color: colorScheme.onSurface,
          size: 20,
        ),
        onPressed: onBack ??
            () {
              if (context.canPop()) {
                context.pop();
              } else if (fallbackRoute != null) {
                context.goNamed(fallbackRoute!, extra: fallbackExtra);
              }
            },
      ),
      title: Text(
        title,
        style: TextStyle(
          color: colorScheme.onSurface,
          fontSize: 20,
          fontWeight: FontWeight.bold,
        ),
      ),
      centerTitle: false,
      titleSpacing: 0,
      actions: actions,
    );
  }
}
