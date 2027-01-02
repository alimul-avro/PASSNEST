import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:zxing2/qrcode.dart';

import '../platform/system_bridge.dart';

/// Reads and makes QR codes on the device itself.
class QrCodes {
  const QrCodes._();

  /// The text of the code in a picture file, or null when there is none.
  static Future<String?> readImage(Uint8List file) async {
    final ui.Image image;
    try {
      // Photos of phones are large. This size is enough and much faster.
      final buffer = await ui.ImmutableBuffer.fromUint8List(file);
      final codec = await ui.instantiateImageCodecWithSize(buffer,
          getTargetSize: (width, height) {
        final longest = width > height ? width : height;
        return longest <= 1600
            ? ui.TargetImageSize(width: width, height: height)
            : width > height
                ? const ui.TargetImageSize(width: 1600)
                : const ui.TargetImageSize(height: 1600);
      });
      image = (await codec.getNextFrame()).image;
    } on Object {
      return null;
    }
    final data = await image.toByteData();
    final width = image.width;
    final height = image.height;
    image.dispose();
    if (data == null) {
      return null;
    }
    return _read(data.buffer.asUint8List(), width, height, red: 0, blue: 2);
  }

  static Future<String?> readScreen(ScreenPicture picture) =>
      _read(picture.pixels, picture.width, picture.height, red: 2, blue: 0);

  static Future<String?> _read(Uint8List bytes, int width, int height,
      {required int red, required int blue}) {
    final transfer = TransferableTypedData.fromList(<Uint8List>[bytes]);
    return Isolate.run(() {
      final source = transfer.materialize().asUint8List();
      final pixels = Int32List(width * height);
      for (var i = 0; i < pixels.length; i++) {
        pixels[i] = source[i * 4 + red] << 16 |
            source[i * 4 + 1] << 8 |
            source[i * 4 + blue];
      }
      final light = RGBLuminanceSource(width, height, pixels);
      for (final tryHarder in <bool>[false, true]) {
        for (final picture in <LuminanceSource>[
          light,
          InvertedLuminanceSource(light),
        ]) {
          try {
            final hints = DecodeHints();
            if (tryHarder) {
              hints.put(DecodeHintType.tryHarder);
            }
            return QRCodeReader()
                .decode(BinaryBitmap(HybridBinarizer(picture)), hints: hints)
                .text;
          } on Object {
            // The next way may find it.
          }
        }
      }
      return null;
    });
  }

  /// The dark fields of a code for [text], line by line.
  static List<List<bool>> make(String text) {
    final matrix = Encoder.encode(text, ErrorCorrectionLevel.m).matrix!;
    return <List<bool>>[
      for (var y = 0; y < matrix.height; y++)
        <bool>[for (var x = 0; x < matrix.width; x++) matrix.get(x, y) == 1],
    ];
  }
}
