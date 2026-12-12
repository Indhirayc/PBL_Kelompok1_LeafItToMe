import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '../../features/tutorial/data/tutorial_steps.dart';
import '../../features/tutorial/presentation/widgets/tutorial_target.dart';

class MainBottomNavigation extends StatelessWidget {
  const MainBottomNavigation({
    super.key,
    required this.currentIndex,
  });

  final int currentIndex;

  static const List<_NavDestination> _destinations = [
    _NavDestination(
      index: 0,
      label: 'Beranda',
      iconPath: 'assets/icons/navigation/home.svg',
      routeName: 'home',
      tutorialTargetId: TutorialTargetId.navHome,
    ),
    _NavDestination(
      index: 1,
      label: 'Panduan',
      iconPath: 'assets/icons/navigation/guide.svg',
      routeName: 'guides',
      tutorialTargetId: TutorialTargetId.navGuides,
    ),
    _NavDestination(
      index: 2,
      label: 'Tanamanku',
      iconPath: 'assets/icons/navigation/plant.svg',
      routeName: 'plants',
      tutorialTargetId: TutorialTargetId.navPlants,
    ),
    _NavDestination(
      index: 3,
      label: 'Profil',
      iconPath: 'assets/icons/navigation/profile.svg',
      routeName: 'profile',
      tutorialTargetId: TutorialTargetId.navProfile,
    ),
  ];

  static const Color _tanamankuActiveColor = Color(0xFFE53935);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final animDuration =
        reduceMotion ? Duration.zero : const Duration(milliseconds: 240);

    final Color dockColor =
        isDark ? colorScheme.surfaceContainerHigh : colorScheme.surface;
    final int safeIndex =
        currentIndex.clamp(0, _destinations.length - 1).toInt();
    final Color activeColor =
        safeIndex == 2 ? _tanamankuActiveColor : colorScheme.primary;
    final Color pillColor = activeColor.withValues(alpha: isDark ? 0.22 : 0.12);
    final Color borderColor =
        colorScheme.outlineVariant.withValues(alpha: isDark ? 0.95 : 0.75);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
        child: Align(
          heightFactor: 1,
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Container(
              key: const Key('floatingBottomNavDock'),
              height: 66,
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                color: dockColor,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: borderColor, width: 1),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
                    blurRadius: 20,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final itemWidth =
                      constraints.maxWidth / _destinations.length;

                  return Stack(
                    children: [
                      AnimatedPositioned(
                        duration: animDuration,
                        curve: Curves.easeOutCubic,
                        left: safeIndex * itemWidth,
                        top: 0,
                        bottom: 0,
                        width: itemWidth,
                        child: IgnorePointer(
                          child: Container(
                            key: const Key('bottomNavActivePill'),
                            decoration: BoxDecoration(
                              color: pillColor,
                              borderRadius: BorderRadius.circular(19),
                            ),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          for (final dest in _destinations)
                            Expanded(
                              child: TutorialTarget(
                                id: dest.tutorialTargetId,
                                child: _NavigationItem(
                                  label: dest.label,
                                  iconPath: dest.iconPath,
                                  isActive: safeIndex == dest.index,
                                  activeColor: activeColor,
                                  duration: animDuration,
                                  reduceMotion: reduceMotion,
                                  onTap: () => _handleNavigation(
                                    context,
                                    selectedIndex: dest.index,
                                    routeName: dest.routeName,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _handleNavigation(
    BuildContext context, {
    required int selectedIndex,
    required String routeName,
  }) {
    // Tidak membuka ulang halaman yang sedang aktif.
    if (selectedIndex == currentIndex) {
      return;
    }

    context.goNamed(routeName);
  }
}

class _NavDestination {
  const _NavDestination({
    required this.index,
    required this.label,
    required this.iconPath,
    required this.routeName,
    required this.tutorialTargetId,
  });

  final int index;
  final String label;
  final String iconPath;
  final String routeName;
  final TutorialTargetId tutorialTargetId;
}

class _NavigationItem extends StatefulWidget {
  const _NavigationItem({
    required this.label,
    required this.iconPath,
    required this.isActive,
    required this.activeColor,
    required this.duration,
    required this.reduceMotion,
    required this.onTap,
  });

  final String label;
  final String iconPath;
  final bool isActive;
  final Color activeColor;
  final Duration duration;
  final bool reduceMotion;
  final VoidCallback onTap;

  @override
  State<_NavigationItem> createState() => _NavigationItemState();
}

class _NavigationItemState extends State<_NavigationItem> {
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final Color inactiveColor = colorScheme.onSurfaceVariant;
    final Color itemColor =
        widget.isActive ? widget.activeColor : inactiveColor;
    final double targetScale = _isPressed
        ? 0.92
        : (widget.isActive ? 1.04 : 1.0);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: widget.onTap,
        onHighlightChanged: (highlighted) {
          if (_isPressed != highlighted) {
            setState(() => _isPressed = highlighted);
          }
        },
        borderRadius: BorderRadius.circular(19),
        splashColor: widget.activeColor.withValues(alpha: 0.14),
        highlightColor: widget.activeColor.withValues(alpha: 0.06),
        child: Semantics(
          button: true,
          selected: widget.isActive,
          label: widget.label,
          child: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedScale(
                  scale: widget.reduceMotion ? 1.0 : targetScale,
                  duration: widget.duration,
                  curve: Curves.easeOutBack,
                  child: SvgPicture.asset(
                    widget.iconPath,
                    width: 22,
                    height: 22,
                    fit: BoxFit.contain,
                    colorFilter: ColorFilter.mode(
                      itemColor,
                      BlendMode.srcIn,
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                AnimatedDefaultTextStyle(
                  duration: widget.duration,
                  curve: Curves.easeOutCubic,
                  style: TextStyle(
                    color: itemColor,
                    fontSize: 11.5,
                    fontWeight:
                        widget.isActive ? FontWeight.w700 : FontWeight.w500,
                    height: 1.15,
                  ),
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
