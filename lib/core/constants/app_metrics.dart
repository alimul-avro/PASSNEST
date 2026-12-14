import 'package:flutter/widgets.dart';

/// The 4px spacing grid used across PASSNEST.
class AppSpacing {
  const AppSpacing._();

  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double xxxl = 32;
  static const double huge = 48;
}

/// Approved corner radii: 4 / 8 / 12 / 16.
class AppRadii {
  const AppRadii._();

  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;

  static const BorderRadius allXs = BorderRadius.all(Radius.circular(xs));
  static const BorderRadius allSm = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius allMd = BorderRadius.all(Radius.circular(md));
  static const BorderRadius allLg = BorderRadius.all(Radius.circular(lg));
}

/// Layout breakpoints. Below [mobile] the UI uses touch-first layouts.
class Breakpoints {
  const Breakpoints._();

  static const double mobile = 720;
  static const double tablet = 1100;
  static const double desktop = 1280;

  /// Sidebar width on Windows-style layouts.
  static const double sidebarWidth = 236;

  /// Right detail panel width on wide layouts.
  static const double detailPanelWidth = 372;
}

class AppDurations {
  const AppDurations._();

  static const Duration fast = Duration(milliseconds: 120);
  static const Duration normal = Duration(milliseconds: 200);
  static const Duration clipboardFeedback = Duration(seconds: 3);
}

/// Structural borders are always 1px.
class AppBorders {
  const AppBorders._();

  static const double width = 1;
}
