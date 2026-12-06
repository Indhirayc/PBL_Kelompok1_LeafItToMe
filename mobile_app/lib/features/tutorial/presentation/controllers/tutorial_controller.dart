import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../data/tutorial_steps.dart';
import '../../data/tutorial_storage.dart';
import '../widgets/tutorial_overlay.dart';
import '../widgets/tutorial_target.dart';

class TutorialController {
  TutorialController({TutorialStorage? storage})
    : _storage = storage ?? const TutorialStorage();

  static final TutorialController instance = TutorialController();

  TutorialStorage _storage;
  final Set<String> _checkedInSession = <String>{};

  OverlayEntry? _overlayEntry;
  OverlayState? _rootOverlay;
  GoRouter? _router;
  int _currentIndex = 0;
  String? _activeUserId;
  bool _hasPlants = false;
  void Function(String routeName)? _navigateCallback;
  Future<void> Function()? _onCompletedCallback;
  int _renderEpoch = 0;

  bool get isRunning => _overlayEntry != null;
  int get currentIndex => _currentIndex;

  @visibleForTesting
  void configureForTesting({TutorialStorage? storage}) {
    if (storage != null) {
      _storage = storage;
    }
    _checkedInSession.clear();
  }

  /// Menghapus cache in-memory sesi saat logout (tidak menghapus status persisten).
  void clearSession() {
    _checkedInSession.clear();
    dismiss();
  }

  bool _isDashboardRoute(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    if (router == null) return true;
    final path = router.routerDelegate.currentConfiguration.uri.path;
    return path == '/home';
  }

  /// Memulai tutorial otomatis saat login pertama kali untuk [userId].
  Future<void> maybeStartFirstTime(
    BuildContext context, {
    required String userId,
    bool hasPlants = false,
    bool? serverCompleted,
    Future<bool?> Function()? resolveServerCompleted,
    void Function(String routeName)? onNavigate,
    Future<void> Function()? onCompleted,
  }) async {
    if (userId == 'user-local' || userId.trim().isEmpty) return;
    if (!_isDashboardRoute(context)) return;
    if (isRunning || _checkedInSession.contains(userId)) return;
    _checkedInSession.add(userId);

    bool? effectiveServerCompleted = serverCompleted;
    if (effectiveServerCompleted == null && resolveServerCompleted != null) {
      try {
        effectiveServerCompleted = await resolveServerCompleted();
      } catch (_) {}
      if (!context.mounted || isRunning || !_isDashboardRoute(context)) {
        return;
      }
      if (effectiveServerCompleted == null) {
        _checkedInSession.remove(userId);
        return;
      }
    }

    if (effectiveServerCompleted == true) {
      await _storage.markTutorialCompleted(userId);
      return;
    }

    final completed = await _storage.hasCompletedTutorial(userId);
    if (completed ||
        !context.mounted ||
        isRunning ||
        !_isDashboardRoute(context)) {
      return;
    }

    await start(
      context,
      userId: userId,
      hasPlants: hasPlants,
      onNavigate: onNavigate,
      onCompleted: onCompleted,
    );
  }

  /// Memulai atau mengulang tutorial interaktif dari langkah pertama.
  Future<void> start(
    BuildContext context, {
    required String userId,
    bool hasPlants = false,
    void Function(String routeName)? onNavigate,
    Future<void> Function()? onCompleted,
  }) async {
    dismiss();
    if (!context.mounted) return;

    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    _rootOverlay = overlay;
    _router = GoRouter.maybeOf(context);
    _activeUserId = userId;
    _hasPlants = hasPlants;
    _navigateCallback = onNavigate;
    _onCompletedCallback = onCompleted;
    _currentIndex = 0;

    await _showStep(0);
  }

  Future<void> next() async {
    if (!isRunning) return;
    if (_currentIndex >= kTutorialSteps.length - 1) {
      await _completeAndClose();
      return;
    }
    await _showStep(_currentIndex + 1);
  }

  Future<void> previous() async {
    if (!isRunning || _currentIndex <= 0) return;
    await _showStep(_currentIndex - 1);
  }

  Future<void> skip() async {
    await _completeAndClose();
  }

  Future<void> _completeAndClose() async {
    final userId = _activeUserId;
    final onCompleted = _onCompletedCallback;
    dismiss();
    if (userId != null && userId != 'user-local') {
      await _storage.markTutorialCompleted(userId);
      if (onCompleted != null) {
        await onCompleted();
      }
    }
  }

  void dismiss() {
    _renderEpoch++;
    _overlayEntry?.remove();
    _overlayEntry = null;
    _rootOverlay = null;
    _router = null;
  }

  Future<void> _showStep(int index) async {
    final overlay = _rootOverlay;
    if (overlay == null || !overlay.mounted) {
      dismiss();
      return;
    }

    final epoch = ++_renderEpoch;
    _currentIndex = index.clamp(0, kTutorialSteps.length - 1);
    final step = kTutorialSteps[_currentIndex];

    _navigateIfNeeded(step.routeName);
    await _waitForNextFrame();
    if (epoch != _renderEpoch || !overlay.mounted) return;

    final resolved = await _resolveTargetRect(step, epoch);
    if (epoch != _renderEpoch || !overlay.mounted) return;

    final useEmptyDescription =
        !_hasPlants &&
        resolved.usedFallback &&
        step.emptyPlantsDescription != null;
    final description = useEmptyDescription
        ? step.emptyPlantsDescription!
        : step.description;

    _overlayEntry?.remove();
    _overlayEntry = OverlayEntry(
      builder: (_) => TutorialSpotlightOverlay(
        step: step,
        stepIndex: _currentIndex,
        totalSteps: kTutorialSteps.length,
        description: description,
        targetRect: resolved.rect,
        onNext: () => unawaited(next()),
        onPrevious: () => unawaited(previous()),
        onSkip: () => unawaited(skip()),
      ),
    );
    overlay.insert(_overlayEntry!);
  }

  void _navigateIfNeeded(String routeName) {
    if (_navigateCallback != null) {
      _navigateCallback!(routeName);
      return;
    }

    try {
      final router = _router;
      if (router == null) return;
      final currentPath = router.routerDelegate.currentConfiguration.uri.path;
      final expectedPath = _pathForRouteName(routeName);
      if (currentPath != expectedPath) {
        router.goNamed(routeName);
      }
    } catch (e) {
      debugPrint('Navigasi tutorial ke $routeName dilewati: $e');
    }
  }

  String _pathForRouteName(String routeName) {
    switch (routeName) {
      case 'home':
        return '/home';
      case 'plants':
        return '/plants';
      case 'guides':
        return '/guides';
      case 'reminders':
        return '/reminders';
      case 'profile':
        return '/profile';
      default:
        return '/$routeName';
    }
  }

  Future<void> _waitForNextFrame() async {
    final completer = Completer<void>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!completer.isCompleted) completer.complete();
    });
    await completer.future;
  }

  Future<({Rect? rect, bool usedFallback})> _resolveTargetRect(
    TutorialStep step,
    int epoch,
  ) async {
    final primaryId = step.targetId;
    if (primaryId == null) {
      return (rect: null, usedFallback: false);
    }

    for (var attempt = 0; attempt < 8; attempt++) {
      if (epoch != _renderEpoch) return (rect: null, usedFallback: false);

      final primaryRect = await _measureTarget(primaryId, epoch);
      if (primaryRect != null) {
        return (rect: primaryRect, usedFallback: false);
      }

      if (step.fallbackTargetId != null) {
        final fallbackRect = await _measureTarget(
          step.fallbackTargetId!,
          epoch,
        );
        if (fallbackRect != null && attempt >= 2) {
          return (rect: fallbackRect, usedFallback: true);
        }
      }

      await Future<void>.delayed(const Duration(milliseconds: 40));
    }

    if (step.fallbackTargetId != null) {
      final fallbackRect = await _measureTarget(step.fallbackTargetId!, epoch);
      if (fallbackRect != null) {
        return (rect: fallbackRect, usedFallback: true);
      }
    }

    return (rect: null, usedFallback: true);
  }

  Future<Rect?> _measureTarget(TutorialTargetId id, int epoch) async {
    final key = TutorialTargetRegistry.instance.activeKeyFor(id);
    final targetContext = key?.currentContext;
    if (targetContext == null || !targetContext.mounted) return null;

    try {
      await Scrollable.ensureVisible(
        targetContext,
        duration: const Duration(milliseconds: 180),
        alignment: 0.4,
      );
    } catch (_) {
      // Widget tidak berada di dalam Scrollable (misalnya bottom navigation).
    }

    if (epoch != _renderEpoch || !targetContext.mounted) return null;
    final renderObject = targetContext.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return null;
    final offset = renderObject.localToGlobal(Offset.zero);
    if (!offset.dx.isFinite || !offset.dy.isFinite) return null;
    return offset & renderObject.size;
  }
}
