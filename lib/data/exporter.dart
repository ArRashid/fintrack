import 'dart:convert';

import 'package:archive/archive.dart';

import '../models/transaction.dart';

/// Exports transactions in exactly the format [TransactionsImporter]
/// reads: the workbook's `Transactions` sheet, header first.
/// Date/Amount cells are written as plain values (ISO date, decimal
/// amount) so the round-trip is exact.
abstract class TransactionsExporter {
  static const header = [
    'Date',
    'Amount',
    'Note',
    'FromAccount',
    'ToAccount',
    'Category',
    'SubCategory',
    'SpentFor',
    'TransactionType',
    'PaymentMode',
    'NeedOrWant',
    'IsRecurring',
    '_UniqueIdentifier',
    'Email Address',
    'Timestamp',
  ];

  static List<String> row(Transaction t) => [
        _isoDate(t.date),
        _amountText(t.amountCents),
        t.note,
        t.fromAccount,
        t.toAccount,
        t.category,
        t.subCategory,
        t.spentFor,
        t.type.label,
        t.paymentMode,
        t.needOrWant.label,
        t.isRecurring ? 'Yes' : 'No',
        t.id,
        '',
        _isoDate(t.date),
      ];

  static String toCsv(List<Transaction> transactions) {
    final buffer = StringBuffer();
    _writeCsvRow(buffer, header);
    for (final t in transactions) {
      _writeCsvRow(buffer, row(t));
    }
    return buffer.toString();
  }

  static List<int> toXlsx(List<Transaction> transactions) {
    final strings = <String>[];
    final indexOf = <String, int>{};
    int stringIndex(String value) {
      final existing = indexOf[value];
      if (existing != null) return existing;
      indexOf[value] = strings.length;
      strings.add(value);
      return strings.length - 1;
    }

    final cells = <String>[];
    final headerRow = StringBuffer('<row r="1">');
    for (var c = 0; c < header.length; c++) {
      headerRow.write(
        '<c r="${_columnName(c)}1" t="s"><v>${stringIndex(header[c])}</v></c>',
      );
    }
    headerRow.write('</row>');
    cells.add(headerRow.toString());

    var r = 2;
    for (final t in transactions) {
      final values = row(t);
      final buffer = StringBuffer('<row r="$r">');
      for (var c = 0; c < values.length; c++) {
        final ref = '${_columnName(c)}$r';
        if (c == 0) {
          buffer.write('<c r="$ref"><v>${_excelSerial(t.date)}</v></c>');
        } else if (c == 1) {
          buffer.write('<c r="$ref"><v>${_amountText(t.amountCents)}</v></c>');
        } else {
          buffer.write(
            '<c r="$ref" t="s"><v>${stringIndex(values[c])}</v></c>',
          );
        }
      }
      buffer.write('</row>');
      cells.add(buffer.toString());
      r++;
    }

    final archive = Archive();
    archive.addFile(
      ArchiveFile('xl/workbook.xml', 0, utf8.encode(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets><sheet name="Transactions" sheetId="1" r:id="rId1"/></sheets>'
        '</workbook>',
      )),
    );
    archive.addFile(
      ArchiveFile('xl/_rels/workbook.xml.rels', 0, utf8.encode(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" '
        'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" '
        'Target="worksheets/sheet1.xml"/>'
        '</Relationships>',
      )),
    );
    archive.addFile(
      ArchiveFile('xl/sharedStrings.xml', 0, utf8.encode(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'count="${strings.length}" uniqueCount="${strings.length}">'
        '${strings.map((s) => '<si><t xml:space="preserve">${_xmlEscape(s)}</t></si>').join()}'
        '</sst>',
      )),
    );
    archive.addFile(
      ArchiveFile('xl/worksheets/sheet1.xml', 0, utf8.encode(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<sheetData>${cells.join()}</sheetData></worksheet>',
      )),
    );
    return ZipEncoder().encode(archive) ?? <int>[];
  }

  static String _isoDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  /// Excel serial (1900 epoch, leap-year bug): day 0 = 1899-12-30.
  static int _excelSerial(DateTime d) =>
      d.difference(DateTime(1899, 12, 30)).inDays;

  static String _amountText(int cents) {
    final rupees = cents ~/ 100;
    final paise = (cents % 100).abs();
    return paise == 0 ? '$rupees' : '$rupees.${paise.toString().padLeft(2, '0')}';
  }

  static String _columnName(int index) {
    var name = '';
    var i = index + 1;
    while (i > 0) {
      final rem = (i - 1) % 26;
      name = String.fromCharCode(65 + rem) + name;
      i = (i - 1) ~/ 26;
    }
    return name;
  }

  static void _writeCsvRow(StringBuffer buffer, List<String> fields) {
    for (var i = 0; i < fields.length; i++) {
      if (i > 0) buffer.write(',');
      buffer.write(_csvField(fields[i]));
    }
    buffer.write('\n');
  }

  static String _csvField(String value) {
    if (value.contains('"') || value.contains(',') || value.contains('\n')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }

  static String _xmlEscape(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');
}
