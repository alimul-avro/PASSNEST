import 'package:flutter/material.dart';

import '../../core/constants/app_metrics.dart';
import '../../core/utils/qr_codes.dart';

/// A QR code, always dark on white so that every camera reads it.
class PnQrCode extends StatelessWidget {
  const PnQrCode({super.key, required this.text, this.size = 240});

  final String text;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(size / 14),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: AppRadii.allSm,
        ),
        child: CustomPaint(painter: _QrPainter(QrCodes.make(text))),
      );
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.rows);

  final List<List<bool>> rows;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.width / rows.length;
    final paint = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;
    for (var y = 0; y < rows.length; y++) {
      for (var x = 0; x < rows.length; x++) {
        if (rows[y][x]) {
          canvas.drawRect(
              Rect.fromLTRB(x * unit, y * unit, (x + 1) * unit, (y + 1) * unit),
              paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.rows != rows;
}

Future<void> showQrCode(BuildContext context,
        {required String title, required String text, String? note}) =>
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 280,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              PnQrCode(text: text),
              if (note != null) ...<Widget>[
                const SizedBox(height: AppSpacing.md),
                Text(note,
                    textAlign: TextAlign.center,
                    style: Theme.of(dialogContext).textTheme.bodySmall),
              ],
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
