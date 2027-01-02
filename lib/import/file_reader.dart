import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../core/errors/app_exception.dart';
import '../domain/models/record_type.dart';
import '../domain/models/vault_category.dart';
import '../domain/models/vault_document.dart';
import '../domain/models/vault_field.dart';
import '../domain/models/vault_record.dart';
import '../kdbx/entry_strings.dart';
import '../kdbx/kdbx_codec.dart';
import '../kdbx/kdbx_database.dart';
import '../kdbx/kdbx_file.dart';

/// The password files that PASSNEST reads, besides CSV, which has its own
/// preview.
enum PasswordFileKind {
  kdbx('KeePass database'),
  passnest('PASSNEST file'),
  backup('PASSNEST backup'),
  keepassXml('KeePass XML'),
  bitwarden('Bitwarden export'),
  onePassword('1Password export'),
  protonPass('Proton Pass export'),
  enpass('Enpass export'),
  csv('CSV file');

  const PasswordFileKind(this.label);

  final String label;

  /// Whether the file can only be opened with its passphrase.
  bool get isEncrypted => this == kdbx || this == passnest || this == backup;
}

/// Recognizes password files, and reads those that aren't encrypted.
class FileReader {
  const FileReader._();

  static const String _unknown =
      'PASSNEST does not know this kind of file. It reads .kdbx, .passnest, '
      '.pnvault, CSV, KeePass XML and the exports of Bitwarden, 1Password, '
      'Proton Pass and Enpass.';

  static PasswordFileKind kindOf(String name, Uint8List bytes) {
    final ending = name.toLowerCase().split('.').last;
    if (KdbxDatabase.recognizes(bytes)) {
      return PasswordFileKind.kdbx;
    }
    if (ending == 'kdb') {
      throw const ValidationException(
          'This is a KeePass 1 database (.kdb). Open it in KeePassXC and save '
          'it as .kdbx first.');
    }
    if (ending == 'csv') {
      return PasswordFileKind.csv;
    }
    if (bytes.length > 4 && bytes[0] == 0x50 && bytes[1] == 0x4b) {
      final files = _zipNames(bytes);
      if (files.contains('export.data')) {
        return PasswordFileKind.onePassword;
      }
      if (files.any((f) => f.endsWith('data.json'))) {
        return PasswordFileKind.protonPass;
      }
      throw const ValidationException(_unknown);
    }
    final start = utf8
        .decode(bytes.take(200).toList(), allowMalformed: true)
        .replaceFirst('\uFEFF', '')
        .trimLeft();
    if (start.startsWith('<')) {
      return PasswordFileKind.keepassXml;
    }
    if (start.startsWith('{')) {
      final json = _json(bytes);
      if (json['format'] == 'passnest.vault') {
        return PasswordFileKind.passnest;
      }
      if (json['format'] == 'passnest.backup') {
        return PasswordFileKind.backup;
      }
      if (json['encrypted'] == true) {
        throw const ValidationException(
            'This export is encrypted by the other app. Export it again without '
            'encryption, import it, and then delete that file.');
      }
      if (json['vaults'] is Map) {
        return PasswordFileKind.protonPass;
      }
      final items = json['items'];
      if (items is List) {
        return items.any((i) =>
                i is Map &&
                i['fields'] is List &&
                i['login'] == null &&
                i['type'] == null)
            ? PasswordFileKind.enpass
            : PasswordFileKind.bitwarden;
      }
    }
    throw const ValidationException(_unknown);
  }

  /// The contents of a file that needs no passphrase, other than CSV.
  static VaultDocument read(PasswordFileKind kind, Uint8List bytes) {
    try {
      return switch (kind) {
        PasswordFileKind.keepassXml => KdbxCodec.decode(KdbxPayload(
            xml: bytes, innerStreamId: 0, innerStreamKey: Uint8List(0))),
        PasswordFileKind.bitwarden => _bitwarden(_json(bytes)),
        PasswordFileKind.onePassword =>
          _onePassword(_json(_unzip(bytes, 'export.data'))),
        PasswordFileKind.protonPass =>
          _proton(_json(bytes[0] == 0x50 ? _unzip(bytes, 'data.json') : bytes)),
        PasswordFileKind.enpass => _enpass(_json(bytes)),
        _ => throw const ValidationException(_unknown),
      };
    } on AppException {
      rethrow;
    } catch (_) {
      throw const ValidationException('That file is damaged or incomplete.');
    }
  }

  static Map<String, dynamic> _json(List<int> bytes) {
    try {
      final decoded = jsonDecode(utf8.decode(bytes).replaceFirst('\uFEFF', ''));
      return decoded as Map<String, dynamic>;
    } catch (_) {
      throw const ValidationException(_unknown);
    }
  }

  static VaultDocument _bitwarden(Map<String, dynamic> json) {
    final out = _Builder();
    final folders = <String, String>{
      for (final f in _maps(json['folders'])) _text(f['id']): _text(f['name']),
    };
    for (final item in _maps(json['items'])) {
      final login = _map(item['login']);
      final card = _map(item['card']);
      final identity = _map(item['identity']);
      final uris = _maps(login['uris']).map((u) => _text(u['uri'])).toList();
      out.add(
        note: item['type'] == 2,
        title: _text(item['name']),
        username: _text(login['username']),
        password: _text(login['password']),
        website: uris.isEmpty ? '' : uris.first,
        otp: _text(login['totp']),
        notes: _text(item['notes']),
        group: folders[_text(item['folderId'])],
        favorite: item['favorite'] == true,
        more: <(String, String, bool)>[
          for (final uri in uris.skip(1)) ('Website', uri, false),
          for (final e in card.entries) (e.key, _text(e.value), true),
          for (final e in identity.entries) (e.key, _text(e.value), false),
          for (final f in _maps(item['fields']))
            (_text(f['name']), _text(f['value']), f['type'] == 1),
        ],
      );
    }
    return out.document;
  }

  static VaultDocument _onePassword(Map<String, dynamic> json) {
    final out = _Builder();
    for (final account in _maps(json['accounts'])) {
      for (final vault in _maps(account['vaults'])) {
        final group = _text(_map(vault['attrs'])['name']);
        for (final item in _maps(vault['items'])) {
          final overview = _map(item['overview']);
          final details = _map(item['details']);
          var username = '';
          var password = _text(details['password']);
          var otp = '';
          for (final f in _maps(details['loginFields'])) {
            if (f['designation'] == 'username') username = _text(f['value']);
            if (f['designation'] == 'password') password = _text(f['value']);
          }
          final more = <(String, String, bool)>[];
          for (final section in _maps(details['sections'])) {
            for (final f in _maps(section['fields'])) {
              final value = _map(f['value']);
              if (value.isEmpty) continue;
              final text = _text(value.values.first);
              if (value.keys.first == 'totp' && otp.isEmpty) {
                otp = text;
              } else {
                more.add(
                    (_text(f['title']), text, value.keys.first == 'concealed'));
              }
            }
          }
          out.add(
            note: _text(item['categoryUuid']) == '003',
            title: _text(overview['title']),
            username: username,
            password: password,
            website: _text(overview['url']),
            otp: otp,
            notes: _text(details['notesPlain']),
            group: group,
            favorite: (item['favIndex'] ?? 0) != 0,
            more: more,
          );
        }
      }
    }
    return out.document;
  }

  static VaultDocument _proton(Map<String, dynamic> json) {
    final out = _Builder();
    for (final vault in _map(json['vaults']).values.map(_map)) {
      for (final item in _maps(vault['items'])) {
        final data = _map(item['data']);
        final meta = _map(data['metadata']);
        final content = _map(data['content']);
        final name = _text(content['itemUsername']);
        final email = _text(content['itemEmail']);
        final old = _text(content['username']);
        final urls = content['urls'] is List
            ? (content['urls'] as List).map(_text).toList()
            : <String>[];
        out.add(
          note: data['type'] == 'note',
          title: _text(meta['name']),
          username: name.isNotEmpty ? name : (email.isNotEmpty ? email : old),
          password: _text(content['password']),
          website: urls.isEmpty ? '' : urls.first,
          otp: _text(content['totpUri']),
          notes: _text(meta['note']),
          group: _text(vault['name']),
          more: <(String, String, bool)>[
            if (name.isNotEmpty && email.isNotEmpty) ('Email', email, false),
            for (final url in urls.skip(1)) ('Website', url, false),
            for (final f in _maps(data['extraFields']))
              (
                _text(f['fieldName']),
                _text(_map(f['data']).values.isEmpty
                    ? ''
                    : _map(f['data']).values.first),
                f['type'] != 'text'
              ),
          ],
        );
      }
    }
    return out.document;
  }

  static VaultDocument _enpass(Map<String, dynamic> json) {
    final out = _Builder();
    final folders = <String, String>{
      for (final f in _maps(json['folders']))
        _text(f['uuid']): _text(f['title']),
    };
    for (final item in _maps(json['items'])) {
      var username = '', email = '', password = '', website = '', otp = '';
      final more = <(String, String, bool)>[];
      for (final f in _maps(item['fields'])) {
        final value = _text(f['value']);
        if (value.isEmpty) continue;
        final type = _text(f['type']);
        if (type == 'username' && username.isEmpty) {
          username = value;
        } else if (type == 'email' && email.isEmpty) {
          email = value;
        } else if (type == 'password' && password.isEmpty) {
          password = value;
        } else if (type == 'url' && website.isEmpty) {
          website = value;
        } else if (type == 'totp' && otp.isEmpty) {
          otp = value;
        } else {
          more.add((_text(f['label']), value, f['sensitive'] == 1));
        }
      }
      final inside = item['folders'];
      out.add(
        note: item['category'] == 'note',
        title: _text(item['title']),
        username: username.isNotEmpty ? username : email,
        password: password,
        website: website,
        otp: otp,
        notes: _text(item['note']),
        group: inside is List && inside.isNotEmpty
            ? folders[_text(inside.first)]
            : null,
        favorite: item['favorite'] == 1,
        more: <(String, String, bool)>[
          if (username.isNotEmpty && email.isNotEmpty) ('Email', email, false),
          ...more,
        ],
      );
    }
    return out.document;
  }

  static Map<String, dynamic> _map(Object? v) =>
      v is Map<String, dynamic> ? v : const <String, dynamic>{};

  static Iterable<Map<String, dynamic>> _maps(Object? v) => v is List
      ? v.whereType<Map<String, dynamic>>()
      : const <Map<String, dynamic>>[];

  static String _text(Object? v) =>
      v == null || v is Map || v is List ? '' : '$v';

  /// The entries of a zip file: where each starts, its packed size and how it
  /// is packed.
  static Map<String, (int, int, int)> _zip(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    var end = bytes.length - 22;
    while (end >= 0 && data.getUint32(end, Endian.little) != 0x06054b50) {
      end--;
    }
    if (end < 0) {
      throw const ValidationException('That file is damaged or incomplete.');
    }
    final count = data.getUint16(end + 10, Endian.little);
    var at = data.getUint32(end + 16, Endian.little);
    final out = <String, (int, int, int)>{};
    for (var i = 0; i < count; i++) {
      final method = data.getUint16(at + 10, Endian.little);
      final size = data.getUint32(at + 20, Endian.little);
      final nameLength = data.getUint16(at + 28, Endian.little);
      final skip = data.getUint16(at + 30, Endian.little) +
          data.getUint16(at + 32, Endian.little);
      final header = data.getUint32(at + 42, Endian.little);
      final name = utf8.decode(bytes.sublist(at + 46, at + 46 + nameLength),
          allowMalformed: true);
      final start = header +
          30 +
          data.getUint16(header + 26, Endian.little) +
          data.getUint16(header + 28, Endian.little);
      out[name] = (start, size, method);
      at += 46 + nameLength + skip;
    }
    return out;
  }

  static Set<String> _zipNames(Uint8List bytes) {
    try {
      return _zip(bytes).keys.toSet();
    } catch (_) {
      throw const ValidationException('That file is damaged or incomplete.');
    }
  }

  static Uint8List _unzip(Uint8List bytes, String ending) {
    final entry =
        _zip(bytes).entries.firstWhere((e) => e.key.endsWith(ending)).value;
    final packed = bytes.sublist(entry.$1, entry.$1 + entry.$2);
    if (entry.$3 == 0) {
      return packed;
    }
    // A small file must not unpack into all of the memory.
    final out = BytesBuilder(copy: false);
    final sink = ZLibDecoder(raw: true).startChunkedConversion(
        ByteConversionSink.withCallback((all) => out.add(all)));
    sink
      ..add(packed)
      ..close();
    if (out.length > 256 * 1024 * 1024) {
      throw const ValidationException('That file is too large.');
    }
    return out.takeBytes();
  }
}

class _Builder {
  final VaultDocument document = VaultDocument.empty();
  final Map<String, String> _groups = <String, String>{};

  String? _group(String? name) {
    if (name == null || name.trim().isEmpty) {
      return null;
    }
    return _groups.putIfAbsent(name, () {
      final category = VaultCategory.create(name);
      document.categories.add(category);
      return category.id;
    });
  }

  void add({
    required String title,
    String username = '',
    String password = '',
    String website = '',
    String otp = '',
    String notes = '',
    String? group,
    bool favorite = false,
    bool note = false,
    List<(String, String, bool)> more = const <(String, String, bool)>[],
  }) {
    final type = note ? RecordType.secureNote : RecordType.login;
    var record = VaultRecord.create(
        type: type, title: title.isEmpty ? 'Untitled' : title);
    record = note
        ? record.withFieldValue('body', notes)
        : record
            .withFieldValue('username', username)
            .withFieldValue('password', password)
            .withFieldValue('website', website);
    final used = <String>{};
    record = record.copyWith(
      notes: note ? '' : notes,
      favorite: favorite,
      categoryId: _group(group),
      fields: <VaultField>[
        ...record.fields,
        if (otp.isNotEmpty) EntryStrings.otpField(_otpLink(title, otp)),
        for (final (label, value, secret) in more)
          if (value.isNotEmpty)
            _custom(
                _unused(used, label.isEmpty ? 'Field' : label), value, secret),
      ],
    );
    document.records.add(record);
  }

  static String _unused(Set<String> used, String label) {
    var out = label;
    for (var i = 2; !used.add(out); i++) {
      out = '$label ($i)';
    }
    return out;
  }

  static VaultField _custom(String label, String value, bool secret) =>
      VaultField(
        key: 'custom:$label',
        label: label,
        value: value,
        kind: secret
            ? FieldKind.secret
            : value.contains('\n')
                ? FieldKind.multiline
                : FieldKind.text,
        sensitive: secret,
        isCustom: true,
      );

  static String _otpLink(
          String title, String value) =>
      value.startsWith('otpauth:')
          ? value
          : Uri(
              scheme: 'otpauth',
              host: 'totp',
              path: '/${title.isEmpty ? 'Code' : title}',
              queryParameters: <String, String>{
                  'secret': value.replaceAll(' ', '')
                }).toString();
}
