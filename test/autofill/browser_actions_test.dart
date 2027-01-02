import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hashes;
import 'package:flutter_test/flutter_test.dart';
import 'package:passnest/application/auto_lock_service.dart';
import 'package:passnest/autofill/passkey_service.dart';
import 'package:passnest/autofill/windows_autofill_bridge.dart';
import 'package:passnest/design/theme/theme_controller.dart';
import 'package:passnest/domain/models/vault_record.dart';
import 'package:passnest/domain/passkeys/passkey.dart';
import 'package:passnest/kdbx/entry_strings.dart';
import 'package:pointycastle/export.dart';

import '../helpers/test_support.dart';

Map<String, Object?> _map(Object? value) => (value! as Map).cast();

/// Checks a signature the way a website does.
bool _verify(Uint8List spki, List<int> message, Uint8List der) {
  final curve = ECCurve_secp256r1();
  BigInt number(List<int> bytes) =>
      BigInt.parse(bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
          radix: 16);
  final rLength = der[3];
  final r = number(der.sublist(4, 4 + rLength));
  final s = number(der.sublist(6 + rLength));
  final point = curve.curve.decodePoint(spki.sublist(spki.length - 65));
  final verifier = ECDSASigner(SHA256Digest())
    ..init(false, PublicKeyParameter(ECPublicKey(point, curve)));
  return verifier.verifySignature(
      Uint8List.fromList(message), ECSignature(r, s));
}

void main() {
  late TestHarness harness;
  late WindowsAutofillBridge bridge;

  setUp(() async {
    harness = await TestHarness.create();
    await harness.session.createVault(testPassphrase);
    bridge = WindowsAutofillBridge(
      session: harness.session,
      autoLock: AutoLockService(
        session: harness.session,
        settings: SettingsController(harness.preferences),
      ),
      preferences: harness.preferences,
      appVersion: '1',
    );
  });
  tearDown(() async {
    bridge.passkeys.dispose();
    await harness.dispose();
  });

  Future<Map<String, Object?>> send(Map<String, Object?> payload) =>
      bridge.handleEnvelope(<String, Object?>{
        'callerOrigin':
            'chrome-extension://${WindowsAutofillBridge.defaultChromiumExtensionId}/',
        'browserProcess': 'chrome.exe',
        'payload': payload,
      });

  List<VaultRecord> records() => harness.session.requireDocument().records;

  test('saves a new login, and knows it afterwards', () async {
    final login = <String, Object?>{
      'url': 'https://www.example.com/login?next=1',
      'username': 'me',
      'password': 'first-password',
    };
    expect((await send({...login, 'action': 'check_login'}))['status'], 'new');
    expect((await send({...login, 'action': 'save_login'}))['status'], 'saved');
    final saved = records().single;
    expect(saved.title, 'example.com');
    expect(saved.valueOf('website'), 'https://www.example.com');
    expect(saved.valueOf('username'), 'me');
    expect(
        (await send({...login, 'action': 'check_login'}))['status'], 'known');

    login['password'] = 'second-password';
    final check = await send({...login, 'action': 'check_login'});
    expect(check['status'], 'changed');
    await send({
      ...login,
      'action': 'save_login',
      'recordId': check['recordId'],
    });
    expect(records().single.valueOf('password'), 'second-password');
    expect(
        records().single.history.single.valueOf('password'), 'first-password');
  });

  test('another website can not change a login', () async {
    await send({
      'action': 'save_login',
      'url': 'https://example.com',
      'username': 'me',
      'password': 'first-password',
    });
    final answer = await send({
      'action': 'save_login',
      'url': 'https://evil.test',
      'recordId': records().single.id,
      'username': 'me',
      'password': 'changed',
    });
    expect(answer['status'], 'domain_mismatch');
    expect(records().single.valueOf('password'), 'first-password');
  });

  test('gives the one-time code only to the right website', () async {
    final base = sampleLogin(title: 'A', website: 'https://example.com');
    await harness.session.replaceDocument(
        harness.session.requireDocument().copyWith(records: <VaultRecord>[
      base.copyWith(fields: [
        ...base.fields,
        EntryStrings.otpField('otpauth://totp/a?secret=GEZDGNBVGY3TQOJQ'),
      ]),
    ]));
    final id = records().single.id;
    final right = await send(
        {'action': 'get_code', 'url': 'https://example.com', 'recordId': id});
    expect(right['code'], matches(RegExp(r'^\d{6}$')));
    final wrong = await send(
        {'action': 'get_code', 'url': 'https://evil.test', 'recordId': id});
    expect(wrong['status'], 'domain_mismatch');
  });

  test('everything new needs an open vault', () async {
    harness.session.lock();
    for (final action in <String>[
      'get_code',
      'generate_password',
      'check_login',
      'save_login',
      'passkey_create',
      'passkey_get',
    ]) {
      expect((await send({'action': action, 'url': 'https://a.com'}))['status'],
          'locked',
          reason: action);
    }
  });

  final challenge = toBase64Url(List<int>.generate(32, (i) => i));
  Map<String, Object?> creation(String party) => <String, Object?>{
        'challenge': challenge,
        'rp': {'id': party, 'name': 'Example'},
        'user': {
          'id': toBase64Url(utf8.encode('user-1')),
          'name': 'me@example.com',
        },
        'pubKeyCredParams': [
          {'type': 'public-key', 'alg': -7},
        ],
      };

  test('creates a passkey and signs in with it', () async {
    final asked = await send({
      'action': 'passkey_create',
      'url': 'https://login.example.com/new',
      'options': creation('example.com'),
    });
    expect(asked['status'], 'waiting');
    final id = asked['requestId'];
    expect(
        (await send({'action': 'passkey_result', 'requestId': id}))['status'],
        'waiting');
    await bridge.passkeys.approve(bridge.passkeys.pending!, null);
    final made = _map((await send(
        {'action': 'passkey_result', 'requestId': id}))['credential']);
    final spki = fromBase64Url('${made['publicKey']}');
    final record = records().single;
    final passkey = Passkey.of(record)!;
    expect(passkey.relyingParty, 'example.com');
    expect(toBase64Url(passkey.credentialId), made['id']);
    final data = fromBase64Url('${made['authenticatorData']}');
    expect(data.sublist(0, 32),
        hashes.sha256.convert(utf8.encode('example.com')).bytes);
    expect(data[32], 0x5d);

    final options = <String, Object?>{
      'challenge': challenge,
      'rpId': 'example.com',
      'allowCredentials': [
        {'type': 'public-key', 'id': made['id']},
      ],
    };
    final login = await send({
      'action': 'passkey_get',
      'url': 'https://example.com',
      'options': options,
    });
    await bridge.passkeys.approve(
        bridge.passkeys.pending!, bridge.passkeys.pending!.candidates.single);
    final signed = _map((await send({
      'action': 'passkey_result',
      'requestId': login['requestId'],
    }))['credential']);
    final client = fromBase64Url('${signed['clientDataJSON']}');
    expect(jsonDecode(utf8.decode(client)), <String, Object?>{
      'type': 'webauthn.get',
      'challenge': challenge,
      'origin': 'https://example.com',
      'crossOrigin': false,
    });
    expect(
        _verify(
            spki,
            <int>[
              ...fromBase64Url('${signed['authenticatorData']}'),
              ...hashes.sha256.convert(client).bytes,
            ],
            fromBase64Url('${signed['signature']}')),
        isTrue);

    // The same account can't get a second one.
    final again = await send({
      'action': 'passkey_create',
      'url': 'https://example.com',
      'options': <String, Object?>{
        ...creation('example.com'),
        'excludeCredentials': [
          {'type': 'public-key', 'id': made['id']},
        ],
      },
    });
    expect(again['status'], 'exists');
  });

  test('an Android app and an Android browser use the same passkeys', () async {
    final passkeys = bridge.passkeys;
    const app = 'android:apk-key-hash:abc';
    Future<Map<String, Object?>> answer(Map<String, Object?> started,
        {required bool isNew}) async {
      expect(started['ok'], isTrue, reason: '$started');
      final request = passkeys.pending!;
      await passkeys.approve(request, isNew ? null : request.candidates.single);
      return _map(jsonDecode(
          PasskeyService.toJson(passkeys.result(request.id), isNew: isNew)));
    }

    final made = await answer(
        passkeys.start(isNew: true, url: '', app: app, options: {
          'rp': {'id': 'example.com', 'name': 'Example'},
          'user': {
            'id': toBase64Url([1, 2, 3]),
            'name': 'me'
          },
          'challenge': toBase64Url([9, 9]),
          'pubKeyCredParams': [
            {'type': 'public-key', 'alg': -7}
          ],
        }),
        isNew: true);
    final response = _map(made['response']);
    expect(
        _map(jsonDecode(utf8.decode(
            fromBase64Url(response['clientDataJSON']! as String))))['origin'],
        app);
    expect(records().last.valueOf('website'), 'https://example.com');

    // The browser gives the hash of what it signs for.
    final hash = Uint8List.fromList(hashes.sha256.convert([7]).bytes);
    final used = await answer(
        passkeys.start(
            isNew: false,
            url: 'https://login.example.com',
            clientDataHash: hash,
            options: {
              'rpId': 'example.com',
              'challenge': toBase64Url([5]),
            }),
        isNew: false);
    expect(used['id'], made['id']);
    final signed = _map(used['response']);
    expect(
        _verify(
            fromBase64Url(response['publicKey']! as String),
            [
              ...fromBase64Url(signed['authenticatorData']! as String),
              ...hash,
            ],
            fromBase64Url(signed['signature']! as String)),
        isTrue);
  });

  test('the search finds any login, and filling it needs a yes', () async {
    await send({
      'action': 'save_login',
      'url': 'https://example.com',
      'username': 'me',
      'password': 'first-password',
    });
    final id = records().single.id;
    final found = await send(
        {'action': 'search', 'text': 'EXAM me', 'url': 'https://other.test'});
    final item = _map((found['results']! as List).single);
    expect(item['id'], id);
    expect(item['belongsHere'], isFalse);
    expect(jsonEncode(found), isNot(contains('first-password')));
    final wanted = <String, Object?>{
      'action': 'get_credential',
      'url': 'https://other.test',
      'recordId': id,
    };
    expect((await send(wanted))['status'], 'domain_mismatch');
    final filled = await send({...wanted, 'confirmed': true});
    expect(_map(filled['credential'])['password'], 'first-password');
    harness.session.lock();
    expect(
        (await send({'action': 'search', 'text': 'exam'}))['status'], 'locked');
  });

  test('a website can not use the passkeys of another', () async {
    for (final url in <String>[
      'https://evil.test',
      'https://example.com.evil.test',
      'https://notexample.com',
      'http://example.com',
    ]) {
      final answer = await send({
        'action': 'passkey_get',
        'url': url,
        'options': {'challenge': challenge, 'rpId': 'example.com'},
      });
      expect(answer['ok'], isFalse, reason: url);
      expect(bridge.passkeys.pending, isNull);
    }
    expect(
        PasskeyService.mayUse(host: 'a.github.io', relyingParty: 'github.io'),
        isFalse);
    expect(PasskeyService.mayUse(host: 'example.com', relyingParty: 'com'),
        isFalse);
  });

  test('a declined request gives no credential', () async {
    final asked = await send({
      'action': 'passkey_create',
      'url': 'https://example.com',
      'options': creation('example.com'),
    });
    bridge.passkeys.decline(bridge.passkeys.pending!);
    final answer = await send(
        {'action': 'passkey_result', 'requestId': asked['requestId']});
    expect(answer['status'], 'declined');
    expect(records(), isEmpty);
  });
}
