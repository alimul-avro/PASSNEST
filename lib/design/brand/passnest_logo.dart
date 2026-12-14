import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// The PASSNEST emblem: shield silhouette, protective nest cradle, lock body
/// and keyhole with a subtle key notch.
///
/// Drawn as a vector so it stays crisp at every size and ships no binary asset.
/// Colours come from the active palette, which gives the light, dark and
/// monochrome variants from one implementation.
class PassNestMark extends StatelessWidget {
  const PassNestMark({
    super.key,
    this.size = 40,
    this.color,
    this.monochrome = false,
  });

  final double size;
  final Color? color;
  final bool monochrome;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final resolved = color ??
        (monochrome
            ? colors.textPrimary
            : (colors.isDark ? colors.accent : colors.primary));
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _PassNestMarkPainter(color: resolved),
        isComplex: false,
      ),
    );
  }
}

class _PassNestMarkPainter extends CustomPainter {
  const _PassNestMarkPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = math.max<double>(1.2, w * 0.062);
    final outline = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final solid = Paint()..color = color;

    // Shield silhouette.
    final shield = Path()
      ..moveTo(w * 0.13, h * 0.22)
      ..cubicTo(w * 0.26, h * 0.15, w * 0.38, h * 0.11, w * 0.50, h * 0.05)
      ..cubicTo(w * 0.62, h * 0.11, w * 0.74, h * 0.15, w * 0.87, h * 0.22)
      ..lineTo(w * 0.87, h * 0.46)
      ..cubicTo(w * 0.87, h * 0.72, w * 0.72, h * 0.87, w * 0.50, h * 0.96)
      ..cubicTo(w * 0.28, h * 0.87, w * 0.13, h * 0.72, w * 0.13, h * 0.46)
      ..close();
    canvas.drawPath(shield, outline);

    // Lock shackle.
    final shackleRect = Rect.fromCenter(
      center: Offset(w * 0.50, h * 0.45),
      width: w * 0.24,
      height: h * 0.24,
    );
    canvas.drawArc(shackleRect, math.pi, math.pi, false, outline);

    // Lock body.
    final body = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.35, h * 0.47, w * 0.30, h * 0.22),
      Radius.circular(w * 0.045),
    );
    canvas.drawRRect(body, outline);

    // Keyhole: circle plus stem, with a subtle key notch on the stem.
    canvas.drawCircle(Offset(w * 0.50, h * 0.545), w * 0.032, solid);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.485, h * 0.545, w * 0.03, h * 0.075),
        Radius.circular(w * 0.012),
      ),
      solid,
    );
    canvas.drawRect(
      Rect.fromLTWH(w * 0.50, h * 0.585, w * 0.045, stroke * 0.7),
      solid,
    );

    // Protective nest cradle: two symmetric arcs below the lock.
    final nestPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke * 0.85
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(w * 0.50, h * 0.675),
        width: w * 0.54,
        height: h * 0.26,
      ),
      0.12 * math.pi,
      0.76 * math.pi,
      false,
      nestPaint,
    );
    // Outer cradle wings.
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(w * 0.50, h * 0.655),
        width: w * 0.66,
        height: h * 0.32,
      ),
      0.20 * math.pi,
      0.60 * math.pi,
      false,
      nestPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _PassNestMarkPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Mark plus the PASSNEST wordmark. Use [compact] on narrow headers.
class PassNestLogo extends StatelessWidget {
  const PassNestLogo({
    super.key,
    this.markSize = 34,
    this.compact = false,
    this.color,
    this.onDarkSurface = false,
  });

  final double markSize;
  final bool compact;
  final Color? color;
  final bool onDarkSurface;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textColor =
        color ?? (onDarkSurface ? colors.navText : colors.textPrimary);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        PassNestMark(
          size: markSize,
          color: color ??
              (onDarkSurface
                  ? colors.navSelectedText
                  : (colors.isDark ? colors.accent : colors.primary)),
        ),
        if (!compact) ...<Widget>[
          SizedBox(width: markSize * 0.28),
          Text(
            'PASSNEST',
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: markSize * 0.66,
              fontWeight: FontWeight.w700,
              letterSpacing: markSize * 0.012,
              color: textColor,
            ),
          ),
        ],
      ],
    );
  }
}
