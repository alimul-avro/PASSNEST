import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:passnest/application/auto_lock_service.dart';
import 'package:passnest/design/theme/theme_controller.dart';

import '../helpers/test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestHarness harness;
  late SettingsController settings;
  late AutoLockService autoLock;
  late DateTime now;

  setUp(() async {
    now = DateTime.utc(2026, 5, 1, 12);
    harness = await TestHarness.create();
    await harness.session.createVault(testPassphrase);
    settings = SettingsController(harness.preferences);
    autoLock = AutoLockService(
      session: harness.session,
      settings: settings,
      clock: () => now,
    );
    autoLock.start();
  });

  tearDown(() async {
    autoLock.dispose();
    await harness.dispose();
  });

  test('locks when the app is sent to the background', () async {
    await settings.setLockOnBackground(true);
    expect(harness.session.isUnlocked, isTrue);
    autoLock.didChangeAppLifecycleState(AppLifecycleState.paused);
    expect(harness.session.isUnlocked, isFalse);
    expect(harness.session.documentOrNull, isNull);
  });

  test('locks after the timeout elapses while suspended', () async {
    await settings.setLockOnBackground(false);
    await settings.setAutoLockMinutes(5);
    autoLock.didChangeAppLifecycleState(AppLifecycleState.paused);
    expect(harness.session.isUnlocked, isTrue,
        reason: 'background lock is disabled');

    now = now.add(const Duration(minutes: 6));
    autoLock.didChangeAppLifecycleState(AppLifecycleState.resumed);
    expect(harness.session.isUnlocked, isFalse);
  });

  test('a short suspension keeps the vault open', () async {
    await settings.setLockOnBackground(false);
    await settings.setAutoLockMinutes(10);
    autoLock.didChangeAppLifecycleState(AppLifecycleState.paused);
    now = now.add(const Duration(minutes: 2));
    autoLock.didChangeAppLifecycleState(AppLifecycleState.resumed);
    expect(harness.session.isUnlocked, isTrue);
  });

  test('focus loss alone does not lock', () async {
    await settings.setLockOnBackground(true);
    autoLock.didChangeAppLifecycleState(AppLifecycleState.inactive);
    expect(harness.session.isUnlocked, isTrue);
  });

  test('manual lock clears the key and the document', () async {
    final key = harness.session.requireDataKey();
    await autoLock.lockNow();
    expect(key.isDestroyed, isTrue);
    expect(harness.session.isUnlocked, isFalse);
  });

  test('the ticker locks an idle vault', () async {
    await settings.setAutoLockMinutes(1);
    // The activity timestamp is real wall-clock time, so the clock has to be
    // ahead of it for the inactivity comparison to trigger.
    now = DateTime.now().add(const Duration(minutes: 2));
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    expect(harness.session.isUnlocked, isFalse);
  });
}
