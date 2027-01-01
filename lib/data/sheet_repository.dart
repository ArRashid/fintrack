import 'dart:convert';
import 'dart:io';

import 'package:googleapis_auth/auth_io.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../models/transaction.dart';
import 'catalog.dart';
import 'dummy_data.dart';

/// Data source for transactions and budgets.
abstract class FinanceRepository {
  /// Checks the backend and creates what is missing (spreadsheet, tabs,
  /// headers only — never data rows). Returns the spreadsheet ID in use.
  Future<String> ensureSheet();
  Future<({List<Transaction> transactions, List<Budget> budgets})> fetchAll();
  Future<void> appendTransaction(Transaction transaction);
  Future<void> importTransactions(List<Transaction> rows);
  /// Replaces the row with the same [_UniqueIdentifier] in place.
  Future<void> updateTransaction(Transaction transaction);
  /// Removes the row with the given [_UniqueIdentifier].
  Future<void> deleteTransaction(String id);
  /// Replaces all budgets (the Budgets tab is small; rewrite it whole).
  Future<void> setBudgets(List<Budget> budgets);
  /// Explicit user action: writes the sample rows. Never called implicitly.
  Future<void> loadSampleData();
}

/// Local-only store, initially empty. Data arrives by import, sample
/// load, or manual entry — nothing is pre-filled.
class LocalRepository extends FinanceRepository {
  List<Transaction> _transactions = [];
  List<Budget> _budgets = [];
  bool _loaded = false;

  /// Local data survives restart: persisted as JSON in the app's
  /// documents directory, loaded lazily on first fetch.
  Future<File> get _file async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/local_data.json');
  }

  Future<void> _loadOnce() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final file = await _file;
      if (!await file.exists()) return;
      final data = jsonDecode(await file.readAsString());
      _transactions = (data['transactions'] as List<dynamic>?)
              ?.map((row) => transactionFromRow(row as Map<String, dynamic>))
              .toList()
          ?? [];
      _budgets = (data['budgets'] as List<dynamic>?)
              ?.map((row) => Budget(
                    category: (row as Map<String, dynamic>)['category']
                        .toString(),
                    limitCents: (row['limit_cents'] as num).toInt(),
                  ))
              .toList()
          ?? [];
    } catch (_) {
      // Corrupt local file: start clean rather than crash.
    }
  }

  Future<void> _save() async {
    final file = await _file;
    await file.writeAsString(jsonEncode({
      'transactions': _transactions.map(transactionToRow).toList(),
      'budgets': _budgets
          .map((b) => {'category': b.category, 'limit_cents': b.limitCents})
          .toList(),
    }));
  }

  @override
  Future<String> ensureSheet() async => 'local';

  @override
  Future<({List<Transaction> transactions, List<Budget> budgets})> fetchAll() async {
    await _loadOnce();
    return (transactions: _transactions, budgets: _budgets);
  }

  @override
  Future<void> appendTransaction(Transaction transaction) async {
    await _loadOnce();
    _transactions = [..._transactions, transaction];
    await _save();
  }

  @override
  Future<void> updateTransaction(Transaction transaction) async {
    await _loadOnce();
    _transactions = _transactions
        .map((t) => t.id == transaction.id ? transaction : t)
        .toList();
    await _save();
  }

  @override
  Future<void> deleteTransaction(String id) async {
    await _loadOnce();
    _transactions = _transactions.where((t) => t.id != id).toList();
    await _save();
  }

  @override
  Future<void> setBudgets(List<Budget> budgets) async {
    await _loadOnce();
    _budgets = budgets;
    await _save();
  }

  @override
  Future<void> importTransactions(List<Transaction> rows) async {
    await _loadOnce();
    final existing = _transactions.map((t) => t.id).toSet();
    _transactions = [
      ..._transactions,
      ...rows.where((t) => !existing.contains(t.id)),
    ];
    await _save();
  }

  @override
  Future<void> loadSampleData() async {
    await _loadOnce();
    await importTransactions(DummyData.transactions);
    _budgets = DummyData.budgets;
    await _save();
  }
}

/// Google Sheets as the database, via the Sheets v4 REST API with a
/// service-account JWT (googleapis_auth). Tabs: `Transactions` (workbook
/// shape: Date, Amount, Note, FromAccount, ToAccount, ...) and `Budgets`.
/// [ensureSheet] creates the spreadsheet / tabs / headers and leaves
/// blank tabs blank.
class GoogleSheetsRepository extends FinanceRepository {
  GoogleSheetsRepository({
    required this.spreadsheetId,
    required this.credentialsJson,
    this._client,
  });

  /// Mutated by [ensureSheet] when it creates a new spreadsheet.
  String spreadsheetId;
  final String credentialsJson;
  final http.Client? _client;

  static const _base = 'https://sheets.googleapis.com/v4/spreadsheets';
  static const transactionsHeader = [
    'Date', 'Amount', 'Note', 'FromAccount', 'ToAccount', 'Category',
    'SubCategory', 'SpentFor', 'TransactionType', 'PaymentMode',
    'NeedOrWant', 'IsRecurring', '_UniqueIdentifier',
  ];
  static const budgetsHeader = ['category', 'limit_cents'];

  Future<http.Client> get _authClient async {
    if (_client != null) return _client;
    return clientViaServiceAccount(
      ServiceAccountCredentials.fromJson(credentialsJson),
      const ['https://www.googleapis.com/auth/spreadsheets'],
    );
  }

  Future<dynamic> _request(
    String method,
    Uri uri, {
    Map<String, dynamic>? body,
  }) async {
    final client = await _authClient;
    final request = http.Request(method, uri);
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final response = await client.send(request);
    final text = await response.stream.bytesToString();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw SheetException(
        '$method $uri failed: ${response.statusCode} $text',
      );
    }
    return jsonDecode(text);
  }

  Future<dynamic> _getMetadata() =>
      _request('GET', Uri.parse('$_base/$spreadsheetId'));

  /// Creates the spreadsheet (on 404), tabs and headers when missing.
  /// Writes no data rows: a new sheet stays blank.
  @override
  Future<String> ensureSheet() async {
    try {
      await _getMetadata();
    } on SheetException catch (error) {
      if (!error.message.contains('404')) {
        throw SheetException(
          'Cannot read spreadsheet $spreadsheetId (${error.message}). '
          'Share it with the service account or check the JSON.',
        );
      }
      final created = await _request('POST', Uri.parse(_base), body: {
        'properties': {'title': 'FinTrack'},
      }) as Map<String, dynamic>;
      spreadsheetId = created['spreadsheetId'] as String;
    }

    final metadata = await _getMetadata() as Map<String, dynamic>;
    final titles = (metadata['sheets'] as List<dynamic>?)
            ?.whereType<Map<String, dynamic>>()
            .map((sheet) => (sheet['properties'] as Map?)?['title'] as String?)
            .whereType<String>()
            .toSet()
        ?? <String>{};
    final missing = ['Transactions', 'Budgets']
        .where((title) => !titles.contains(title))
        .toList();
    if (missing.isNotEmpty) {
      await _request(
        'POST',
        Uri.parse('$_base/$spreadsheetId:batchUpdate'),
        body: {
          'requests': [
            for (final title in missing)
              {
                'addSheet': {'properties': {'title': title}},
              },
          ],
        },
      );
    }

    await _ensureTab('Transactions', transactionsHeader);
    await _ensureTab('Budgets', budgetsHeader);
    return spreadsheetId;
  }

  Future<void> _ensureTab(String title, List<String> header) async {
    final values = await _readValues(
      '$title!A:${_columnLetter(header.length)}',
    );
    final first = values.isEmpty ? null : values.first;
    final needsHeader = first == null ||
        first.length < header.length ||
        first.sublist(0, header.length).toString() != header.toString();
    if (needsHeader) {
      await _writeValues(
        '$title!A1:${_columnLetter(header.length)}1',
        [header],
      );
    }
  }

  String _columnLetter(int index) {
    var letter = '';
    var n = index;
    while (n > 0) {
      letter = String.fromCharCode((n - 1) % 26 + 65) + letter;
      n = (n - 1) ~/ 26;
    }
    return letter;
  }

  Future<List<List<dynamic>>> _readValues(String range) async {
    final decoded = await _request(
      'GET',
      Uri.parse('$_base/$spreadsheetId/values/$range')
          .replace(queryParameters: {'valueRenderOption': 'UNFORMATTED_VALUE'}),
    ) as Map<String, dynamic>;
    final values = decoded['values'] as List<dynamic>? ?? const [];
    return values
        .whereType<List<dynamic>>()
        .map((row) => row.toList())
        .toList();
  }

  Future<void> _writeValues(String range, List<List<dynamic>> values) =>
      _request(
        'PUT',
        Uri.parse('$_base/$spreadsheetId/values/$range')
            .replace(queryParameters: {'valueInputOption': 'RAW'}),
        body: {'values': values},
      );

  Future<void> _appendValues(String range, List<Map<String, dynamic>> rows) {
    if (rows.isEmpty) return Future<void>.value();
    return _request(
      'POST',
      Uri.parse('$_base/$spreadsheetId/values/$range:append')
          .replace(queryParameters: {
            'valueInputOption': 'RAW',
            'insertDataOption': 'INSERT_ROWS',
          }),
      body: {
        'values': rows.map((row) => row.values.toList()).toList(),
      },
    );
  }

  @override
  Future<({List<Transaction> transactions, List<Budget> budgets})> fetchAll() async {
    final transactionRows = await _readValues('Transactions!A:M');
    final budgetRows = await _readValues('Budgets!A:B');
    final firstIsHeader = transactionRows.isNotEmpty &&
        transactionRows.first.length >= transactionsHeader.length &&
        transactionsHeader
            .asMap()
            .entries
            .every((e) => transactionRows.first[e.key].toString() == e.value);
    final tBody = firstIsHeader ? transactionRows.skip(1) : transactionRows;
    return (
      transactions: tBody
          .where((row) => row.any((cell) => cell.toString().trim().isNotEmpty))
          .map(_transactionFromCells)
          .toList(),
      budgets: budgetRows
          .skip(1)
          .where((row) => row.length >= 2 && row[0].toString().trim().isNotEmpty)
          .map((row) => Budget(
                category: row[0].toString(),
                limitCents: _parseInt(row[1]),
              ))
          .toList(),
    );
  }

  @override
  Future<void> appendTransaction(Transaction transaction) =>
      _appendValues('Transactions!A:M', [transactionToRow(transaction)]);

  @override
  Future<void> importTransactions(List<Transaction> rows) async {
    for (var start = 0; start < rows.length; start += 500) {
      await _appendValues(
        'Transactions!A:M',
        rows.sublist(start, (start + 500).clamp(0, rows.length))
            .map(transactionToRow)
            .toList(),
      );
    }
  }

  @override
  Future<void> loadSampleData() async {
    await importTransactions(DummyData.transactions);
    await _appendValues(
      'Budgets!A:B',
      DummyData.budgets
          .map((b) => {'category': b.category, 'limit_cents': b.limitCents})
          .toList(),
    );
  }

  /// 1-based sheet row of the transaction with [id], or null.
  Future<int?> _findRow(String id) async {
    final rows = await _readValues('Transactions!A:M');
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      if (row.length > 12 && row[12].toString() == id) return i + 1;
    }
    return null;
  }

  @override
  Future<void> updateTransaction(Transaction transaction) async {
    final row = await _findRow(transaction.id);
    if (row == null) {
      throw SheetException('Transaction ${transaction.id} not found.');
    }
    await _writeValues(
      'Transactions!A$row:M$row',
      [transactionToRow(transaction).values.toList()],
    );
  }

  @override
  Future<void> deleteTransaction(String id) async {
    final row = await _findRow(id);
    if (row == null) return;
    await _request(
      'POST',
      Uri.parse('$_base/$spreadsheetId:batchUpdate'),
      body: {
        'requests': [
          {
            'deleteDimension': {
              'range': {
                'sheetId': await _sheetId('Transactions'),
                'dimension': 'ROWS',
                'startIndex': row - 1,
                'endIndex': row,
              },
            },
          },
        ],
      },
    );
  }

  Future<int> _sheetId(String title) async {
    final metadata = await _getMetadata() as Map<String, dynamic>;
    for (final sheet in (metadata['sheets'] as List<dynamic>)) {
      final properties = (sheet as Map<String, dynamic>)['properties']
          as Map<String, dynamic>;
      if (properties['title'] == title) return properties['sheetId'] as int;
    }
    throw SheetException('Tab $title missing.');
  }

  @override
  Future<void> setBudgets(List<Budget> budgets) async {
    await _request(
      'POST',
      Uri.parse('$_base/$spreadsheetId/values/Budgets!A:B:clear'),
    );
    await _writeValues(
      'Budgets!A1:B${budgets.length + 1}',
      [
        budgetsHeader,
        for (final b in budgets) [b.category, b.limitCents],
      ],
    );
  }

  Transaction _transactionFromCells(List<dynamic> row) {
    String at(int i) => i < row.length ? row[i].toString() : '';
    final amountText = at(1);
    final amount = amountText.contains('.')
        ? double.tryParse(amountText)
        : int.tryParse(amountText)?.toDouble();
    final date = DateTime.tryParse(at(0));
    return Transaction(
      id: at(12),
      date: date ?? DateTime.now(),
      amountCents: ((amount ?? 0) * 100).round(),
      note: at(2),
      fromAccount: at(3),
      toAccount: at(4),
      category: FinanceCatalog.cleanCategory(at(5)),
      subCategory: at(6),
      spentFor: at(7),
      type: TxType.fromLabel(at(8)),
      paymentMode: at(9),
      needOrWant: NeedWant.fromLabel(at(10)),
      isRecurring: at(11).toLowerCase() == 'yes',
    );
  }

  int _parseInt(dynamic value) =>
      value is num ? value.toInt() : int.parse(value.toString());
}

class SheetException implements Exception {
  SheetException(this.message);
  final String message;
  @override
  String toString() => 'SheetException: $message';
}

Map<String, dynamic> transactionToRow(Transaction t) => {
      'Date': _dateLabel(t.date),
      'Amount': t.amountCents / 100.0,
      'Note': t.note,
      'FromAccount': t.fromAccount,
      'ToAccount': t.toAccount,
      'Category': t.category,
      'SubCategory': t.subCategory,
      'SpentFor': t.spentFor,
      'TransactionType': t.type.label,
      'PaymentMode': t.paymentMode,
      'NeedOrWant': t.needOrWant.label,
      'IsRecurring': t.isRecurring ? 'Yes' : 'No',
      '_UniqueIdentifier': t.id,
    };

Transaction transactionFromRow(Map<String, dynamic> row) {
  String cell(String key) => row[key]?.toString() ?? '';
  final amount = row['Amount'];
  final parsed = amount is num
      ? amount.toDouble()
      : double.tryParse(cell('Amount')) ?? 0;
  return Transaction(
    id: cell('_UniqueIdentifier'),
    date: DateTime.tryParse(cell('Date')) ?? DateTime.now(),
    amountCents: (parsed * 100).round(),
    note: cell('Note'),
    fromAccount: cell('FromAccount'),
    toAccount: cell('ToAccount'),
    category: FinanceCatalog.cleanCategory(cell('Category')),
    subCategory: cell('SubCategory'),
    spentFor: cell('SpentFor'),
    type: TxType.fromLabel(cell('TransactionType')),
    paymentMode: cell('PaymentMode'),
    needOrWant: NeedWant.fromLabel(cell('NeedOrWant')),
    isRecurring: cell('IsRecurring').toLowerCase() == 'yes',
  );
}

String _dateLabel(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
