import 'package:flutter_test/flutter_test.dart';
import 'package:passnest/application/auto_lock_service.dart';
import 'package:passnest/application/vault_controller.dart';
import 'package:passnest/autofill/windows_autofill_bridge.dart';
import 'package:passnest/design/theme/theme_controller.dart';

import '../helpers/test_support.dart';

void main() {
  const validChromiumOrigin =
      'chrome-extension://${WindowsAutofillBridge.defaultChromiumExtensionId}/';
  const validFirefoxOrigin = WindowsAutofillBridge.defaultFirefoxExtensionId;

  group('WindowsAutofillBridge local IPC security', () {
    test('rejects unauthorized extension origins and non-browser processes',
        () async {
      final harness = await TestHarness.create();
      await harness.session.createVault(testPassphrase);
      final settings = SettingsController(harness.preferences);
      final autoLock = AutoLockService(
        session: harness.session,
        settings: settings,
      );
      final bridge = WindowsAutofillBridge(
        session: harness.session,
        autoLock: autoLock,
        preferences: harness.preferences,
        appVersion: '0.3.0',
      );

      final badOrigin = await bridge.handleEnvelope(<String, Object?>{
        'callerOrigin': 'chrome-extension://aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/',
        'browserProcess': 'msedge.exe',
        'payload': <String, Object?>{'action': 'ping'},
      });
      expect(badOrigin['ok'], isFalse);
      expect(badOrigin['status'], 'unauthorized_origin');

      final badProcess = await bridge.handleEnvelope(<String, Object?>{
        'callerOrigin': validChromiumOrigin,
        'browserProcess': 'powershell.exe',
        'payload': <String, Object?>{'action': 'ping'},
      });
      expect(badProcess['ok'], isFalse);
      expect(badProcess['status'], 'unauthorized_browser');

      // Authorized Edge & Firefox origins succeed
      final okEdge = await bridge.handleEnvelope(<String, Object?>{
        'callerOrigin': validChromiumOrigin,
        'browserProcess': 'msedge.exe',
        'payload': <String, Object?>{'action': 'ping'},
      });
      expect(okEdge['ok'], isTrue);
      expect(okEdge['status'], 'unlocked');

      final okFirefox = await bridge.handleEnvelope(<String, Object?>{
        'callerOrigin': validFirefoxOrigin,
        'browserProcess': 'firefox.exe',
        'payload': <String, Object?>{'action': 'ping'},
      });
      expect(okFirefox['ok'], isTrue);

      await harness.dispose();
    });

    test(
        'list_matches omits passwords, isolates domains, and get_credential enforces domain match',
        () async {
      final harness = await TestHarness.create();
      await harness.session.createVault(testPassphrase);
      final controller = VaultController(session: harness.session);
      final github1 = sampleLogin(
        title: 'GitHub Work',
        username: 'work@example.com',
        password: 'SuperSecretWork!1',
        website: 'https://github.com',
      );
      final github2 = sampleLogin(
        title: 'GitHub Personal',
        username: 'personal@example.com',
        password: 'SuperSecretPers!2',
        website: 'https://github.com/login',
      );
      final bank = sampleLogin(
        title: 'Bank',
        username: 'bankuser',
        password: 'SuperSecretBank!3',
        website: 'https://bank.example.org',
      );
      await controller.addRecord(github1);
      await controller.addRecord(github2);
      await controller.addRecord(bank);

      final settings = SettingsController(harness.preferences);
      final autoLock = AutoLockService(
        session: harness.session,
        settings: settings,
      );
      final bridge = WindowsAutofillBridge(
        session: harness.session,
        autoLock: autoLock,
        preferences: harness.preferences,
        appVersion: '0.3.0',
      );

      // list_matches returns ONLY GitHub accounts and NEVER passwords
      final listResp = await bridge.handleEnvelope(<String, Object?>{
        'callerOrigin': validChromiumOrigin,
        'browserProcess': 'chrome.exe',
        'payload': <String, Object?>{
          'action': 'list_matches',
          'url': 'https://github.com/login',
        },
      });
      expect(listResp['ok'], isTrue);
      final matches = listResp['matches'] as List<Object?>;
      expect(matches.length, 2);
      final serialized = listResp.toString();
      expect(serialized.contains('SuperSecretWork!1'), isFalse);
      expect(serialized.contains('SuperSecretPers!2'), isFalse);
      expect(serialized.contains('SuperSecretBank!3'), isFalse);
      expect(serialized.contains('bankuser'), isFalse);

      // Cross-domain get_credential for bank ID on github.com MUST fail
      final crossDomain = await bridge.handleEnvelope(<String, Object?>{
        'callerOrigin': validChromiumOrigin,
        'browserProcess': 'brave.exe',
        'payload': <String, Object?>{
          'action': 'get_credential',
          'url': 'https://github.com/login',
          'recordId': bank.id,
        },
      });
      expect(crossDomain['ok'], isFalse);
      expect(crossDomain['status'], 'domain_mismatch');

      // Matching get_credential returns ONLY the requested single credential
      final singleCred = await bridge.handleEnvelope(<String, Object?>{
        'callerOrigin': validChromiumOrigin,
        'browserProcess': 'msedge.exe',
        'payload': <String, Object?>{
          'action': 'get_credential',
          'url': 'https://github.com/login',
          'recordId': github1.id,
        },
      });
      expect(singleCred['ok'], isTrue);
      final cred = singleCred['credential'] as Map<String, Object?>;
      expect(cred['username'], 'work@example.com');
      expect(cred['password'], 'SuperSecretWork!1');

      // Unsupported dump actions are rejected
      final dumpAttempt = await bridge.handleEnvelope(<String, Object?>{
        'callerOrigin': validChromiumOrigin,
        'browserProcess': 'chrome.exe',
        'payload': <String, Object?>{'action': 'list_all'},
      });
      expect(dumpAttempt['ok'], isFalse);
      expect(dumpAttempt['status'], 'invalid_action');

      controller.dispose();
      await harness.dispose();
    });

    test(
        'enforces locked vault state and auto-lock timeout before releasing credentials',
        () async {
      var now = DateTime.utc(2026, 11, 22, 10, 0, 0);
      final harness = await TestHarness.create(clock: () => now);
      await harness.session.createVault(testPassphrase);
      final controller = VaultController(session: harness.session);
      final rec = sampleLogin(
        title: 'Example',
        username: 'alice',
        password: 'Alice!Secret9',
        website: 'https://example.com',
      );
      await controller.addRecord(rec);

      final settings = SettingsController(harness.preferences);
      await settings.setAutoLockMinutes(5);
      final autoLock = AutoLockService(
        session: harness.session,
        settings: settings,
        clock: () => now,
      );
      final bridge = WindowsAutofillBridge(
        session: harness.session,
        autoLock: autoLock,
        preferences: harness.preferences,
        appVersion: '0.3.0',
      );

      // Advance clock past the 5-minute auto-lock window
      now = now.add(const Duration(minutes: 6));

      final resp = await bridge.handleEnvelope(<String, Object?>{
        'callerOrigin': validChromiumOrigin,
        'browserProcess': 'msedge.exe',
        'payload': <String, Object?>{
          'action': 'get_credential',
          'url': 'https://example.com',
          'recordId': rec.id,
        },
      });
      expect(resp['ok'], isFalse);
      expect(resp['status'], 'locked');
      expect(harness.session.isUnlocked, isFalse);

      controller.dispose();
      await harness.dispose();
    });
  });
}
