import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Enforces the offline-only and no-placeholder rules at source level.
void main() {
  final manifest =
      File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
  final debugManifest =
      File('android/app/src/debug/AndroidManifest.xml').readAsStringSync();
  final pubspec = File('pubspec.yaml').readAsStringSync();
  final libFiles = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((file) => file.path.endsWith('.dart'))
      .toList();

  test('the release Android manifest never requests INTERNET', () {
    // Inspect the permission declaration, not comments that discuss it.
    final internet = RegExp(
      r'<uses-permission[^>]*android\.permission\.INTERNET',
    );
    expect(internet.hasMatch(manifest), isFalse);
    expect(manifest.contains('android.permission.USE_BIOMETRIC'), isTrue);
    expect(manifest.contains('android:allowBackup="false"'), isTrue);
  });

  test('the debug manifest documents its localhost-only INTERNET exception',
      () {
    expect(debugManifest.contains('android.permission.INTERNET'), isTrue);
    expect(debugManifest.toLowerCase(), contains('debug'));
  });

  test('no networking, analytics or telemetry dependencies are declared', () {
    const forbidden = <String>[
      'http:',
      'dio:',
      'firebase',
      'sentry',
      'amplitude',
      'posthog',
      'mixpanel',
      'google_analytics',
      'connectivity_plus',
      'url_launcher',
      'flutter_webview',
      'webview_flutter',
      'socket_io',
    ];
    final dependencySection = pubspec.split('dev_dependencies:').first;
    for (final package in forbidden) {
      expect(dependencySection.contains(package), isFalse,
          reason: 'forbidden dependency or identifier: $package');
    }
  });

  // The optional GitHub release check is the only code that may open a
  // network connection. Every other file must stay offline, and the test
  // below pins the endpoint list of the one allowed file.
  const networkFiles = <String>{
    'lib/core/services/github_update_service.dart',
  };

  test('application code contains no network client usage', () {
    const forbidden = <String>[
      'HttpClient(',
      "import 'package:http",
      'WebSocket',
      'dart:html',
      'Socket.connect',
      'INTERNET',
      'URLSession',
    ];
    for (final file in libFiles) {
      if (networkFiles.contains(file.path.replaceAll(Platform.pathSeparator, '/'))) {
        continue;
      }
      final content = file.readAsStringSync();
      for (final needle in forbidden) {
        expect(content.contains(needle), isFalse,
            reason: '${file.path} contains "$needle"');
      }
    }
  });

  test('the release check only talks to GitHub over HTTPS', () {
    final source = File('lib/core/services/github_update_service.dart')
        .readAsStringSync();
    expect(source.contains('api.github.com'), isTrue,
        reason: 'the release check must use the GitHub API');
    expect(source.contains("'http://"), isFalse,
        reason: 'the release check must not use plain HTTP');
    final hosts = RegExp(r"Uri\.(?:https|parse)\('([^']+)'")
        .allMatches(source)
        .map((match) => match.group(1)!)
        .where((value) => value.contains('.'))
        .toList();
    for (final host in hosts) {
      expect(
        host.contains('github.com') || host.contains('githubusercontent.com'),
        isTrue,
        reason: 'unexpected host in the release check: $host',
      );
    }
  });

  test('logging is restricted to the whitelist-based SafeLogger', () {
    for (final file in libFiles) {
      final content = file.readAsStringSync();
      if (file.path.endsWith('safe_logger.dart')) {
        continue;
      }
      expect(content.contains('debugPrint('), isFalse,
          reason: '${file.path} logs directly instead of using SafeLogger');
      expect(content.contains('print('), isFalse,
          reason: '${file.path} uses print()');
    }
  });

  test('no TODO, FIXME or placeholder markers remain in required code', () {
    // Word boundaries matter: `toDouble()` contains the letters "todo".
    final markers = RegExp(
      r'\b(TODO|FIXME|NOT IMPLEMENTED|COMING SOON)\b',
      caseSensitive: false,
    );
    for (final file in libFiles) {
      final content = file.readAsStringSync();
      expect(markers.hasMatch(content), isFalse, reason: file.path);
    }
  });

  test('no hardcoded private keys or API secrets are present', () {
    for (final file in libFiles) {
      final content = file.readAsStringSync();
      expect(content.contains('BEGIN PRIVATE KEY'), isFalse);
      expect(content.contains('BEGIN RSA'), isFalse);
      expect(content.contains('sk_live_'), isFalse);
      expect(content.contains('AIza'), isFalse);
    }
  });

  test('the vault is never stored in shared or external storage', () {
    final storage = File('lib/data/vault_storage.dart').readAsStringSync();
    expect(storage.contains('getApplicationSupportDirectory'), isTrue);
    expect(storage.contains('getExternalStorageDirectory'), isFalse);
    expect(storage.contains('getTemporaryDirectory'), isFalse);
  });

  test('cryptography comes from the reviewed package, not hand-rolled maths',
      () {
    final aead = File('lib/crypto/aead_cipher.dart').readAsStringSync();
    final kdf = File('lib/crypto/key_derivation.dart').readAsStringSync();
    expect(aead.contains("import 'package:cryptography/cryptography.dart'"),
        isTrue);
    expect(kdf.contains('Argon2id('), isTrue);
    expect(kdf.contains('AesGcm.with256bits()'), isFalse);
    expect(aead.contains('AesGcm.with256bits()'), isTrue);
  });
}
