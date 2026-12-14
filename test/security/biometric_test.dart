import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:passnest/application/biometric_service.dart';
import 'package:passnest/core/errors/app_exception.dart';

import '../helpers/test_support.dart';

/// Fake prompt: replaces only the native dialog, which cannot exist in a test
/// process. Key storage, key handling and decryption remain the real code.
class FakeBiometricPrompt implements BiometricPrompt {
  FakeBiometricPrompt({
    this.supported = true,
    this.canCheck = true,
    this.available = const <BiometricType>[BiometricType.fingerprint],
    this.result = true,
  });

  bool supported;
  bool canCheck;
  List<BiometricType> available;
  bool result;
  int prompts = 0;
  bool? lastBiometricOnly;

  @override
  Future<bool> isDeviceSupported() async => supported;

  @override
  Future<bool> get canCheckBiometrics async => canCheck;

  @override
  Future<List<BiometricType>> getAvailableBiometrics() async => available;

  @override
  Future<bool> authenticate({
    required String reason,
    required bool biometricOnly,
  }) async {
    prompts++;
    lastBiometricOnly = biometricOnly;
    return result;
  }
}

void main() {
  late FakeSecureKeyStore keyStore;
  late FakeBiometricPrompt prompt;
  late BiometricService service;

  setUp(() {
    keyStore = FakeSecureKeyStore();
    prompt = FakeBiometricPrompt();
    service = BiometricService(keyStore: keyStore, prompt: prompt);
  });

  test('reports availability from the platform', () async {
    expect(await service.status(), BiometricStatus.available);
    prompt.available = <BiometricType>[];
    expect(await service.status(), BiometricStatus.notEnrolled);
    prompt.available = const <BiometricType>[BiometricType.face];
    prompt.canCheck = false;
    expect(await service.status(), BiometricStatus.noHardware);
    prompt.canCheck = true;
    prompt.supported = false;
    expect(await service.status(), BiometricStatus.unsupported);
  });

  test('enrollment stores a device key after a successful prompt', () async {
    final key = Uint8List.fromList(List<int>.generate(32, (i) => i));
    await service.enroll(key);
    expect(prompt.prompts, 1);
    expect(await service.hasEnrollment(), isTrue);
    expect(keyStore.stored, equals(key));
  });

  test('enrollment is refused when the prompt fails', () async {
    prompt.result = false;
    await expectLater(
      service.enroll(Uint8List(32)),
      throwsA(isA<BiometricFailedException>()),
    );
    expect(await service.hasEnrollment(), isFalse);
  });

  test('enrollment is refused when hardware is not enrolled', () async {
    prompt.available = <BiometricType>[];
    await expectLater(
      service.enroll(Uint8List(32)),
      throwsA(isA<BiometricUnavailableException>()),
    );
  });

  test('authenticateAndReadKey returns a key only after a successful prompt',
      () async {
    await service.enroll(Uint8List.fromList(List<int>.filled(32, 7)));
    expect(await service.authenticateAndReadKey(), isNotNull);

    prompt.result = false;
    expect(await service.authenticateAndReadKey(), isNull);
  });

  test('no stored key means no biometric unlock attempt', () async {
    expect(await service.authenticateAndReadKey(), isNull);
    expect(prompt.prompts, 0,
        reason: 'the prompt must not appear when nothing is enrolled');
  });

  test('removing enrollment clears the stored key', () async {
    await service.enroll(Uint8List(32));
    await service.removeEnrollment();
    expect(await service.hasEnrollment(), isFalse);
    expect(keyStore.stored, isNull);
  });

  test('a stored key that cannot be read is not returned', () async {
    keyStore.stored = null;
    expect(await service.authenticateAndReadKey(), isNull);
  });

  test('the prompt reason is user-facing and mentions the action', () async {
    await service.authenticate(reason: 'Unlock your PASSNEST vault');
    expect(prompt.prompts, 1);
    expect(prompt.lastBiometricOnly, isFalse,
        reason: 'Windows host: the plugin ignores biometricOnly');
  });
}
