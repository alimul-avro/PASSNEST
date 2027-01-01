import 'package:flutter/foundation.dart';
import 'package:xml/xml.dart';

import '../core/platform/system_bridge.dart';
import '../domain/models/record_type.dart';
import '../domain/models/vault_record.dart';
import '../domain/otp/otp_setup.dart';
import '../kdbx/entry_strings.dart';
import '../kdbx/field_references.dart';
import 'vault_session.dart';

/// Types user names and passwords into the window of another program.
///
/// Nothing is typed without a choice by the person, because the title of a
/// window is not proof of what it is.
class AutoTypeService extends ChangeNotifier {
  AutoTypeService({
    required VaultSession session,
    required Future<void> Function() focusWindow,
  })  : _session = session,
        _focusWindow = focusWindow;

  final VaultSession _session;
  final Future<void> Function() _focusWindow;
  OtherWindow? _pending;

  /// The window that waits for a choice. It waits through an unlock too.
  OtherWindow? get pending => _pending;

  void request(OtherWindow window) {
    _pending = window;
    _focusWindow();
    notifyListeners();
  }

  void cancel() => _pending = null;

  Future<bool> type(OtherWindow window, VaultRecord record) {
    _pending = null;
    final records = _session.requireDocument().records;
    return SystemBridge.instance.type(window.handle,
        AutoTypeSequence.of(record, window).steps(record, records));
  }

  /// The items that fit the title of [window], the best ones first.
  List<VaultRecord> matches(OtherWindow window) => <VaultRecord>[
        for (final record in _session.requireDocument().records)
          if (AutoTypeSequence.fits(record, window.title)) record,
      ];
}

/// A KeePass auto-type sequence, such as `{USERNAME}{TAB}{PASSWORD}{ENTER}`.
class AutoTypeSequence {
  const AutoTypeSequence(this.text);

  final String text;

  static const String standard = '{USERNAME}{TAB}{PASSWORD}{ENTER}';

  static const Map<String, int> _keys = <String, int>{
    'TAB': 0x09, 'ENTER': 0x0d, 'SPACE': 0x20, 'ESC': 0x1b, //
    'BACKSPACE': 0x08, 'BS': 0x08, 'BKSP': 0x08,
    'DELETE': 0x2e, 'DEL': 0x2e, 'INSERT': 0x2d, 'INS': 0x2d,
    'UP': 0x26, 'DOWN': 0x28, 'LEFT': 0x25, 'RIGHT': 0x27,
    'HOME': 0x24, 'END': 0x23, 'PGUP': 0x21, 'PGDN': 0x22,
    'F1': 0x70, 'F2': 0x71, 'F3': 0x72, 'F4': 0x73, 'F5': 0x74, 'F6': 0x75,
    'F7': 0x76, 'F8': 0x77, 'F9': 0x78, 'F10': 0x79, 'F11': 0x7a, 'F12': 0x7b,
  };

  static XmlElement? _settings(VaultRecord record) {
    final extra = record.extra;
    if (extra == null || !extra.contains('<AutoType>')) {
      return null;
    }
    try {
      return XmlDocument.parse(extra).rootElement.getElement('AutoType');
    } on XmlException {
      return null;
    }
  }

  static bool _isOff(XmlElement? settings) =>
      settings?.getElement('Enabled')?.innerText.toLowerCase() == 'false';

  static Iterable<({String window, String sequence})> _associations(
          XmlElement? settings) =>
      (settings?.findElements('Association') ?? const <XmlElement>[])
          .map((a) => (
                window: a.getElement('Window')?.innerText ?? '',
                sequence: a.getElement('KeystrokeSequence')?.innerText ?? '',
              ));

  /// KeePass allows * as a wildcard, and //...// for a regular expression.
  static bool _windowFits(String pattern, String title) {
    if (pattern.isEmpty) {
      return false;
    }
    try {
      if (pattern.length > 4 &&
          pattern.startsWith('//') &&
          pattern.endsWith('//')) {
        return RegExp(pattern.substring(2, pattern.length - 2),
                caseSensitive: false)
            .hasMatch(title);
      }
      return RegExp('^${pattern.split('*').map(RegExp.escape).join('.*')}\$',
              caseSensitive: false)
          .hasMatch(title);
    } on FormatException {
      return false;
    }
  }

  static bool fits(VaultRecord record, String title) {
    if (record.type != RecordType.login || title.isEmpty) {
      return false;
    }
    final settings = _settings(record);
    if (_isOff(settings)) {
      return false;
    }
    if (_associations(settings).any((a) => _windowFits(a.window, title))) {
      return true;
    }
    final lower = title.toLowerCase();
    final name = record.title.trim().toLowerCase();
    if (name.length > 1 && lower.contains(name)) {
      return true;
    }
    final site = record.valueOf('website').trim();
    final host = Uri.tryParse(site.contains('://') ? site : 'https://$site')
            ?.host
            .replaceFirst(RegExp(r'^www\.'), '')
            .toLowerCase() ??
        '';
    return host.length > 3 && lower.contains(host);
  }

  factory AutoTypeSequence.of(VaultRecord record, OtherWindow window) {
    final settings = _settings(record);
    for (final a in _associations(settings)) {
      if (a.sequence.isNotEmpty && _windowFits(a.window, window.title)) {
        return AutoTypeSequence(a.sequence);
      }
    }
    final own = settings?.getElement('DefaultSequence')?.innerText.trim() ?? '';
    if (own.isNotEmpty) {
      return AutoTypeSequence(own);
    }
    return AutoTypeSequence(
        record.valueOf('username').isEmpty ? '{PASSWORD}{ENTER}' : standard);
  }

  List<TypeStep> steps(VaultRecord record, Iterable<VaultRecord> records) {
    final out = <TypeStep>[];
    var modifiers = 0;
    var between = 0;
    void write(String value) {
      if (value.isEmpty) {
        return;
      }
      // Line ends and tabs only work as keys.
      for (final part in value.replaceAll('\r\n', '\n').splitMapJoinParts()) {
        out.add(switch (part) {
          '\n' => (text: '', key: 0x0d, modifiers: 0, pause: between),
          '\t' => (text: '', key: 0x09, modifiers: 0, pause: between),
          _ => (text: part, key: 0, modifiers: 0, pause: between),
        });
      }
    }

    void press(int key, [int held = 0]) {
      out.add((text: '', key: key, modifiers: held, pause: between));
      modifiers = 0;
    }

    String value(String name) =>
        FieldReferences.resolve(FieldReferences.valueOf(record, name), records);

    for (var i = 0; i < text.length; i++) {
      final char = text[i];
      if (char == '+' || char == '^' || char == '%') {
        modifiers |= char == '+'
            ? 1
            : char == '^'
                ? 2
                : 4;
        continue;
      }
      if (char == '~') {
        press(0x0d, modifiers);
        continue;
      }
      if (char != '{') {
        final letter = char.toUpperCase().codeUnitAt(0);
        final isKey = letter >= 0x30 && letter <= 0x39 ||
            letter >= 0x41 && letter <= 0x5a;
        if (modifiers != 0 && isKey) {
          press(letter, modifiers);
        } else {
          write(char);
          modifiers = 0;
        }
        continue;
      }
      // "{}}" is a closing brace.
      final end = text.indexOf('}', i + 2);
      if (end < 0) {
        write(text.substring(i));
        break;
      }
      final inner = text.substring(i + 1, end);
      i = end;
      final upper = inner.toUpperCase();
      final words = upper.split(RegExp('[ =]'));
      final count = words.length == 2 ? int.tryParse(words[1]) : null;
      switch (upper) {
        case 'USERNAME':
          write(value(EntryStrings.userName));
        case 'PASSWORD':
          write(value(EntryStrings.password));
        case 'URL':
          write(value(EntryStrings.url));
        case 'TITLE':
          write(value(EntryStrings.title));
        case 'NOTES':
          write(value(EntryStrings.notes));
        case 'TOTP':
          write(OtpSetup.of(record)?.codeAt(DateTime.now()) ?? '');
        case 'CLEARFIELD':
          press(0x24);
          press(0x23, 1);
          press(0x2e);
        case '+' || '^' || '%' || '~' || '(' || ')' || '[' || ']' || '{' || '}':
          write(inner);
        default:
          if (upper.startsWith('S:')) {
            write(value(inner.substring(2)));
          } else if (words.first == 'DELAY' && count != null) {
            final pause = count.clamp(0, 10000);
            if (upper.contains('=')) {
              between = pause;
            } else {
              out.add((text: '', key: 0, modifiers: 0, pause: pause));
            }
          } else if (_keys.containsKey(words.first)) {
            final times = (count ?? 1).clamp(1, 50);
            final held = modifiers;
            for (var n = 0; n < times; n++) {
              press(_keys[words.first]!, held);
            }
          } else if (FieldReferences.isIn('{$inner}')) {
            write(FieldReferences.resolve('{$inner}', records));
          }
      }
      modifiers = 0;
    }
    return out;
  }
}

extension on String {
  /// The text in pieces, with every line end and tab as a piece of its own.
  List<String> splitMapJoinParts() {
    final parts = <String>[];
    splitMapJoin(RegExp(r'[\n\t]'), onMatch: (m) {
      parts.add(m[0]!);
      return '';
    }, onNonMatch: (s) {
      if (s.isNotEmpty) {
        parts.add(s);
      }
      return '';
    });
    return parts;
  }
}
