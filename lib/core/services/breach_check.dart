import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../errors/app_exception.dart';

/// Asks Have I Been Pwned whether passwords are in known data breaches.
///
/// Only the first five of forty characters of a SHA-1 hash leave the device.
/// The answer lists hundreds of hashes with that start, and the comparison
/// happens here. Runs only when the person asks for it and internet access is
/// allowed.
class BreachCheck {
  BreachCheck({Future<String> Function(String prefix)? fetch}) : _fetch = fetch;

  final Future<String> Function(String prefix)? _fetch;

  /// Returns the keys of [passwords] whose password is in a breach.
  Future<Set<String>> check(Map<String, String> passwords,
      {required bool online, void Function(int done, int all)? onStep}) async {
    if (!online) {
      throw const ValidationException(
          'Allow internet access in Settings first.');
    }
    final byPrefix = <String, Map<String, List<String>>>{};
    passwords.forEach((key, password) {
      final hash = '${sha1.convert(utf8.encode(password))}'.toUpperCase();
      ((byPrefix[hash.substring(0, 5)] ??=
              <String, List<String>>{})[hash.substring(5)] ??= <String>[])
          .add(key);
    });
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..userAgent = 'PASSNEST';
    final found = <String>{};
    final waiting = byPrefix.entries.toList();
    var done = 0;
    try {
      Future<void> work() async {
        while (waiting.isNotEmpty) {
          final entry = waiting.removeLast();
          final answer =
              await (_fetch?.call(entry.key) ?? _ask(client, entry.key));
          for (final line in const LineSplitter().convert(answer)) {
            final parts = line.trim().split(':');
            // Padding lines have a count of zero.
            if (parts.length == 2 && parts[1] != '0') {
              found.addAll(entry.value[parts[0]] ?? const <String>[]);
            }
          }
          onStep?.call(++done, byPrefix.length);
        }
      }

      await Future.wait(<Future<void>>[for (var i = 0; i < 4; i++) work()]);
      return found;
    } on AppException {
      rethrow;
    } on Exception catch (error) {
      throw StorageException(
          'The breach list could not be reached. Try again later.', error);
    } finally {
      client.close(force: true);
    }
  }

  static Future<String> _ask(HttpClient client, String prefix) async {
    final request = await client
        .getUrl(Uri.https('api.pwnedpasswords.com', '/range/$prefix'));
    // Hides how many hashes the answer has from someone who sees its size.
    request.headers.set('Add-Padding', 'true');
    final response = await request.close().timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw HttpException('Status ${response.statusCode}');
    }
    return response.transform(utf8.decoder).join();
  }
}
