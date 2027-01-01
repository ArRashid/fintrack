import 'dart:convert';

import 'package:archive/archive.dart';

import '../models/transaction.dart';
import 'catalog.dart';

class ImportException implements Exception {
  ImportException(this.message);
  final String message;
  @override
  String toString() => 'ImportException: $message';
}

/// Result of parsing one file. Bad rows are skipped and reported,
/// never half-written.
class ImportOutcome {
  const ImportOutcome({
    required this.transactions,
    required this.skipped,
    required this.warnings,
  });
  final List<Transaction> transactions;
  final int skipped;
  final List<String> warnings;
}

/// Imports the workbook's `Transactions` sheet from `.csv` or `.xlsx`.
/// Header names are matched case-insensitively; amounts are always
/// positive with direction From → To, as in the workbook.
abstract class TransactionsImporter {
  static ImportOutcome parseCsv(String text) =>
      _fromRows(_parseCsvRows(text));

  static ImportOutcome parseXlsx(List<int> bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final sharedStrings = _readSharedStrings(archive);
    final sheets = _workbookSheets(archive);
    for (final sheet in sheets) {
      final rows = _readSheet(archive, sheet.target, sharedStrings);
      if (rows.isEmpty) continue;
      final outcome = _fromRows(rows, requireHeader: true);
      if (outcome.transactions.isNotEmpty || outcome.skipped > 0) {
        // First sheet that actually looks like Transactions wins.
        if (_isTransactionsHeader(rows.first)) return outcome;
      }
    }
    throw ImportException(
      'No sheet with the Transactions header (Date, Amount, FromAccount, '
      'ToAccount) was found.',
    );
  }

  static bool _isTransactionsHeader(List<String> header) {
    final keys = header.map(_normalizeHeader).toSet();
    return keys.contains('date') &&
        keys.contains('amount') &&
        keys.contains('fromaccount');
  }

  static String _normalizeHeader(String value) =>
      value.trim().toLowerCase().replaceAll(' ', '');

  static ImportOutcome _fromRows(
    List<List<String>> rows, {
    bool requireHeader = false,
  }) {
    if (rows.isEmpty) {
      throw ImportException('The file has no rows.');
    }
    final header = rows.first.map(_normalizeHeader).toList();
    if (requireHeader && !_isTransactionsHeader(header)) {
      return const ImportOutcome(transactions: [], skipped: 0, warnings: []);
    }
    final index = <String, int>{
      for (var i = 0; i < header.length; i++) header[i]: i,
    };
    String cell(List<String> row, String name) {
      final i = index[name];
      if (i == null || i >= row.length) return '';
      return row[i].trim();
    }

    final transactions = <Transaction>[];
    final warnings = <String>[];
    var skipped = 0;
    for (var r = 1; r < rows.length; r++) {
      final row = rows[r];
      if (row.every((c) => c.trim().isEmpty)) continue;
      final date = _parseDate(cell(row, 'date'));
      final amount = _parseAmount(cell(row, 'amount'));
      if (date == null || amount == null || amount <= 0) {
        skipped++;
        warnings.add('Skipped row ${r + 1}: bad date or amount.');
        continue;
      }
      final id = cell(row, '_uniqueidentifier');
      transactions.add(
        Transaction(
          id: id.isNotEmpty
              ? id
              : 'imp-${date.toIso8601String()}-$amount-$r',
          date: date,
          amountCents: amount,
          note: cell(row, 'note'),
          fromAccount: cell(row, 'fromaccount'),
          toAccount: cell(row, 'toaccount'),
          category: FinanceCatalog.cleanCategory(cell(row, 'category')),
          subCategory: cell(row, 'subcategory'),
          spentFor: cell(row, 'spentfor'),
          type: TxType.fromLabel(cell(row, 'transactiontype')),
          paymentMode: cell(row, 'paymentmode'),
          needOrWant: NeedWant.fromLabel(cell(row, 'needorwant')),
          isRecurring: _parseRecurring(cell(row, 'isrecurring')),
        ),
      );
    }
    if (transactions.isEmpty) {
      throw ImportException(
        'No usable transaction rows found (${warnings.join(' ')}).',
      );
    }
    return ImportOutcome(
      transactions: transactions,
      skipped: skipped,
      warnings: warnings,
    );
  }

  static DateTime? _parseDate(String raw) {
    if (raw.isEmpty) return null;
    final parsed = DateTime.tryParse(raw);
    if (parsed != null) return DateTime(parsed.year, parsed.month, parsed.day);
    final parts = raw.split(RegExp(r'[/.-]'));
    if (parts.length == 3) {
      final numbers = parts.map(int.tryParse).toList();
      if (numbers.every((n) => n != null)) {
        // yyyy-M-d (workbook) or d/M/yyyy.
        if (numbers[0]! > 1000) {
          return DateTime(numbers[0]!, numbers[1]!, numbers[2]!);
        }
        return DateTime(numbers[2]!, numbers[1]!, numbers[0]!);
      }
    }
    // Excel serial date (1900 epoch with the leap-year bug).
    final serial = double.tryParse(raw);
    if (serial != null && serial >= 20000 && serial <= 60000) {
      return DateTime(1899, 12, 30).add(Duration(days: serial.floor()));
    }
    return null;
  }

  static int? _parseAmount(String raw) {
    if (raw.isEmpty) return null;
    final value = double.tryParse(raw.replaceAll('₹', '').replaceAll(',', ''));
    if (value == null) return null;
    return (value * 100).round();
  }

  static bool _parseRecurring(String raw) {
    switch (raw.toLowerCase()) {
      case 'yes':
      case 'true':
      case '1':
        return true;
      default:
        return false;
    }
  }

  // ---------- CSV ----------
  static List<List<String>> _parseCsvRows(String text) {
    final rows = <List<String>>[];
    var row = <String>[];
    var field = '';
    var inQuotes = false;
    for (var i = 0; i < text.length; i++) {
      final ch = text[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            field += '"';
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          field += ch;
        }
      } else if (ch == '"') {
        inQuotes = true;
      } else if (ch == ',') {
        row.add(field);
        field = '';
      } else if (ch == '\r') {
        // ignore; \n ends the row
      } else if (ch == '\n') {
        row.add(field);
        field = '';
        rows.add(row);
        row = <String>[];
      } else {
        field += ch;
      }
    }
    if (field.isNotEmpty || row.isNotEmpty) {
      row.add(field);
      rows.add(row);
    }
    return rows.where((r) => r.any((c) => c.trim().isNotEmpty)).toList();
  }

  // ---------- XLSX ----------
  static String _decodeXml(ArchiveFile file) => utf8.decode(file.content);

  static String _unescapeXml(String value) {
    var result = value
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&amp;', '&');
    result = result.replaceAllMapped(
      RegExp(r'&#(\d+);'),
      (m) => String.fromCharCode(int.parse(m.group(1)!)),
    );
    return result;
  }

  static List<String> _readSharedStrings(Archive archive) {
    final file = archive.findFile('xl/sharedStrings.xml');
    if (file == null) return const [];
    final xml = _decodeXml(file);
    final strings = <String>[];
    for (final match in RegExp(r'<si>(.*?)</si>', dotAll: true).allMatches(xml)) {
      final body = match.group(1)!;
      final texts = RegExp(r'<t[^>]*>(.*?)</t>', dotAll: true)
          .allMatches(body)
          .map((m) => _unescapeXml(m.group(1)!))
          .toList();
      strings.add(texts.join());
    }
    return strings;
  }

  static List<({String name, String target})> _workbookSheets(Archive archive) {
    final workbookFile = archive.findFile('xl/workbook.xml');
    final relsFile = archive.findFile('xl/_rels/workbook.xml.rels');
    if (workbookFile == null || relsFile == null) {
      throw ImportException('Not an .xlsx file: no workbook.xml.');
    }
    final rels = <String, String>{};
    for (final m in RegExp(
      r'<Relationship[^>]*Id="([^"]+)"[^>]*Target="([^"]+)"',
    ).allMatches(_decodeXml(relsFile))) {
      rels[m.group(1)!] = m.group(2)!;
    }
    final sheets = <({String name, String target})>[];
    for (final m in RegExp(
      r'<sheet[^>]*name="([^"]+)"[^>]*r:id="([^"]+)"',
    ).allMatches(_decodeXml(workbookFile))) {
      final target = rels[m.group(2)!];
      if (target != null) {
        sheets.add(
          (
            name: _unescapeXml(m.group(1)!),
            target: _normalizePart(target),
          ),
        );
      }
    }
    return sheets;
  }

  static String _normalizePart(String target) {
    var t = target.replaceAll('\\', '/');
    if (t.startsWith('/')) t = t.substring(1);
    if (!t.startsWith('xl/')) t = 'xl/$t';
    return t;
  }

  static List<List<String>> _readSheet(
    Archive archive,
    String target,
    List<String> sharedStrings,
  ) {
    final file = archive.findFile(target);
    if (file == null) return const [];
    final xml = _decodeXml(file);
    final rows = <List<String>>[];
    for (final rowMatch in RegExp(r'<row[^>]*>(.*?)</row>', dotAll: true)
        .allMatches(xml)) {
      final cells = <int, String>{};
      for (final cellMatch in RegExp(r'<c([^>]*)>(.*?)</c>', dotAll: true)
          .allMatches(rowMatch.group(1)!)) {
        final attrText = cellMatch.group(1) ?? '';
        final ref = RegExp(r'r="([A-Z]+)\d+"')
            .firstMatch(attrText)
            ?.group(1);
        if (ref == null) continue;
        final type = RegExp(r't="([^"]+)"').firstMatch(attrText)?.group(1);
        final body = cellMatch.group(2)!;
        final valueText = RegExp(r'<v>(.*?)</v>', dotAll: true)
            .firstMatch(body)
            ?.group(1);
        String value;
        if (type == 's' && valueText != null) {
          final index = int.tryParse(valueText);
          value = index == null || index >= sharedStrings.length
              ? ''
              : sharedStrings[index];
        } else if (type == 'inlineStr') {
          final raw = RegExp(r'<t[^>]*>(.*?)</t>', dotAll: true)
              .firstMatch(body)
              ?.group(1);
          value = raw == null ? '' : _unescapeXml(raw);
        } else {
          value = valueText == null ? '' : _unescapeXml(valueText);
        }
        cells[_columnIndex(ref)] = value;
      }
      if (cells.isEmpty) continue;
      final length = cells.keys.reduce((a, b) => a > b ? a : b) + 1;
      rows.add([
        for (var i = 0; i < length; i++) cells[i] ?? '',
      ]);
    }
    return rows;
  }

  static int _columnIndex(String letters) {
    var index = 0;
    for (final unit in letters.codeUnits) {
      index = index * 26 + (unit - 64);
    }
    return index - 1;
  }
}

