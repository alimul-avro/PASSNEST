import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../application/vault_controller.dart';
import '../application/vault_session.dart';
import '../core/errors/app_exception.dart';
import '../core/utils/id_generator.dart';
import '../domain/models/record_type.dart';
import '../domain/models/vault_record.dart';
import '../domain/passkeys/passkey.dart';
import 'autofill_matcher.dart';
import 'autofill_models.dart';
import 'domain_matcher.dart';

/// A website that wants to create or use a passkey.
class PasskeyRequest {
  PasskeyRequest._({
    required this.isNew,
    required this.origin,
    required this.relyingParty,
    required this.userName,
    required this.userHandle,
    required this.challenge,
    required this.verified,
    required this.candidates,
    this.clientDataHash,
  });

  /// Android browsers make the client data themselves and give only its hash.
  final Uint8List? clientDataHash;

  final String id = IdGenerator.newId();
  final bool isNew;

  /// The website as the browser sees it.
  final String origin;
  final String relyingParty;
  final String userName;
  final Uint8List userHandle;
  final String challenge;
  final bool verified;

  /// To create one: the logins that could hold it. To use one: the logins
  /// with a passkey for the website.
  final List<VaultRecord> candidates;

  Map<String, Object?>? _answer;
}

/// Creates passkeys and signs in with them. The person confirms each use in
/// the window of PASSNEST, where a website can't reach.
class PasskeyService extends ChangeNotifier {
  PasskeyService({
    required VaultSession session,
    required VaultController vault,
    required Future<void> Function() focusWindow,
  })  : _session = session,
        _vault = vault,
        _focusWindow = focusWindow;

  static const Duration patience = Duration(minutes: 2);

  final VaultSession _session;
  final VaultController _vault;
  final Future<void> Function() _focusWindow;
  PasskeyRequest? _current;
  Timer? _timer;

  /// The request that waits for the person.
  PasskeyRequest? get pending => _current?._answer == null ? _current : null;

  static Map<String, Object?> _refuse(String status, String message) =>
      <String, Object?>{'ok': false, 'status': status, 'message': message};

  /// Starts a request. The answer is either a refusal or says to wait for
  /// [result]. [options] are the ones of the website, with base64url texts
  /// instead of bytes.
  ///
  /// [app] is the origin of an Android app that asks for itself, and takes the
  /// place of [url]. It names the certificate of the app, so the website
  /// refuses the answer if the app isn't its own.
  Map<String, Object?> start({
    required bool isNew,
    required String url,
    required Map<String, Object?> options,
    String? app,
    Uint8List? clientDataHash,
  }) {
    final wantedParty = (isNew ? _map(options['rp'])['id'] : options['rpId']);
    if (app != null) {
      url = 'https://${wantedParty ?? ''}';
    }
    final uri = Uri.tryParse(url);
    final host = DomainMatcher.normalizeHost(url);
    final secure = uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http' && host == 'localhost');
    if (!secure || host == null) {
      return _refuse('unsupported_page', 'Passkeys need a secure website.');
    }
    if (!_session.isUnlocked) {
      return _refuse('locked', 'PASSNEST vault is locked.');
    }
    final party = wantedParty?.toString().toLowerCase() ?? host;
    if (!mayUse(host: host, relyingParty: party)) {
      return _refuse('wrong_site', 'This passkey belongs to another website.');
    }
    final challenge = options['challenge']?.toString() ?? '';
    if (fromBase64Url(challenge).isEmpty) {
      return _refuse('invalid_request', 'The website sent no challenge.');
    }
    final records = _session.requireDocument().records;
    final existing = <({VaultRecord record, Passkey passkey})>[
      for (final record in records)
        if (Passkey.of(record) case final passkey?)
          if (passkey.relyingParty == party) (record: record, passkey: passkey),
    ];
    Set<String> ids(Object? list) => <String>{
          if (list is List)
            for (final item in list) '${_map(item)['id']}',
        };

    final user = _map(options['user']);
    final List<VaultRecord> candidates;
    if (isNew) {
      final kinds = options['pubKeyCredParams'];
      final usable = kinds is! List ||
          kinds.isEmpty ||
          kinds.any((kind) => _map(kind)['alg'] == Passkey.es256);
      if (!usable) {
        return _refuse('unsupported', 'The website wants another kind of key.');
      }
      final excluded = ids(options['excludeCredentials']);
      if (existing
          .any((e) => excluded.contains(toBase64Url(e.passkey.credentialId)))) {
        return _refuse(
            'exists', 'PASSNEST already has a passkey for this account.');
      }
      candidates = <VaultRecord>[
        for (final match in AutofillMatcher.findMatches(
            query: AutofillQuery(url: url), records: records))
          if (Passkey.of(match.record) == null) match.record,
      ];
    } else {
      final allowed = ids(options['allowCredentials']);
      candidates = <VaultRecord>[
        for (final e in existing)
          if (allowed.isEmpty ||
              allowed.contains(toBase64Url(e.passkey.credentialId)))
            e.record,
      ];
      if (candidates.isEmpty) {
        return _refuse('no_passkey', 'No passkey for this website.');
      }
    }
    final selection = _map(options['authenticatorSelection']);
    final wanted =
        isNew ? selection['userVerification'] : options['userVerification'];
    final request = PasskeyRequest._(
      isNew: isNew,
      origin: app ?? uri.origin,
      clientDataHash: clientDataHash,
      relyingParty: party,
      userName: '${user['name'] ?? user['displayName'] ?? ''}',
      userHandle: fromBase64Url('${user['id'] ?? ''}'),
      challenge: challenge,
      verified: wanted != 'discouraged',
      candidates: candidates,
    );
    _current = request;
    _timer?.cancel();
    _timer = Timer(patience, () => decline(request));
    unawaited(_focusWindow());
    notifyListeners();
    return <String, Object?>{
      'ok': true,
      'status': 'waiting',
      'requestId': request.id,
    };
  }

  static Map<Object?, Object?> _map(Object? value) =>
      value is Map ? value : const <Object?, Object?>{};

  /// Whether a website on [host] may use passkeys of [relyingParty]: its own
  /// name, or the registered domain it belongs to.
  static bool mayUse({required String host, required String relyingParty}) {
    if (host == relyingParty) {
      return true;
    }
    final domain = DomainMatcher.registrableDomain(relyingParty);
    return domain != null &&
        host.endsWith('.$relyingParty') &&
        DomainMatcher.registrableDomain(host) == domain;
  }

  /// The answer for the website. Each one is handed out once.
  Map<String, Object?> result(String requestId) {
    final request = _current;
    if (request == null || request.id != requestId) {
      return _refuse('gone', 'This request is over.');
    }
    final answer = request._answer;
    if (answer == null) {
      return <String, Object?>{
        'ok': true,
        'status': 'waiting',
        'requestId': requestId,
      };
    }
    _current = null;
    return answer;
  }

  /// A [result] in the form that Android passes on to the app or browser.
  static String toJson(Map<String, Object?> result, {required bool isNew}) {
    final made = result['credential'];
    if (made is! Map) {
      throw ValidationException('${result['message'] ?? 'No passkey.'}');
    }
    return jsonEncode(<String, Object?>{
      'id': made['id'],
      'rawId': made['id'],
      'type': 'public-key',
      'authenticatorAttachment': 'platform',
      'clientExtensionResults': <String, Object?>{
        if (isNew) 'credProps': <String, Object?>{'rk': true},
      },
      'response': <String, Object?>{
        'clientDataJSON': made['clientDataJSON'],
        'authenticatorData': made['authenticatorData'],
        if (isNew) ...<String, Object?>{
          'attestationObject': made['attestationObject'],
          'publicKey': made['publicKey'],
          'publicKeyAlgorithm': made['algorithm'],
          'transports': <String>['internal'],
        } else ...<String, Object?>{
          'signature': made['signature'],
          'userHandle': made['userHandle'],
        },
      },
    });
  }

  void cancel(String requestId) {
    final request = _current;
    if (request != null && request.id == requestId) {
      decline(request);
      _current = null;
    }
  }

  void decline(PasskeyRequest request) => _finish(
      request, _refuse('declined', 'You did not allow this in PASSNEST.'));

  void _finish(PasskeyRequest request, Map<String, Object?> answer) {
    if (!identical(request, _current) || request._answer != null) {
      return;
    }
    _timer?.cancel();
    request._answer = answer;
    notifyListeners();
  }

  /// Called when the person agreed. [record] is the login to use, or null to
  /// make a new one for a new passkey.
  Future<void> approve(PasskeyRequest request, VaultRecord? record) async {
    if (!identical(request, _current) || request._answer != null) {
      throw const ValidationException('The website is not waiting any more.');
    }
    final clientData = utf8.encode(jsonEncode(<String, Object?>{
      'type': request.isNew ? 'webauthn.create' : 'webauthn.get',
      'challenge': request.challenge,
      'origin': request.origin,
      'crossOrigin': false,
    }));
    if (!request.isNew) {
      final passkey = record == null ? null : Passkey.of(record);
      if (passkey == null || passkey.relyingParty != request.relyingParty) {
        throw const ValidationException('This login has no passkey for it.');
      }
      final signed = await passkey.sign(clientData,
          verified: request.verified, clientDataHash: request.clientDataHash);
      _finish(request, <String, Object?>{
        'ok': true,
        'status': 'done',
        'credential': <String, Object?>{
          'id': toBase64Url(passkey.credentialId),
          'clientDataJSON': toBase64Url(clientData),
          'authenticatorData': toBase64Url(signed.authenticatorData),
          'signature': toBase64Url(signed.signature),
          'userHandle': toBase64Url(passkey.userHandle),
        },
      });
      return;
    }

    final passkey = Passkey.create(
      relyingParty: request.relyingParty,
      userName: request.userName,
      userHandle: request.userHandle,
    );
    if (record == null) {
      final fresh = VaultRecord.create(
              type: RecordType.login, title: request.relyingParty)
          .withFieldValue('username', request.userName)
          .withFieldValue(
              'website',
              request.origin.startsWith('android:')
                  ? 'https://${request.relyingParty}'
                  : request.origin);
      await _vault.addRecord(
          fresh.copyWith(fields: [...fresh.fields, ...passkey.toFields()]));
    } else {
      final now = _session.requireDocument().recordById(record.id) ?? record;
      await _vault.updateRecord(now.copyWith(fields: [
        for (final field in now.fields)
          if (!Passkey.isPasskeyField(field)) field,
        ...passkey.toFields(),
      ]));
    }
    final made = passkey.attest(verified: request.verified);
    _finish(request, <String, Object?>{
      'ok': true,
      'status': 'done',
      'credential': <String, Object?>{
        'id': toBase64Url(passkey.credentialId),
        'clientDataJSON': toBase64Url(clientData),
        'attestationObject': toBase64Url(made.attestationObject),
        'authenticatorData': toBase64Url(made.authenticatorData),
        'publicKey': toBase64Url(made.publicKey),
        'algorithm': Passkey.es256,
      },
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
