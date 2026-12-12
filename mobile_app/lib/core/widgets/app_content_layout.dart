import 'package:flutter/material.dart';

import '../../app/theme/app_breakpoints.dart';

abstract final class AppPageSpacing {
  static const double horizontal = 20.0;
  static const double top = 20.0;
  static const double bottom = 32.0;
  static const double sectionGap = 24.0;
  static const double cardGap = 14.0;
  static const double fieldGap = 16.0;
  static const double profileSubpageMaxWidth = 600.0;

  static const EdgeInsets pagePadding = EdgeInsets.fromLTRB(
    horizontal,
    top,
    horizontal,
    bottom,
  );
}

class AppContentLayout extends StatelessWidget {
  const AppContentLayout({
    super.key,
    required this.child,
    this.maxWidth,
    this.alignment = Alignment.center,
  });

  final Widget child;
  final double? maxWidth;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.maxWidth;
        final contentWidth =
            maxWidth ??
            (availableWidth >= AppBreakpoints.desktop
                ? 1080.0
                : availableWidth >= AppBreakpoints.tablet
                ? 820.0
                : availableWidth);

        return Align(
          alignment: alignment,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: contentWidth),
            child: child,
          ),
        );
      },
    );
  }
}
