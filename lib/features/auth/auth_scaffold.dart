import 'package:flutter/material.dart';

import '../../application/app_services.dart';
import '../../core/constants/app_metrics.dart';
import '../../design/brand/passnest_logo.dart';
import '../../design/components/pn_feedback.dart';
import '../../design/theme/app_colors.dart';
import '../../design/theme/app_typography.dart';

/// Shared layout for welcome, setup, unlock and restore.
///
/// Wide screens get a calm brand panel on the left and the form on the right.
/// Phones get a single scrolling column. Same components, same tokens.
class AuthScaffold extends StatelessWidget {
  const AuthScaffold({
    super.key,
    required this.child,
    this.maxWidth = 440,
    this.showBack = false,
  });

  final Widget child;
  final double maxWidth;
  final bool showBack;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final wide = MediaQuery.sizeOf(context).width >= 980;

    final form = Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xxl,
          vertical: AppSpacing.xxxl,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (showBack)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.lg),
                    child: TextButton.icon(
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: const Icon(Icons.arrow_back_rounded, size: 16),
                      label: const Text('Back'),
                    ),
                  ),
                )
              else if (!wide)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.xxl),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const PassNestLogo(markSize: 32),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          AppServices.tagline,
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: colors.textMuted),
                        ),
                      ],
                    ),
                  ),
                ),
              child,
            ],
          ),
        ),
      ),
    );

    if (!wide) {
      return Scaffold(
        backgroundColor: colors.background,
        body: SafeArea(child: form),
      );
    }

    return Scaffold(
      backgroundColor: colors.background,
      body: Row(
        children: <Widget>[
          const Expanded(flex: 5, child: _BrandPanel()),
          Container(width: AppBorders.width, color: colors.border),
          Expanded(flex: 6, child: form),
        ],
      ),
    );
  }
}

class _BrandPanel extends StatelessWidget {
  const _BrandPanel();

  @override
  Widget build(BuildContext context) {
    const colors = AppColors.dark;
    return ColoredBox(
      color: colors.navSurface,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.huge),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              const PassNestLogo(markSize: 44, onDarkSurface: true),
              const SizedBox(height: AppSpacing.xxl),
              Text(
                AppServices.tagline,
                style: TextStyle(
                  fontFamily: AppTypography.uiFamily,
                  fontSize: 26,
                  height: 1.3,
                  fontWeight: FontWeight.w600,
                  color: colors.navText,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'One encrypted vault for your passwords, notes and codes. '
                'No account, no cloud, no telemetry.',
                style: TextStyle(
                  fontFamily: AppTypography.uiFamily,
                  fontSize: 14,
                  height: 1.6,
                  color: colors.navMuted,
                ),
              ),
              const SizedBox(height: AppSpacing.xxl),
              const _PanelFeature(
                icon: Icons.wifi_lock_rounded,
                title: 'You control the internet access',
                message: 'Nothing goes online until you allow it.',
              ),
              const _PanelFeature(
                icon: Icons.lock_outline_rounded,
                title: 'Encrypted at rest',
                message:
                    'Your passphrase opens a strongly encrypted KeePass database.',
              ),
              const _PanelFeature(
                icon: Icons.desktop_windows_outlined,
                title: 'Windows and Android',
                message: 'The same encrypted vault, portable between both.',
              ),
              const SizedBox(height: AppSpacing.xxl),
              Row(
                children: <Widget>[
                  Icon(Icons.verified_user_outlined,
                      size: 14, color: colors.navMuted),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    'Your passphrase never leaves this device.',
                    style: TextStyle(
                      fontFamily: AppTypography.uiFamily,
                      fontSize: 12,
                      color: colors.navMuted,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PanelFeature extends StatelessWidget {
  const _PanelFeature({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    const colors = AppColors.dark;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: colors.navSelected,
              borderRadius: AppRadii.allSm,
              border: Border.all(
                color: colors.navSelectedText.withValues(alpha: 0.25),
                width: AppBorders.width,
              ),
            ),
            child: Icon(icon, size: 15, color: colors.navSelectedText),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: TextStyle(
                    fontFamily: AppTypography.uiFamily,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.navText,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  message,
                  style: TextStyle(
                    fontFamily: AppTypography.uiFamily,
                    fontSize: 12,
                    height: 1.45,
                    color: colors.navMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Small eyebrow + heading + description block.
class AuthHeading extends StatelessWidget {
  const AuthHeading({
    super.key,
    this.eyebrow,
    required this.title,
    this.subtitle,
  });

  final String? eyebrow;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (eyebrow != null) ...<Widget>[
          Text(
            eyebrow!.toUpperCase(),
            style: textTheme.labelSmall?.copyWith(
              color: colors.accent,
              letterSpacing: 1.4,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        Text(
          title,
          style: textTheme.headlineMedium,
        ),
        if (subtitle != null) ...<Widget>[
          const SizedBox(height: AppSpacing.sm),
          Text(
            subtitle!,
            style: textTheme.bodyMedium?.copyWith(
              color: colors.textSecondary,
              height: 1.55,
            ),
          ),
        ],
      ],
    );
  }
}

/// Feature row used on the welcome screen.
class AuthFeatureRow extends StatelessWidget {
  const AuthFeatureRow({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: colors.elevated,
              borderRadius: AppRadii.allSm,
              border: Border.all(color: colors.border, width: AppBorders.width),
            ),
            child: Icon(icon, size: 16, color: colors.accent),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style:
                      textTheme.titleSmall?.copyWith(color: colors.textPrimary),
                ),
                const SizedBox(height: 2),
                Text(message, style: textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Shared error banner with an optional retry hint.
class AuthError extends StatelessWidget {
  const AuthError({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return PnNotice(
      message: message,
      tone: PnToastKind.error,
      icon: Icons.error_outline_rounded,
    );
  }
}
