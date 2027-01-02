import 'dart:isolate';
import 'dart:typed_data';

import '../domain/models/vault_document.dart';
import 'fast_argon2.dart';
import 'kdbx_codec.dart';
import 'kdbx_file.dart';

/// A decrypted database, with what is needed to save it again.
class OpenedKdbx {
  const OpenedKdbx({
    required this.document,
    required this.settings,
    required this.transformedKey,
  });

  final VaultDocument document;
  final KdbxSettings settings;

  /// The result of the slow key derivation. Keeping it while the vault is
  /// unlocked makes saving fast. Every save still uses new random keys.
  final Uint8List transformedKey;
}

/// Opens and saves KDBX databases in the background, so that the slow key
/// derivation doesn't freeze the window.
class KdbxDatabase {
  const KdbxDatabase._();

  static bool recognizes(Uint8List bytes) => KdbxFile.looksLikeKdbx(bytes);

  /// [transformedKey] skips the key derivation when the file still has the
  /// settings it was made with.
  static Future<OpenedKdbx> open(Uint8List bytes, Uint8List compositeKey,
      {Uint8List? transformedKey}) {
    return Isolate.run(() {
      final file = KdbxFile.parse(bytes);
      final key = transformedKey ?? file.settings.kdf.transform(compositeKey);
      final document = KdbxCodec.decode(file.decrypt(key),
          headerHash: file.settings.major == 3 ? file.headerHash : null);
      return OpenedKdbx(
          document: document, settings: file.settings, transformedKey: key);
    });
  }

  static Future<Uint8List> transform(KdbxKdf kdf, Uint8List compositeKey) =>
      Isolate.run(() => kdf.transform(compositeKey));

  static Future<Uint8List> save(
      VaultDocument document, KdbxSettings settings, Uint8List transformedKey) {
    // The document changes while the app is used, so the XML is made here.
    final payload = KdbxCodec.encode(document);
    return Isolate.run(() => KdbxFile.write(settings, transformedKey, payload));
  }

  /// Argon2id settings that take about [target] on this device, and never less
  /// than three passes over 64 MiB.
  static Future<KdbxKdf> tunedKdf(
      {Duration target = const Duration(seconds: 1)}) async {
    final one = await Isolate.run(() {
      final watch = Stopwatch()..start();
      FastArgon2.derive(
        type: FastArgon2.typeId,
        password: Uint8List(32),
        salt: Uint8List(32),
        memoryKib: 65536,
        iterations: 2,
        lanes: 2,
      );
      return watch.elapsedMicroseconds ~/ 2;
    });
    final passes =
        (target.inMicroseconds / (one < 1 ? 1 : one)).round().clamp(3, 30);
    return KdbxKdf.argon2id(iterations: passes);
  }
}
