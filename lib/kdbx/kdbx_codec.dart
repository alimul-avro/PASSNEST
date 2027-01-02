import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pointycastle/export.dart' show StreamCipher;
import 'package:xml/xml.dart';

import '../core/errors/app_exception.dart';
import '../core/security/secure_random.dart';
import '../domain/models/record_type.dart';
import '../domain/models/vault_attachment.dart';
import '../domain/models/vault_category.dart';
import '../domain/models/vault_document.dart';
import '../domain/models/vault_record.dart';
import 'entry_strings.dart';
import 'kdbx_ciphers.dart';
import 'kdbx_file.dart';

/// Converts between the XML inside a KDBX file and a [VaultDocument].
///
/// Elements that PASSNEST doesn't use, such as icons, colors and auto-type
/// settings, are kept as they are and written back, so that opening a database
/// here never removes anything that another app put into it.
class KdbxCodec {
  const KdbxCodec._();

  static const String _typeKey = 'PASSNEST.Type';
  static const String _favoriteTag = 'Favorite';
  static const String _noUuid = 'AAAAAAAAAAAAAAAAAAAAAA==';

  // Reading

  static VaultDocument decode(KdbxPayload payload, {Uint8List? headerHash}) {
    final XmlDocument xml;
    try {
      xml = XmlDocument.parse(utf8.decode(payload.xml));
    } on FormatException {
      throw const CorruptedVaultException(
          'The contents of this database are not readable.');
    }
    try {
      return _decode(xml, payload, headerHash);
    } on FormatException {
      throw const CorruptedVaultException(
          'The contents of this database are not readable.');
    }
  }

  static VaultDocument _decode(
      XmlDocument xml, KdbxPayload payload, Uint8List? headerHash) {
    final file = xml.rootElement;
    final meta = file.getElement('Meta');
    final root = file.getElement('Root');
    final top = root?.getElement('Group');
    if (file.name.local != 'KeePassFile' || root == null || top == null) {
      throw const CorruptedVaultException();
    }
    final storedHash = meta?.getElement('HeaderHash')?.innerText.trim();
    if (headerHash != null &&
        storedHash != null &&
        storedHash.isNotEmpty &&
        storedHash != base64.encode(headerHash)) {
      throw const CorruptedVaultException(
          'The header of this database was changed.');
    }

    // Protected values share one stream, in the order of the document.
    StreamCipher? stream;
    for (final element in file.descendantElements) {
      if (element.getAttribute('Protected')?.toLowerCase() == 'true') {
        final sealed = base64.decode(_compact(element.innerText));
        stream ??= KdbxCiphers.innerStream(
            payload.innerStreamId, payload.innerStreamKey);
        final plain = stream.process(sealed);
        element.innerText = element.name.local == 'Binary'
            ? base64.encode(plain)
            : utf8.decode(plain, allowMalformed: true);
      }
    }

    final binaries = <String, Uint8List>{
      for (var i = 0; i < payload.binaries.length; i++)
        '$i': payload.binaries[i],
    };
    for (final binary in meta?.getElement('Binaries')?.childElements ??
        const <XmlElement>[]) {
      final data = base64.decode(_compact(binary.innerText));
      binaries[binary.getAttribute('ID') ?? ''] =
          binary.getAttribute('Compressed')?.toLowerCase() == 'true'
              ? KdbxFile.inflate(data)
              : data;
    }

    final categories = <VaultCategory>[];
    final records = <VaultRecord>[];
    void readGroup(XmlElement group, String? id) {
      for (final child in group.childElements) {
        if (child.name.local == 'Entry') {
          records.add(_readEntry(child, id, binaries));
        } else if (child.name.local == 'Group') {
          final category = _readGroup(child, id);
          categories.add(category);
          readGroup(child, category.id);
        }
      }
    }

    readGroup(top, null);

    final binUuid = _text(meta, 'RecycleBinUUID');
    final binId =
        binUuid.isEmpty || binUuid == _noUuid ? null : idForUuid(binUuid);
    final deleted = <String, DateTime>{
      for (final item in root.getElement('DeletedObjects')?.childElements ??
          const <XmlElement>[])
        if (_text(item, 'UUID').isNotEmpty)
          idForUuid(_text(item, 'UUID')):
              _time(_text(item, 'DeletionTime')) ?? DateTime.now().toUtc(),
    };
    final limit = int.tryParse(_text(meta, 'HistoryMaxItems')) ?? 10;
    final topUuid = _text(top, 'UUID');
    final document = VaultDocument(
      vaultId:
          topUuid.isEmpty ? SecureRandomSource.hex(16) : idForUuid(topUuid),
      createdAt: _time(_text(top.getElement('Times'), 'CreationTime')) ??
          DateTime.now().toUtc(),
      updatedAt:
          _time(_text(meta, 'SettingsChanged')) ?? DateTime.now().toUtc(),
      records: <VaultRecord>[],
      categories: categories,
      deleted: deleted,
      recycleBinId: categories.any((c) => c.id == binId) ? binId : null,
      recycleBinEnabled:
          _text(meta, 'RecycleBinEnabled').toLowerCase() != 'false',
      historyLimit: limit < 0 ? 1000000 : limit,
      name: _text(meta, 'DatabaseName'),
      extra: '<Extra>${_keep(meta, const <String>{
            'DatabaseName',
            'HeaderHash',
            'Binaries',
            'RecycleBinUUID',
            'RecycleBinEnabled',
            'RecycleBinChanged',
            'HistoryMaxItems',
          }, wrap: 'Meta')}${_keep(top, const <String>{
            'UUID',
            'Entry',
            'Group',
          }, wrap: 'Group')}</Extra>',
    );
    for (final record in records) {
      (document.isInRecycleBin(record.categoryId)
              ? document.trash
              : document.records)
          .add(record);
    }
    return document;
  }

  static VaultCategory _readGroup(XmlElement group, String? parent) {
    final times = group.getElement('Times');
    final created =
        _time(_text(times, 'CreationTime')) ?? DateTime.now().toUtc();
    return VaultCategory(
      id: idForUuid(_text(group, 'UUID')),
      name: _text(group, 'Name'),
      createdAt: created,
      updatedAt: _time(_text(times, 'LastModificationTime')) ?? created,
      parentId: parent,
      notes: _text(group, 'Notes'),
      extra: '<Extra>${_keep(group, const <String>{
            'UUID',
            'Name',
            'Notes',
            'Times',
            'Entry',
            'Group',
          })}${_keep(times, _ownTimes, wrap: 'Times')}</Extra>',
    );
  }

  static const Set<String> _ownTimes = <String>{
    'CreationTime',
    'LastModificationTime',
  };

  static VaultRecord _readEntry(
      XmlElement entry, String? category, Map<String, Uint8List> binaries,
      {bool old = false}) {
    var type = RecordType.login;
    final customData = entry.getElement('CustomData');
    for (final item in customData?.childElements.toList() ?? <XmlElement>[]) {
      if (_text(item, 'Key') == _typeKey) {
        type = RecordType.fromName(_text(item, 'Value'));
        item.remove();
      }
    }
    if (customData != null && customData.childElements.isEmpty) {
      customData.remove();
    }
    final strings = <EntryString>[
      for (final s in entry.findElements('String'))
        (
          name: _text(s, 'Key', trim: false),
          value: _text(s, 'Value', trim: false),
          protected:
              s.getElement('Value')?.getAttribute('Protected')?.toLowerCase() ==
                  'true',
        ),
    ];
    final (:title, :notes, :fields) = EntryStrings.toFields(type, strings);
    final attachments = <VaultAttachment>[];
    for (final b in entry.findElements('Binary')) {
      final value = b.getElement('Value');
      final ref = value?.getAttribute('Ref');
      attachments.add(VaultAttachment(
        name: _text(b, 'Key'),
        bytes: ref != null
            ? binaries[ref] ?? Uint8List(0)
            : base64.decode(_compact(value?.innerText ?? '')),
      ));
    }
    final tags = _text(entry, 'Tags')
        .split(RegExp('[;,]'))
        .map((tag) => tag.trim())
        .where((tag) => tag.isNotEmpty)
        .toList();
    final favorite =
        tags.any((tag) => tag.toLowerCase() == _favoriteTag.toLowerCase());
    tags.removeWhere((tag) => tag.toLowerCase() == _favoriteTag.toLowerCase());
    final times = entry.getElement('Times');
    final created =
        _time(_text(times, 'CreationTime')) ?? DateTime.now().toUtc();
    final expires = _text(times, 'Expires').toLowerCase() == 'true';
    return VaultRecord(
      id: idForUuid(_text(entry, 'UUID')),
      type: type,
      title: title,
      fields: fields,
      categoryId: category,
      favorite: favorite,
      tags: tags,
      notes: notes,
      createdAt: created,
      updatedAt: _time(_text(times, 'LastModificationTime')) ?? created,
      expiresAt: expires ? _time(_text(times, 'ExpiryTime')) : null,
      attachments: attachments,
      history: <VaultRecord>[
        if (!old)
          for (final h in entry.getElement('History')?.findElements('Entry') ??
              const <XmlElement>[])
            _readEntry(h, category, binaries, old: true),
      ],
      extra: '<Extra>${_keep(entry, const <String>{
            'UUID',
            'Tags',
            'Times',
            'String',
            'Binary',
            'History',
          })}${_keep(times, <String>{
            ..._ownTimes,
            'Expires',
            'ExpiryTime',
          }, wrap: 'Times')}</Extra>',
    );
  }

  /// The children of [element] that are not in [known], as XML text.
  static String _keep(XmlElement? element, Set<String> known, {String? wrap}) {
    if (element == null) {
      return '';
    }
    final text = StringBuffer();
    for (final child in element.childElements) {
      if (known.contains(child.name.local)) {
        continue;
      }
      // KDBX 3 writes dates as text, and KDBX 4 as numbers.
      for (final e in <XmlElement>[child, ...child.descendantElements]) {
        if (e.childElements.isEmpty &&
            RegExp(r'(Time|Changed)$').hasMatch(e.name.local) &&
            e.innerText.contains('-') &&
            _time(e.innerText) != null) {
          e.innerText = _timeText(_time(e.innerText)!);
        }
      }
      text.write(child.toXmlString());
    }
    return wrap == null ? '$text' : '<$wrap>$text</$wrap>';
  }

  static String _compact(String s) => s.replaceAll(RegExp(r'\s'), '');

  static String _text(XmlElement? parent, String name, {bool trim = true}) {
    final text = parent?.getElement(name)?.innerText ?? '';
    return trim ? text.trim() : text;
  }

  /// Seconds from year 1, where KDBX 4 starts to count, to 1970.
  static const int _epoch = 62135596800;

  static DateTime? _time(String text) {
    if (text.isEmpty) {
      return null;
    }
    if (text.contains('-')) {
      return DateTime.tryParse(text)?.toUtc();
    }
    try {
      final bytes = base64.decode(text);
      if (bytes.length != 8) {
        return null;
      }
      final seconds = ByteData.sublistView(bytes).getInt64(0, Endian.little);
      // Years 1 to 9999, which is what the format allows.
      if (seconds < 0 || seconds > 315537897599) {
        return null;
      }
      return DateTime.fromMillisecondsSinceEpoch((seconds - _epoch) * 1000,
          isUtc: true);
    } on FormatException {
      return null;
    }
  }

  static String _timeText(DateTime time) => base64.encode((ByteData(8)
        ..setInt64(0, (time.millisecondsSinceEpoch / 1000).floor() + _epoch,
            Endian.little))
      .buffer
      .asUint8List());

  // Writing

  static KdbxPayload encode(VaultDocument document) {
    final pool = _BinaryPool();
    final kept = document.extra == null
        ? null
        : XmlDocument.parse(document.extra!).rootElement;
    final now = _timeText(DateTime.now().toUtc());

    final meta = XmlElement.tag('Meta');
    meta.children.add(_element('Generator', 'PASSNEST'));
    meta.children.add(_element('DatabaseName', document.name));
    for (final child in _copies(kept?.getElement('Meta'))) {
      if (child.name.local != 'Generator') {
        meta.children.add(child);
      }
    }
    if (meta.getElement('MemoryProtection') == null) {
      meta.children.add(_parent('MemoryProtection', <XmlElement>[
        _element('ProtectTitle', 'False'),
        _element('ProtectUserName', 'False'),
        _element('ProtectPassword', 'True'),
        _element('ProtectURL', 'False'),
        _element('ProtectNotes', 'False'),
      ]));
    }
    meta.children.addAll(<XmlElement>[
      _element(
          'RecycleBinEnabled', document.recycleBinEnabled ? 'True' : 'False'),
      _element(
          'RecycleBinUUID',
          document.recycleBinId == null
              ? _noUuid
              : uuidForId(document.recycleBinId!)),
      _element('RecycleBinChanged', now),
      _element('HistoryMaxItems',
          '${document.historyLimit >= 1000000 ? -1 : document.historyLimit}'),
    ]);

    final byCategory = <String?, List<VaultRecord>>{};
    final ids = <String>{for (final c in document.categories) c.id};
    for (final record in document.records) {
      final at = ids.contains(record.categoryId) ? record.categoryId : null;
      (byCategory[at] ??= <VaultRecord>[]).add(record);
    }
    for (final record in document.trash) {
      final at = document.isInRecycleBin(record.categoryId)
          ? record.categoryId
          : document.recycleBinId;
      (byCategory[at] ??= <VaultRecord>[]).add(record);
    }
    final children = <String?, List<VaultCategory>>{};
    for (final c in document.categories) {
      final parent =
          ids.contains(c.parentId) && c.parentId != c.id ? c.parentId : null;
      (children[parent] ??= <VaultCategory>[]).add(c);
    }

    final written = <String>{};
    void fill(XmlElement group, String? id) {
      for (final record in byCategory[id] ?? const <VaultRecord>[]) {
        group.children.add(_writeEntry(record, pool));
      }
      for (final c in children[id] ?? const <VaultCategory>[]) {
        if (!written.add(c.id)) {
          continue;
        }
        final element = _writeGroup(c, isBin: c.id == document.recycleBinId);
        fill(element, c.id);
        group.children.add(element);
      }
    }

    final top = XmlElement.tag('Group');
    top.children.add(_element('UUID', uuidForId(document.vaultId)));
    final keptTop = _copies(kept?.getElement('Group'));
    if (keptTop.isEmpty) {
      final created = _timeText(document.createdAt);
      top.children.addAll(<XmlElement>[
        _element('Name', document.name.isEmpty ? 'PASSNEST' : document.name),
        _element('IconID', '48'),
        _times(created: created, modified: created),
        _element('IsExpanded', 'True'),
      ]);
    } else {
      top.children.addAll(keptTop);
    }
    fill(top, null);
    // Categories that contain each other in a circle would be lost otherwise.
    for (final c in document.categories) {
      if (written.add(c.id)) {
        final element = _writeGroup(c, isBin: false);
        fill(element, c.id);
        top.children.add(element);
      }
    }

    final xml = _parent('KeePassFile', <XmlElement>[
      meta,
      _parent('Root', <XmlElement>[
        top,
        _parent('DeletedObjects', <XmlElement>[
          for (final entry in document.deleted.entries)
            _parent('DeletedObject', <XmlElement>[
              _element('UUID', uuidForId(entry.key)),
              _element('DeletionTime', _timeText(entry.value)),
            ]),
        ]),
      ]),
    ]);

    final key = SecureRandomSource.bytes(64);
    final stream = KdbxCiphers.innerStream(3, key);
    for (final element in xml.descendantElements) {
      if (element.getAttribute('Protected')?.toLowerCase() == 'true') {
        final plain = utf8.encode(element.innerText);
        element.innerText =
            plain.isEmpty ? '' : base64.encode(stream.process(plain));
      }
    }
    return KdbxPayload(
      xml: utf8.encode(
          '<?xml version="1.0" encoding="utf-8" standalone="yes"?>\n${xml.toXmlString()}'),
      innerStreamId: 3,
      innerStreamKey: key,
      binaries: pool.all,
    );
  }

  static XmlElement _writeGroup(VaultCategory category, {required bool isBin}) {
    final kept = category.extra == null
        ? null
        : XmlDocument.parse(category.extra!).rootElement;
    final copies = _copies(kept);
    final times = <XmlElement>[
      for (final e in copies.where((e) => e.name.local == 'Times'))
        ..._copies(e),
    ];
    copies.removeWhere((e) => e.name.local == 'Times');
    return _parent('Group', <XmlElement>[
      _element('UUID', uuidForId(category.id)),
      _element('Name', category.name),
      _element('Notes', category.notes),
      if (kept == null) ...<XmlElement>[
        _element('IconID', isBin ? '43' : '48'),
        _element('IsExpanded', 'True'),
        if (isBin) _element('EnableAutoType', 'False'),
        if (isBin) _element('EnableSearching', 'False'),
      ],
      ...copies,
      _times(
        created: _timeText(category.createdAt),
        modified: _timeText(category.updatedAt),
        kept: times,
      ),
    ]);
  }

  static XmlElement _times({
    required String created,
    required String modified,
    List<XmlElement> kept = const <XmlElement>[],
    DateTime? expires,
  }) {
    final names = kept.map((e) => e.name.local).toSet();
    return _parent('Times', <XmlElement>[
      _element('CreationTime', created),
      _element('LastModificationTime', modified),
      if (!names.contains('LastAccessTime'))
        _element('LastAccessTime', modified),
      if (!names.contains('ExpiryTime'))
        _element('ExpiryTime', expires == null ? created : _timeText(expires)),
      if (!names.contains('Expires'))
        _element('Expires', expires == null ? 'False' : 'True'),
      if (!names.contains('UsageCount')) _element('UsageCount', '0'),
      if (!names.contains('LocationChanged'))
        _element('LocationChanged', modified),
      ...kept,
    ]);
  }

  static XmlElement _writeEntry(VaultRecord record, _BinaryPool pool,
      {bool old = false}) {
    final kept = record.extra == null
        ? null
        : XmlDocument.parse(record.extra!).rootElement;
    final copies = _copies(kept);
    final times = <XmlElement>[
      for (final e in copies.where((e) => e.name.local == 'Times'))
        ..._copies(e),
    ];
    copies.removeWhere((e) => e.name.local == 'Times');
    if (record.type != RecordType.login) {
      var data = copies.where((e) => e.name.local == 'CustomData').firstOrNull;
      if (data == null) {
        data = XmlElement.tag('CustomData');
        copies.add(data);
      }
      data.children.add(_parent('Item', <XmlElement>[
        _element('Key', _typeKey),
        _element('Value', record.type.name),
      ]));
    }
    return _parent('Entry', <XmlElement>[
      _element('UUID', uuidForId(record.id)),
      if (!copies.any((e) => e.name.local == 'IconID'))
        _element('IconID', _icon(record.type)),
      ...copies,
      _element(
          'Tags',
          <String>[
            ...record.tags,
            if (record.favorite) _favoriteTag,
          ].join(';')),
      _times(
        created: _timeText(record.createdAt),
        modified: _timeText(record.updatedAt),
        kept: times,
        expires: record.expiresAt,
      ),
      for (final s in EntryStrings.of(record))
        _parent('String', <XmlElement>[
          _element('Key', s.name),
          _element('Value', s.value, <String, String>{
            if (s.protected) 'Protected': 'True',
          }),
        ]),
      for (final a in record.attachments)
        _parent('Binary', <XmlElement>[
          _element('Key', a.name),
          _element(
              'Value', '', <String, String>{'Ref': '${pool.add(a.bytes)}'}),
        ]),
      if (!old)
        _parent('History', <XmlElement>[
          for (final h in record.history)
            _writeEntry(h.copyWith(id: record.id, updatedAt: h.updatedAt), pool,
                old: true),
        ]),
    ]);
  }

  static String _icon(RecordType type) => switch (type) {
        RecordType.login => '0',
        RecordType.secureNote => '7',
        RecordType.identity => '9',
        RecordType.recoveryCodes => '44',
        RecordType.wifi => '12',
        RecordType.license => '22',
      };

  static List<XmlElement> _copies(XmlElement? parent) => <XmlElement>[
        for (final child in parent?.childElements ?? const <XmlElement>[])
          child.copy(),
      ];

  static XmlElement _parent(String name, List<XmlElement> children) =>
      XmlElement.tag(name, children: children, isSelfClosing: true);

  static final RegExp _illegal =
      RegExp('[\u0000-\u0008\u000b\u000c\u000e-\u001f\ufffe\uffff]');

  static XmlElement _element(String name, String text,
          [Map<String, String> attributes = const <String, String>{}]) =>
      XmlElement.tag(
        name,
        attributes: <XmlAttribute>[
          for (final a in attributes.entries)
            XmlAttribute(XmlName(a.key), a.value),
        ],
        children: <XmlNode>[
          if (text.isNotEmpty) XmlText(text.replaceAll(_illegal, '')),
        ],
      );
}

/// Stores each different file once.
class _BinaryPool {
  final List<Uint8List> all = <Uint8List>[];
  final Map<String, int> _index = <String, int>{};

  int add(Uint8List bytes) =>
      _index.putIfAbsent('${sha256.convert(bytes)}', () {
        all.add(bytes);
        return all.length - 1;
      });
}
