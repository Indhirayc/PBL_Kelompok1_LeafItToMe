import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_app/app/router/app_router.dart';

import 'app/theme/app_colors.dart';
import 'app/theme/app_theme.dart';
import 'app/theme/theme_provider.dart';
import 'core/auth/auth_session_storage.dart';
import 'core/cache/persistent_image_cache.dart';
import 'core/network/api_config.dart';
import 'core/providers/auth_providers.dart';
import 'core/services/notification_service.dart';
import 'core/sync/sync_providers.dart';
import 'data/repositories/plant_repository.dart';
import 'features/reminders/providers/reminder_provider.dart';
import 'firebase_options.dart';

Future<void> _handleNotificationTap(String? payload) async {
  if (payload == null || payload.isEmpty) return;
  try {
    final decoded = jsonDecode(payload);
    if (decoded is! Map<String, dynamic>) return;

    final payloadUserId = decoded['userId'] as String?;
    String? currentUserId;
    if (ApiConfig.defaultConfig.isConfigured) {
      final session = await AuthSessionStorage().readSession();
      if (session != null && !session.isTokenExpired()) {
        currentUserId = session.user.uid;
      }
    }
    currentUserId ??= Firebase.apps.isNotEmpty
        ? FirebaseAuth.instance.currentUser?.uid
        : null;
    if (currentUserId == null || payloadUserId != currentUserId) {
      return;
    }

    final plantId = decoded['plantId'] as String?;
    if (plantId != null && plantId.isNotEmpty) {
      final plant = await PlantRepository().getById(
        plantId,
        userId: currentUserId,
      );
      if (plant != null) {
        AppRouter.activeRouter.goNamed(
          'plant-detail',
          pathParameters: {'plantId': plantId},
        );
        return;
      }
    }

    AppRouter.activeRouter.goNamed('reminders');
  } catch (e) {
    debugPrint('Gagal memproses klik notifikasi: $e');
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final preloadedTheme = await ThemeModeNotifier.preloadTheme();
  final platformBrightness = PlatformDispatcher.instance.platformBrightness;
  final isDarkStartup = preloadedTheme == ThemeMode.dark ||
      (preloadedTheme == ThemeMode.system &&
          platformBrightness == Brightness.dark);
  SystemChrome.setSystemUIOverlayStyle(
    SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness:
          isDarkStartup ? Brightness.light : Brightness.dark,
      statusBarBrightness:
          isDarkStartup ? Brightness.dark : Brightness.light,
      systemNavigationBarColor:
          isDarkStartup ? AppColors.darkBackground : AppColors.background,
      systemNavigationBarIconBrightness:
          isDarkStartup ? Brightness.light : Brightness.dark,
    ),
  );

  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    ).timeout(const Duration(seconds: 8));
  } catch (e, stackTrace) {
    debugPrint('Inisialisasi Firebase gagal atau timeout: $e\n$stackTrace');
  }

  try {
    await LocalNotificationService.instance.initialize(
      onNotificationTap: (payload) => unawaited(_handleNotificationTap(payload)),
    );
    final launchPayload = await LocalNotificationService.instance
        .getLaunchPayload();
    if (launchPayload != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_handleNotificationTap(launchPayload));
      });
    }
  } catch (e, stackTrace) {
    debugPrint('Inisialisasi notifikasi gagal: $e\n$stackTrace');
  }

  await PersistentImageCache.instance.warmUp();

  runApp(const ProviderScope(child: MyApp()));
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final userRepository = ref.watch(userRepositoryProvider);
  final router = AppRouter.createRouter(userRepository: userRepository);
  AppRouter.activeRouter = router;
  ref.onDispose(router.dispose);
  return router;
});

class MyApp extends ConsumerWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(autoSyncCoordinatorProvider);
    ref.watch(reminderLifecycleCoordinatorProvider);
    final themeMode = ref.watch(themeModeProvider);
    final router = ref.watch(appRouterProvider);

    return MaterialApp.router(
      title: 'LeafItToMe',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: themeMode,
      routerConfig: router,
    );
  }
}
