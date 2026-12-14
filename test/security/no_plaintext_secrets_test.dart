import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:passnest/core/errors/app_exception.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/test_support.dart';

/// Proves that no user secret reaches persistent storage in readable form.
void main() {
  const String title = 'UniqueTitleAlpha';
  const String username = 'unique-user@example.com';
  const String password = 'UniqueSecretValue!999';
  const String notes = 'Unique note text for the storage test';
  const String tag = 'uniqueTagAlpha';

  test('vault and rotated copy contain no plaintext record data', () async {
    final harness = await TestHarness.create();
    await harness.session.createVault(testPassphrase);
    harness.session.requireDocument().records.add(
          sampleLogin(
            title: title,
            username: username,
            password: password,
            notes: notes,
            tags: const <String>[tag],
          ),
        );
    await harness.session.persist();
    await harness.session.persist(); // ensure a .bak copy exists

    final files = <File>[
      harness.storage.vaultFile,
      harness.storage.backupFile,
    ];
    var checked = 0;
    for (final file in files) {
      if (!await file.exists()) {
        continue;
      }
      checked++;
      final bytes = await file.readAsBytes();
      final latin = latin1.decode(bytes, allowInvalid: true);
      final utf8Text = utf8.decode(bytes, allowMalformed: true);
      for (final needle in <String>[
        title,
        username,
        password,
        notes,
        tag,
        testPassphrase
      ]) {
        expect(latin.contains(needle), isFalse,
            reason: '${file.path} leaked "$needle" (latin1)');
        expect(utf8Text.contains(needle), isFalse,
            reason: '${file.path} leaked "$needle" (utf8)');
      }
      expect(latin, contains('passnest.vault'));
    }
    expect(checked, greaterThanOrEqualTo(2));

    await harness.dispose();
  });

  test('temporary files are removed and never contain plaintext', () async {
    final harness = await TestHarness.create();
    await harness.session.createVault(testPassphrase);
    final entries = await harness.directory.list().toList();
    for (final entry in entries) {
      if (entry is File) {
        final text =
            latin1.decode(await entry.readAsBytes(), allowInvalid: true);
        expect(text.contains(testPassphrase), isFalse);
      }
      expect(entry.path.contains('.tmp-'), isFalse,
          reason: 'leftover temporary file: ${entry.path}');
    }
    await harness.dispose();
  });

  test('preferences contain no vault secret or passphrase', () async {
    final harness = await TestHarness.create();
    await harness.session.createVault(testPassphrase);
    harness.session.requireDocument().records.add(
          sampleLogin(password: password, username: username),
        );
    await harness.session.persist();
    final preferences = await SharedPreferences.getInstance();
    for (final key in preferences.getKeys()) {
      final value = preferences.get(key);
      final text = value?.toString() ?? '';
      expect(text.contains(testPassphrase), isFalse);
      expect(text.contains(password), isFalse);
      expect(text.contains(username), isFalse);
    }
    await harness.dispose();
  });

  test('the master passphrase is never retained on the session', () async {
    final harness = await TestHarness.create();
    await harness.session.createVault(testPassphrase);
    // There is deliberately no property exposing the passphrase; the strongest
    // observable assertion is that vault state has no passphrase field and the
    // mounted secret is only the 32-byte data key.
    expect(harness.session.requireDataKey().bytes.length, 32);
    expect(harness.session.requireDataKey().bytes,
        isNot(equals(utf8.encode(testPassphrase))));
    harness.session.lock();
    expect(
        harness.session.requireDataKey, throwsA(isA<VaultLockedException>()));
    await harness.dispose();
  });
}
