import 'package:flutter/material.dart';

import '../../core/constants/app_metrics.dart';
import '../theme/app_colors.dart';

/// Layout helpers. Windows gets a sidebar + content + detail panel; Android
/// gets a single column with bottom navigation. Both use the same tokens.
extension ResponsiveContext on BuildContext {
  double get screenWidth => MediaQuery.sizeOf(this).width;

  bool get isMobileLayout => screenWidth < Breakpoints.mobile;

  bool get isWideLayout => screenWidth >= Breakpoints.tablet;

  bool get isDesktopLayout => screenWidth >= Breakpoints.desktop;

  bool get isTouchPlatform => Theme.of(this).platform == TargetPlatform.android;
}

/// A standard pushed page: app bar, constrained content width, consistent
/// padding. Used by every full-screen flow so Android and Windows match.
class PnPageScaffold extends StatelessWidget {
  const PnPageScaffold({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.actions,
    this.maxWidth = 720,
    this.showBackButton = true,
    this.bottomBar,
  });

  final String title;
  final String? subtitle;
  final Widget child;
  final List<Widget>? actions;
  final double maxWidth;
  final bool showBackButton;
  final Widget? bottomBar;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        automaticallyImplyLeading: showBackButton,
        titleSpacing: showBackButton ? 0 : AppSpacing.lg,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(title),
            if (subtitle != null)
              Text(
                subtitle!,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: colors.textMuted),
              ),
          ],
        ),
        actions: actions,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(AppBorders.width),
          child: Container(height: AppBorders.width, color: colors.border),
        ),
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.xxl),
              child: child,
            ),
          ),
        ),
      ),
      bottomNavigationBar: bottomBar,
    );
  }
}

/// Vertical rhythm used between major blocks.
class PnGap extends StatelessWidget {
  const PnGap(this.size, {super.key});

  const PnGap.small({super.key}) : size = AppSpacing.sm;
  const PnGap.medium({super.key}) : size = AppSpacing.lg;
  const PnGap.large({super.key}) : size = AppSpacing.xxl;

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(height: size, width: size);
}
