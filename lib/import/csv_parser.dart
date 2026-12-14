import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import '../core/security/secret_bytes.dart';

/// A single parsed row from a CSV file along with its 1-based line number.
class CsvParsedRow {
  const CsvParsedRow({
    required this.lineNumber,
    required this.fields,
    this.malformedReason,
  });

  final int lineNumber;
  final List<String> fields;
  final String? malformedReason;

  bool get isMalformed => malformedReason != null;
  bool get isEmpty =>
      fields.isEmpty || fields.every((cell) => cell.trim().isEmpty);
}

/// Complete result of parsing a CSV document.
class CsvParseResult {
  const CsvParseResult({
    required this.headers,
    required this.rows,
    required this.hasBom,
    required this.malformedRowCount,
  });

  final List<String> headers;
  final List<CsvParsedRow> rows;
  final bool hasBom;
  final int malformedRowCount;
}

/// Pure-Dart RFC 4180 CSV parser designed for password-manager exports.
///
/// Handles:
///  * UTF-8 and UTF-8 with BOM (`0xEF 0xBB 0xBF` / `\uFEFF`).
///  * Quoted fields containing commas, quotes (`""`), and embedded newlines
///    (multiline notes).
///  * `\r\n`, `\n`, and `\r` line endings.
///  * Explicit reporting of malformed quoting rather than silent truncation.
///  * Off-UI-thread parsing via [Isolate.run] for large CSV files.
class CsvParser {
  const CsvParser._();

  static const int _largeBytesThreshold = 128 * 1024; // 128 KiB

  /// Decodes UTF-8 bytes (stripping any BOM) and wipes [rawBytes] immediately
  /// once decoded so raw file bytes do not linger in memory.
  static Future<CsvParseResult> parseBytesAsync(Uint8List rawBytes) async {
    final hasBom = rawBytes.length >= 3 &&
        rawBytes[0] == 0xEF &&
        rawBytes[1] == 0xBB &&
        rawBytes[2] == 0xBF;
    final slice = hasBom ? rawBytes.sublist(3) : Uint8List.fromList(rawBytes);
    try {
      if (slice.length >= _largeBytesThreshold) {
        return await Isolate.run<CsvParseResult>(() {
          try {
            final text = utf8.decode(slice, allowMalformed: false);
            return parseString(text, hadBom: hasBom);
          } finally {
            wipeBytes(slice);
          }
        });
      }
      final text = utf8.decode(slice, allowMalformed: false);
      return parseString(text, hadBom: hasBom);
    } on FormatException {
      throw const FormatException(
        'The file is not valid UTF-8 text. Re-export it as a UTF-8 CSV file.',
      );
    } finally {
      wipeBytes(slice);
    }
  }

  /// Synchronous RFC 4180 CSV parser over a decoded string.
  static CsvParseResult parseString(String input, {bool hadBom = false}) {
    var text = input;
    var hasBom = hadBom;
    if (text.startsWith('\uFEFF')) {
      hasBom = true;
      text = text.substring(1);
    }

    final parsedRows = <CsvParsedRow>[];
    final currentFields = <String>[];
    final cell = StringBuffer();

    var inQuotes = false;
    var atFieldStart = true;
    var justClosedQuote = false;
    var rowStartLine = 1;
    var lineNumber = 1;
    String? rowMalformedReason;

    void finishField() {
      currentFields.add(cell.toString());
      cell.clear();
      atFieldStart = true;
      justClosedQuote = false;
    }

    void finishRow() {
      finishField();
      final row = CsvParsedRow(
        lineNumber: rowStartLine,
        fields: List<String>.unmodifiable(currentFields),
        malformedReason: rowMalformedReason,
      );
      if (!row.isEmpty || row.isMalformed) {
        parsedRows.add(row);
      }
      currentFields.clear();
      rowMalformedReason = null;
      rowStartLine = lineNumber;
    }

    final length = text.length;
    var i = 0;
    while (i < length) {
      final ch = text.codeUnitAt(i);

      if (inQuotes) {
        if (ch == 0x22) {
          // Double quote `"` inside a quoted field: either escaped `""` or end.
          if (i + 1 < length && text.codeUnitAt(i + 1) == 0x22) {
            cell.writeCharCode(0x22);
            i += 2;
            continue;
          }
          inQuotes = false;
          justClosedQuote = true;
          i++;
          continue;
        }
        if (ch == 0x0D) {
          // Normalize CRLF inside multiline field to LF.
          cell.writeCharCode(0x0A);
          lineNumber++;
          if (i + 1 < length && text.codeUnitAt(i + 1) == 0x0A) {
            i += 2;
          } else {
            i++;
          }
          continue;
        }
        if (ch == 0x0A) {
          cell.writeCharCode(0x0A);
          lineNumber++;
          i++;
          continue;
        }
        cell.writeCharCode(ch);
        i++;
        continue;
      }

      // Not inside quotes
      if (ch == 0x22) {
        if (atFieldStart) {
          inQuotes = true;
          atFieldStart = false;
          i++;
          continue;
        }
        // Unexpected quote in the middle of an unquoted field or after a closed quote.
        rowMalformedReason ??= 'Unexpected quotation mark on line $lineNumber.';
        cell.writeCharCode(ch);
        justClosedQuote = false;
        i++;
        continue;
      }

      if (ch == 0x2C) {
        // Comma `,`
        finishField();
        i++;
        continue;
      }

      if (ch == 0x0D || ch == 0x0A) {
        if (ch == 0x0D && i + 1 < length && text.codeUnitAt(i + 1) == 0x0A) {
          i += 2;
        } else {
          i++;
        }
        lineNumber++;
        finishRow();
        continue;
      }

      if (justClosedQuote) {
        // Only trailing horizontal spaces are tolerated quietly; non-space
        // characters after a closing quote signal malformed CSV.
        if (ch != 0x20 && ch != 0x09) {
          rowMalformedReason ??=
              'Unexpected character after closing quote on line $lineNumber.';
        }
        cell.writeCharCode(ch);
        i++;
        continue;
      }

      atFieldStart = false;
      cell.writeCharCode(ch);
      i++;
    }

    if (inQuotes) {
      rowMalformedReason ??=
          'Unterminated quoted field starting on line $rowStartLine.';
    }

    // Flush final row if there is trailing data or an error.
    if (cell.isNotEmpty ||
        currentFields.isNotEmpty ||
        rowMalformedReason != null) {
      finishRow();
    }

    if (parsedRows.isEmpty) {
      return CsvParseResult(
        headers: const <String>[],
        rows: const <CsvParsedRow>[],
        hasBom: hasBom,
        malformedRowCount: 0,
      );
    }

    final headerRow = parsedRows.first;
    final dataRows =
        parsedRows.length > 1 ? parsedRows.sublist(1) : const <CsvParsedRow>[];
    final malformedCount = dataRows.where((r) => r.isMalformed).length +
        (headerRow.isMalformed ? 1 : 0);

    return CsvParseResult(
      headers: headerRow.fields.map((h) => h.trim()).toList(growable: false),
      rows: dataRows,
      hasBom: hasBom,
      malformedRowCount: malformedCount,
    );
  }
}
