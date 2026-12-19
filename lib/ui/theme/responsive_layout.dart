import 'package:material_ui/material_ui.dart';

enum WindowLayoutSize {
  compact,
  medium,
  expanded,
}

class ResponsiveLayout {
  ResponsiveLayout._();

  static const double mediumBreakpoint = 600;
  static const double expandedBreakpoint = 960;
  static const double nowPlayingSplitBreakpoint = 720;
  static const double lyricsSearchSplitBreakpoint = 840;
  static const double modalMaxWidth = 560;

  static WindowLayoutSize ofWidth(double width) {
    if (width >= expandedBreakpoint) return WindowLayoutSize.expanded;
    if (width >= mediumBreakpoint) return WindowLayoutSize.medium;
    return WindowLayoutSize.compact;
  }

  static BoxConstraints? sheetConstraintsFor(BuildContext context) {
    if (MediaQuery.sizeOf(context).width >= mediumBreakpoint) {
      return const BoxConstraints(maxWidth: modalMaxWidth);
    }
    return null;
  }
}

extension ResponsiveContext on BuildContext {
  double get windowWidth => MediaQuery.sizeOf(this).width;
  double get windowHeight => MediaQuery.sizeOf(this).height;
  WindowLayoutSize get layoutSize => ResponsiveLayout.ofWidth(windowWidth);
  bool get isCompact => layoutSize == WindowLayoutSize.compact;
  bool get isTablet => layoutSize != WindowLayoutSize.compact;
  bool get isExpanded => layoutSize == WindowLayoutSize.expanded;
}
