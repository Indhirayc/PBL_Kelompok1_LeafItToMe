import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/theme/app_breakpoints.dart';
import '../../../../core/auth/auth_session_storage.dart';
import '../../../../core/providers/auth_providers.dart';
import '../../../../data/repositories/user_repository.dart';
import '../../../../firebase_options.dart';
import '../../../onboarding/data/onboarding_storage.dart';

class SplashPage extends StatefulWidget {
  const SplashPage({
    super.key,
    this.onboardingStorage,
    this.ensureFirebaseInitialized,
    this.isLoggedInChecker,
    this.minimumDisplayDuration = const Duration(seconds: 3),
    this.forceOnboarding = _defaultForceOnboarding,
  });

  static const bool _defaultForceOnboarding = bool.fromEnvironment(
    'FORCE_ONBOARDING',
    defaultValue: false,
  );

  final OnboardingStorage? onboardingStorage;
  final Future<void> Function()? ensureFirebaseInitialized;
  final bool Function()? isLoggedInChecker;
  final Duration minimumDisplayDuration;
  final bool forceOnboarding;

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage>
    with SingleTickerProviderStateMixin {
  Timer? _minDisplayTimer;
  Timer? _initTimeoutTimer;
  late final AnimationController _progressController;
  bool _hasNavigated = false;

  @override
  void initState() {
    super.initState();

    _progressController = AnimationController(
      vsync: this,
      duration: widget.minimumDisplayDuration,
    )..forward();

    unawaited(_initializeAndNavigate());
  }

  Future<void> _initializeAndNavigate() async {
    final minDelayCompleter = Completer<void>();
    _minDisplayTimer = Timer(widget.minimumDisplayDuration, () {
      if (!minDelayCompleter.isCompleted) {
        minDelayCompleter.complete();
      }
    });

    final results = await Future.wait<Object?>([
      minDelayCompleter.future,
      _resolveStartupRoute(),
    ]);

    if (!mounted || _hasNavigated) return;
    final targetRoute = results[1] as String? ?? 'login';
    _hasNavigated = true;

    final router = GoRouter.maybeOf(context);
    if (router != null) {
      debugPrint(
        '[Splash] Navigating to $targetRoute (forceOnboarding=${widget.forceOnboarding})',
      );
      if (targetRoute == 'onboarding' && widget.forceOnboarding) {
        router.goNamed(
          targetRoute,
          queryParameters: const {'force': 'true'},
        );
      } else {
        router.goNamed(targetRoute);
      }
    }
  }

  UserRepository? _maybeReadUserRepository() {
    try {
      return ProviderScope.containerOf(
        context,
        listen: false,
      ).read(userRepositoryProvider);
    } catch (_) {
      return null;
    }
  }

  Future<String> _resolveStartupRoute() async {
    final userRepo = _maybeReadUserRepository();
    final bool isLoggedIn;
    if (widget.isLoggedInChecker != null) {
      await _safeInitializeFirebase();
      if (!mounted) return 'login';
      isLoggedIn = _safeIsLoggedIn();
    } else if (userRepo != null && userRepo.usesPhpAuth) {
      final status = await userRepo.restoreSession();
      if (!mounted) return 'login';
      isLoggedIn =
          status == AuthSessionStatus.authenticated ||
          status == AuthSessionStatus.offlineAuthenticated;
    } else {
      await _safeInitializeFirebase();
      if (!mounted) return 'login';
      isLoggedIn = _safeIsLoggedIn();
    }

    final storage = widget.onboardingStorage ?? const OnboardingStorage();
    final hasSeenOnboarding = await storage.hasSeenOnboarding();

    final String targetRoute;
    if (isLoggedIn) {
      targetRoute = 'home';
    } else if (widget.forceOnboarding || !hasSeenOnboarding) {
      targetRoute = 'onboarding';
    } else {
      targetRoute = 'login';
    }
    debugPrint(
      '[Splash] _resolveStartupRoute -> $targetRoute '
      '(isLoggedIn=$isLoggedIn, hasSeenOnboarding=$hasSeenOnboarding, '
      'forceOnboarding=${widget.forceOnboarding})',
    );
    return targetRoute;
  }

  Future<void> _safeInitializeFirebase() async {
    try {
      final Future<void> initFuture;
      if (widget.ensureFirebaseInitialized != null) {
        initFuture = widget.ensureFirebaseInitialized!();
      } else if (Firebase.apps.isEmpty) {
        initFuture = Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      } else {
        return;
      }

      final timeoutCompleter = Completer<void>();
      _initTimeoutTimer?.cancel();
      _initTimeoutTimer = Timer(const Duration(seconds: 8), () {
        if (!timeoutCompleter.isCompleted) {
          timeoutCompleter.complete();
        }
      });

      await Future.any<void>([
        initFuture.then((_) {}),
        timeoutCompleter.future,
      ]);
    } catch (e) {
      debugPrint('Splash gagal memastikan inisialisasi Firebase: $e');
    } finally {
      _initTimeoutTimer?.cancel();
      _initTimeoutTimer = null;
    }
  }

  bool _safeIsLoggedIn() {
    try {
      if (widget.isLoggedInChecker != null) {
        return widget.isLoggedInChecker!();
      }
      return Firebase.apps.isNotEmpty &&
          FirebaseAuth.instance.currentUser != null;
    } catch (e) {
      debugPrint('Gagal memeriksa sesi autentikasi: $e');
      return false;
    }
  }

  @override
  void dispose() {
    _minDisplayTimer?.cancel();
    _initTimeoutTimer?.cancel();
    _progressController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
        statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
        systemNavigationBarColor: theme.scaffoldBackgroundColor,
        systemNavigationBarIconBrightness:
            isDark ? Brightness.light : Brightness.dark,
      ),
    );

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const _SplashBackground(),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return _SplashContent(
                  maxWidth: constraints.maxWidth,
                  maxHeight: constraints.maxHeight,
                  progressAnimation: _progressController,
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _SplashContent extends StatelessWidget {
  const _SplashContent({
    required this.maxWidth,
    required this.maxHeight,
    required this.progressAnimation,
  });

  final double maxWidth;
  final double maxHeight;
  final Animation<double> progressAnimation;

  @override
  Widget build(BuildContext context) {
    final bool isLandscape = maxWidth > maxHeight;
    final bool isTablet = maxWidth >= kTabletBreakpoint;
    final bool isShortScreen = maxHeight < 700;

    final double contentWidth = maxWidth.clamp(0.0, isTablet ? 520.0 : 430.0);

    final double logoSize = _responsiveValue(
      normal: maxWidth * 0.28,
      minimum: isLandscape ? 72 : 96,
      maximum: isTablet ? 136 : 116,
    );

    final double titleFontSize = _responsiveValue(
      normal: maxWidth * 0.097,
      minimum: isLandscape ? 28 : 32,
      maximum: isTablet ? 46 : 40,
    );

    final double taglineFontSize = _responsiveValue(
      normal: maxWidth * 0.036,
      minimum: 12,
      maximum: isTablet ? 17 : 15,
    );

    final double topSpacing = isLandscape
        ? 16
        : _responsiveValue(
            normal: maxHeight * 0.095,
            minimum: 42,
            maximum: isTablet ? 120 : 90,
          );

    final double progressWidth = _responsiveValue(
      normal: contentWidth * 0.49,
      minimum: 170,
      maximum: isTablet ? 230 : 200,
    );

    final double logoToTitleSpacing = isShortScreen || isLandscape ? 10 : 14;

    final double titleToTaglineSpacing = isShortScreen || isLandscape ? 8 : 12;

    final double bottomSpacing = isShortScreen || isLandscape ? 18 : 30;

    return Center(
      child: SizedBox(
        width: contentWidth,
        height: maxHeight,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: isTablet ? 32 : 24),
          child: Column(
            children: [
              SizedBox(height: topSpacing),

              // Logo aplikasi
              Semantics(
                image: true,
                label: 'Logo LeafItToMe',
                child: Image.asset(
                  'assets/images/splash/leafittome_logo.png',
                  width: logoSize,
                  height: logoSize,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.high,
                  errorBuilder: (context, error, stackTrace) {
                    return SizedBox(
                      width: logoSize,
                      height: logoSize,
                      child: const Icon(
                        Icons.eco_rounded,
                        color: Color(0xFF238341),
                        size: 60,
                      ),
                    );
                  },
                ),
              ),

              SizedBox(height: logoToTitleSpacing),

              // Nama aplikasi
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'LeafItToMe',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  style: TextStyle(
                    color: Theme.of(context).brightness == Brightness.dark
                        ? const Color(0xFF34A853)
                        : const Color(0xFF0F402B),
                    fontSize: titleFontSize,
                    fontWeight: FontWeight.w700,
                    height: 1,
                    letterSpacing: -0.8,
                  ),
                ),
              ),

              SizedBox(height: titleToTaglineSpacing),

              // Tagline aplikasi
              Text(
                'Kenali Daunnya, Jaga Tanamannya',
                textAlign: TextAlign.center,
                maxLines: 2,
                style: TextStyle(
                  color: Theme.of(context).brightness == Brightness.dark
                      ? const Color(0xFF66BB6A)
                      : const Color(0xFF40614D),
                  fontSize: taglineFontSize,
                  fontWeight: FontWeight.w400,
                  height: 1.4,
                ),
              ),

              // Mendorong indikator loading ke bagian bawah layar
              const Spacer(),

              // Progress bar
              _SplashProgressBar(
                width: progressWidth,
                height: isTablet ? 7 : 6,
                animation: progressAnimation,
              ),

              const SizedBox(height: 12),

              // Teks loading
              Text(
                'Memuat...',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: const Color(0xFFD0130F),
                  fontSize: isTablet ? 14 : 12,
                  fontWeight: FontWeight.w500,
                ),
              ),

              SizedBox(height: bottomSpacing),
            ],
          ),
        ),
      ),
    );
  }

  double _responsiveValue({
    required double normal,
    required double minimum,
    required double maximum,
  }) {
    return normal.clamp(minimum, maximum).toDouble();
  }
}

class _SplashBackground extends StatelessWidget {
  const _SplashBackground();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Positioned.fill(
      child: Image.asset(
        isDark
            ? 'assets/images/splash/splash_background_dark.png'
            : 'assets/images/splash/splash_background.png',
        fit: BoxFit.cover,
        alignment: Alignment.center,
        filterQuality: FilterQuality.high,
        gaplessPlayback: true,
        errorBuilder: (context, error, stackTrace) {
          return ColoredBox(
            color: isDark ? const Color(0xFF101A18) : const Color(0xFFF6FAF6),
          );
        },
      ),
    );
  }
}

class _SplashProgressBar extends StatelessWidget {
  const _SplashProgressBar({
    required this.width,
    required this.height,
    required this.animation,
  });

  final double width;
  final double height;
  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Memuat aplikasi',
      value: 'Sedang berlangsung',
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: const Color(0xFFD6E3D4),
          borderRadius: BorderRadius.circular(height),
        ),
        clipBehavior: Clip.antiAlias,
        child: AnimatedBuilder(
          animation: animation,
          builder: (context, child) {
            return Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: animation.value,
                heightFactor: 1,
                alignment: Alignment.centerLeft,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xFFF23217),
                    borderRadius: BorderRadius.circular(height),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
