import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:passnest/sync/lan_transport.dart';

/// Enforces the network policy and no-placeholder rules at source level.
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

  test('the release Android manifest keeps its network policy', () {
    // INTERNET serves the updater only, and the app asks before it goes online.
    expect(manifest.contains('NETWORK POLICY'), isTrue);
    expect(manifest.contains('android:usesCleartextTraffic="false"'), isTrue);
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

  // Only the GitHub updater, the breach check and local sync may open a
  // network connection. Every other file must stay offline, and the tests
  // below pin where these may connect to.
  const networkFiles = <String>{
    'lib/core/services/app_updater.dart',
    'lib/core/services/breach_check.dart',
    'lib/sync/lan_transport.dart',
  };

  test('the breach check talks to one host, and asks for permission', () {
    final source =
        File('lib/core/services/breach_check.dart').readAsStringSync();
    expect(
        RegExp(r"Uri\.\w+\('([^']+)'")
            .allMatches(source)
            .map((match) => match.group(1)),
        <String>['api.pwnedpasswords.com']);
    expect(source.contains('http://'), isFalse);
    for (final file in libFiles) {
      if (file.path.endsWith('breach_check.dart')) {
        continue;
      }
      final content = file.readAsStringSync();
      if (content.contains('BreachCheck(')) {
        expect(content.contains('online: AppUpdater.instance.online'), isTrue);
      }
    }
  });

  test('local sync accepts addresses of the local network only', () {
    for (final address in <String>['192.168.1.2', '10.0.0.5', '172.16.9.9']) {
      expect(LanSync.isLocalAddress(address), isTrue, reason: address);
    }
    for (final address in <String>[
      '8.8.8.8',
      '172.32.0.1',
      '192.169.0.1',
      '11.0.0.1',
      'example.com',
      '',
    ]) {
      expect(LanSync.isLocalAddress(address), isFalse, reason: address);
    }
  });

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
      if (networkFiles
          .contains(file.path.replaceAll(Platform.pathSeparator, '/'))) {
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
    final source =
        File('lib/core/services/app_updater.dart').readAsStringSync();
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
      // The label alone is fine: passkeys are stored in that format.
      expect(
          RegExp(r'PRIVATE KEY-----(\s|\\n|\\r)*[A-Za-z0-9+/]{16}')
              .hasMatch(content),
          isFalse);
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
