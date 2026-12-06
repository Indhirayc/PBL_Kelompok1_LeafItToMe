import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../../../app/theme/app_breakpoints.dart';
import '../../../../app/theme/theme_provider.dart';
import '../../../../core/cache/cached_network_image_view.dart';
import '../../../../core/providers/auth_providers.dart';
import '../../../../core/services/notification_service.dart';
import '../../../../core/widgets/app_content_layout.dart';
import '../../../../core/widgets/app_feedback.dart';
import '../../../../data/models/user_model.dart';
import '../../../history/data/history_data.dart';
import '../../../plants/providers/plant_provider.dart';
import '../../../plants/widgets/plant_activity_stats_row.dart';
import '../../../tutorial/data/tutorial_steps.dart';
import '../../../tutorial/presentation/controllers/tutorial_controller.dart';
import '../../../tutorial/presentation/widgets/tutorial_target.dart';
import '../widgets/profile_menu_tile.dart';
import '../../../../core/widgets/main_bottom_navigation.dart';

FirebaseApp? _defaultFirebaseApp() {
  for (final app in Firebase.apps) {
    if (app.name == '[DEFAULT]') {
      return app;
    }
  }
  return null;
}

FirebaseAuth? _firebaseAuth() {
  final app = _defaultFirebaseApp();
  return app == null ? null : FirebaseAuth.instanceFor(app: app);
}

class ProfilePage extends ConsumerWidget {
  const ProfilePage({super.key});

  Future<void> _showLogoutDialog(BuildContext context, WidgetRef ref) async {
    final shouldLogout = await AppFeedback.confirm(
      context,
      title: 'Keluar dari akun?',
      message: 'Apakah kamu yakin ingin keluar dari akun LeafItToMe?',
      confirmLabel: 'Keluar',
      cancelLabel: 'Batal',
      isDestructive: true,
      icon: Icons.logout_rounded,
    );

    if (shouldLogout) {
      try {
        await ref.read(userRepositoryProvider).logout();
      } catch (e) {
        debugPrint('Gagal logout: $e');
      }
      HistoryData.clearSessionCache();
      TutorialController.instance.clearSession();
      await LocalNotificationService.instance.cancelAll();
      await ref.read(themeModeProvider.notifier).resetToDefault();
      if (context.mounted) {
        context.goNamed('onboarding');
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: theme.scaffoldBackgroundColor,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        titleSpacing: 20,
        title: Text(
          'Profil',
          style: TextStyle(
            color: colorScheme.onSurface,
            fontSize: 22,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: AppContentLayout(
        alignment: Alignment.topCenter,
        child: SafeArea(
          top: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isTablet =
                  constraints.maxWidth >= AppBreakpoints.tablet ||
                  MediaQuery.sizeOf(context).width >= AppBreakpoints.tablet;

              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.start,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isTablet)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: TutorialTarget(
                              id: TutorialTargetId.profileOverview,
                              child: _buildProfileCard(context, ref),
                            ),
                          ),
                          const SizedBox(width: 24),
                          const Expanded(child: _ActivitySection()),
                        ],
                      )
                    else ...[
                      TutorialTarget(
                        id: TutorialTargetId.profileOverview,
                        child: _buildProfileCard(context, ref),
                      ),
                      const SizedBox(height: 24),
                      const _ActivitySection(),
                    ],
                    const SizedBox(height: 24),
                    const _SectionTitle(title: 'Pengaturan Akun'),
                    const SizedBox(height: 12),
                    _buildAccountMenu(context, ref),
                    const SizedBox(height: 26),
                    _buildLogoutButton(context, ref),
                  ],
                ),
              );
            },
          ),
        ),
      ),
      // Profil merupakan menu keempat, sehingga index-nya 3.
      bottomNavigationBar: const MainBottomNavigation(currentIndex: 3),
    );
  }

  Widget _buildProfileCard(BuildContext context, WidgetRef ref) {
    final userRepo = ref.watch(userRepositoryProvider);
    final isPhp = userRepo.usesPhpAuth;
    final initialPhpUser = isPhp ? userRepo.currentSession?.user : null;
    final auth = isPhp ? null : _firebaseAuth();
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return StreamBuilder<dynamic>(
      stream: isPhp
          ? userRepo.authStateChanges
          : (auth?.userChanges() ?? const Stream<User?>.empty()),
      initialData: isPhp ? initialPhpUser : null,
      builder: (context, snapshot) {
        final phpUser = isPhp
            ? (snapshot.data is UserModel
                ? snapshot.data as UserModel
                : userRepo.currentSession?.user)
            : null;
        final user = isPhp ? null : (snapshot.data as User? ?? auth?.currentUser);
        final displayName = phpUser != null
            ? (phpUser.namaLengkap.trim().isNotEmpty
                ? phpUser.namaLengkap.trim()
                : phpUser.email.split('@').first)
            : (user?.displayName != null && user!.displayName!.trim().isNotEmpty)
            ? user.displayName!.trim()
            : (user?.email?.split('@').first ?? 'Pengguna');
        final email = phpUser?.email ?? user?.email ?? 'Email tidak tersedia';
        final photoUrl = (phpUser != null && phpUser.fotoProfil.isNotEmpty)
            ? phpUser.fotoProfil
            : (!isPhp ? user?.photoURL : null);
        final hasRenderablePhoto = _hasRenderablePhoto(photoUrl);

        return Container(
          key: const Key('profileOverviewCard'),
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: isDark
                  ? [
                      colorScheme.surface,
                      Color.lerp(colorScheme.surface, colorScheme.primary, 0.06)!,
                    ]
                  : const [Colors.white, Color(0xFFF7FAF7)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: colorScheme.outlineVariant),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.16 : 0.04),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 72,
                height: 72,
                padding: hasRenderablePhoto
                    ? EdgeInsets.zero
                    : const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: isDark
                      ? colorScheme.primary.withValues(alpha: 0.16)
                      : const Color(0xFFEAF5EB),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isDark
                        ? colorScheme.primary.withValues(alpha: 0.35)
                        : const Color(0xFFC7E6CC),
                    width: 1.5,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: colorScheme.primary.withValues(alpha: 0.10),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: ClipOval(
                  child: _buildAvatarWidget(context, photoUrl),
                ),
              ),
              const SizedBox(width: 15),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colorScheme.onSurface,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colorScheme.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 32,
                      child: OutlinedButton.icon(
                        onPressed: () {
                          context.pushNamed('personal-information');
                        },
                        icon: const Icon(Icons.edit_outlined, size: 14),
                        label: const Text('Edit Profil'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: colorScheme.primary,
                          side: BorderSide(
                            color: colorScheme.primary.withValues(alpha: 0.35),
                          ),
                          backgroundColor: colorScheme.surface,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          textStyle: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  bool _hasRenderablePhoto(String? photoURL) {
    if (photoURL == null || photoURL.isEmpty) {
      return false;
    }
    if (File(photoURL).existsSync()) {
      return true;
    }
    final uri = Uri.tryParse(photoURL);
    return uri != null &&
        uri.hasScheme &&
        (uri.scheme == 'http' || uri.scheme == 'https');
  }

  Widget _buildAvatarWidget(BuildContext context, String? photoURL) {
    if (photoURL != null && photoURL.isNotEmpty) {
      if (File(photoURL).existsSync()) {
        return Image.file(
          File(photoURL),
          width: 72,
          height: 72,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) =>
              _buildFallbackLogo(context),
        );
      } else if (_hasRenderablePhoto(photoURL)) {
        return CachedNetworkImageView(
          imageUrl: photoURL,
          width: 72,
          height: 72,
          fit: BoxFit.cover,
          fallbackBuilder: _buildFallbackLogo,
        );
      }
    }
    return _buildFallbackLogo(context);
  }

  Widget _buildFallbackLogo(BuildContext context) {
    return Image.asset(
      'assets/images/splash/leafittome_logo.png',
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      errorBuilder: (context, error, stackTrace) {
        return Icon(
          Icons.person_rounded,
          color: Theme.of(context).colorScheme.primary,
          size: 40,
        );
      },
    );
  }

  Widget _buildAccountMenu(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final isTablet = MediaQuery.sizeOf(context).width >= AppBreakpoints.tablet;
    final items = _buildAccountMenuItems(context, ref, isTablet: isTablet);

    return LayoutBuilder(
      builder: (context, constraints) {
        if (isTablet) {
          final itemWidth = (constraints.maxWidth - 16) / 2;
          return Wrap(
            spacing: 16,
            runSpacing: 12,
            children: [
              for (final item in items)
                SizedBox(
                  width: itemWidth,
                  child: Container(
                    decoration: BoxDecoration(
                      color: colorScheme.surface,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: colorScheme.outlineVariant),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.03),
                          blurRadius: 14,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    child: item,
                  ),
                ),
            ],
          );
        }

        return Container(
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: colorScheme.outlineVariant),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.03),
                blurRadius: 14,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Column(children: items),
        );
      },
    );
  }

  List<Widget> _buildAccountMenuItems(
    BuildContext context,
    WidgetRef ref, {
    required bool isTablet,
  }) {
    final currentThemeMode = ref.watch(themeModeProvider);

    return [
      ProfileMenuTile(
        icon: Icons.manage_accounts_outlined,
        title: 'Informasi & Keamanan',
        subtitle: 'Informasi pribadi dan ganti kata sandi',
        showDivider: !isTablet,
        onTap: () => context.pushNamed('account-security'),
      ),
      ProfileMenuTile(
        icon: Icons.palette_outlined,
        title: 'Preferensi Aplikasi',
        subtitle: 'Tema tampilan: ${themeModeLabel(currentThemeMode)}',
        showDivider: !isTablet,
        onTap: () => context.pushNamed('app-preferences'),
      ),
      ProfileMenuTile(
        icon: Icons.notifications_outlined,
        title: 'Notifikasi & Pengingat',
        subtitle: 'Izin notifikasi dan jadwal perawatan',
        showDivider: !isTablet,
        onTap: () => context.pushNamed('notifications-reminders'),
      ),
      ProfileMenuTile(
        icon: Icons.help_outline_rounded,
        title: 'Bantuan & Tentang',
        subtitle: 'Tutorial penggunaan, FAQ, dan versi aplikasi',
        showDivider: false,
        onTap: () => context.pushNamed('help-about'),
      ),
    ];
  }

  Widget _buildLogoutButton(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return SizedBox(
      width: double.infinity,
      height: 50,
      child: OutlinedButton.icon(
        onPressed: () {
          _showLogoutDialog(context, ref);
        },
        icon: const Icon(Icons.logout_rounded, size: 19),
        label: const Text('Keluar'),
        style: OutlinedButton.styleFrom(
          foregroundColor: colorScheme.error,
          side: BorderSide(
            color: isDark
                ? colorScheme.error.withValues(alpha: 0.35)
                : const Color(0xFFFFCDD2),
          ),
          backgroundColor: isDark
              ? colorScheme.error.withValues(alpha: 0.12)
              : const Color(0xFFFFF5F5),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Text(
      title,
      style: TextStyle(
        color: colorScheme.onSurface,
        fontSize: 16,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

class _ActivitySection extends StatelessWidget {
  const _ActivitySection();

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle(title: 'Aktivitas Tanaman'),
        SizedBox(height: 10),
        _ActivityCard(),
      ],
    );
  }
}

class _ActivityCard extends ConsumerWidget {
  const _ActivityCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final statsAsync = ref.watch(plantActivityStatsProvider);
    final colorScheme = Theme.of(context).colorScheme;
    return statsAsync.when(
      data: (stats) => PlantActivityStatsRow(stats: stats),
      loading: () => const PlantActivityStatsRow(stats: PlantActivityStats.empty),
      error: (error, stackTrace) => Column(
        children: [
          const PlantActivityStatsRow(stats: PlantActivityStats.empty),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Statistik aktivitas belum dapat dimuat.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colorScheme.onSurfaceVariant,
                fontSize: 12,
              ),
            ),
          ),
          TextButton(
            onPressed: () => ref.invalidate(plantActivityStatsProvider),
            child: const Text('Coba Lagi'),
          ),
        ],
      ),
    );
  }
}
