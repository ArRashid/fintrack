import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:ledger/data/sheet_config.dart';
import 'package:ledger/data/sheet_repository.dart';
import 'package:ledger/models/transaction.dart';

/// Fake authenticated client: answers by URL path pattern.
class _FakeClient extends http.BaseClient {
  final Map<String, dynamic> responses;
  _FakeClient(this.responses);
  final List<(String, Uri, String?)> calls = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = request.finalized
        ? ''
        : await request.finalize().bytesToString();
    calls.add((request.method, request.url, body));
    final key = '${request.method} ${request.url.path}';
    final value = responses[key];
    final status = value is Map && value.containsKey('_status')
        ? value['_status'] as int
        : 200;
    final raw = value is Map && value.containsKey('_body')
        ? value['_body']
        : value;
    final payload = raw is Map
        ? raw.cast<String, dynamic>()
        : <String, dynamic>{'ok': true};
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(payload))),
      status,
      request: request,
    );
  }
}

GoogleSheetsRepository _repo(_FakeClient client) => GoogleSheetsRepository(
      spreadsheetId: 'sheet-1',
      credentialsJson: '{"type":"service_account","client_email":"a@b"}',
      client: client,
    );

const _header = [
  'Date', 'Amount', 'Note', 'FromAccount', 'ToAccount', 'Category',
  'SubCategory', 'SpentFor', 'TransactionType', 'PaymentMode',
  'NeedOrWant', 'IsRecurring', '_UniqueIdentifier',
];

void main() {
  test('parseSpreadsheetId extracts the ID from a URL', () {
    expect(
      SheetConfig.parseSpreadsheetId(
        'https://docs.google.com/spreadsheets/d/abc-123/view',
      ),
      'abc-123',
    );
    expect(SheetConfig.parseSpreadsheetId('abc-123'), 'abc-123');
    expect(SheetConfig.parseSpreadsheetId(''), '');
  });

  test('row round-trip preserves a workbook transaction', () {
    final t = Transaction(
      id: 'x1',
      date: DateTime(2027, 1, 20),
      amountCents: 500,
      note: 'Test coffee',
      fromAccount: 'Cash-In-Hand',
      toAccount: 'Expense',
      category: 'Food',
      subCategory: 'Snacks',
      type: TxType.expense,
      paymentMode: 'Cash',
      needOrWant: NeedWant.want,
    );
    expect(transactionFromRow(transactionToRow(t)), t);
  });

  test('ensureSheet writes headers only — never seed rows', () async {
    final client = _FakeClient({
      'GET /v4/spreadsheets/sheet-1': {
        'sheets': [
          {'properties': {'title': 'Sheet1'}},
        ],
      },
      'POST /v4/spreadsheets/sheet-1:batchUpdate': {'done': true},
      'GET /v4/spreadsheets/sheet-1/values/Transactions!A:M': {'values': []},
      'GET /v4/spreadsheets/sheet-1/values/Budgets!A:B': {'values': []},
      'PUT /v4/spreadsheets/sheet-1/values/Transactions!A1:M1': {},
      'PUT /v4/spreadsheets/sheet-1/values/Budgets!A1:B1': {},
    });
    final id = await _repo(client).ensureSheet();
    expect(id, 'sheet-1');
    expect(
      client.calls.any(
        (c) => c.$1 == 'POST' && c.$2.path.endsWith(':batchUpdate'),
      ),
      isTrue,
    );
    expect(
      client.calls.any(
        (c) => c.$1 == 'PUT' && c.$2.path.contains('Transactions!A1:M1'),
      ),
      isTrue,
    );
    expect(
      client.calls.where((c) => c.$2.path.endsWith(':append')).length,
      0,
      reason: 'ensureSheet must not write data rows',
    );
    final put = client.calls.singleWhere(
      (c) => c.$1 == 'PUT' && c.$2.path.contains('Transactions!A1:M1'),
    );
    expect(jsonDecode(put.$3!)['values'], [_header]);
  });

  test('ensureSheet creates a new spreadsheet on 404', () async {
    final client = _FakeClient({
      'GET /v4/spreadsheets/sheet-1': {
        '_status': 404,
        '_body': {'error': 'not found'},
      },
      'POST /v4/spreadsheets': {'spreadsheetId': 'new-1'},
      'GET /v4/spreadsheets/new-1': {'sheets': []},
      'POST /v4/spreadsheets/new-1:batchUpdate': {'done': true},
      'GET /v4/spreadsheets/new-1/values/Transactions!A:M': {'values': []},
      'GET /v4/spreadsheets/new-1/values/Budgets!A:B': {'values': []},
      'PUT /v4/spreadsheets/new-1/values/Transactions!A1:M1': {},
      'PUT /v4/spreadsheets/new-1/values/Budgets!A1:B1': {},
    });
    expect(await _repo(client).ensureSheet(), 'new-1');
  });

  test('fetchAll parses workbook rows skipping the header', () async {
    final client = _FakeClient({
      'GET /v4/spreadsheets/sheet-1/values/Transactions!A:M': {
        'values': [
          _header,
          [
            '2027-01-01', 42000.0, 'Monthly salary', 'Ginni System Limited',
            'Bank : HDFC Bank ( Primary Salary Account )', 'Salary', '', '',
            'Income', 'Bank Transfer', '', 'No', 'x1',
          ],
        ],
      },
      'GET /v4/spreadsheets/sheet-1/values/Budgets!A:B': {
        'values': [
          ['category', 'limit_cents'],
          ['Food', 300000],
        ],
      },
    });
    final data = await _repo(client).fetchAll();
    expect(data.transactions.single.amountCents, 4200000);
    expect(data.transactions.single.isIncome, isTrue);
    expect(data.budgets.single.limitCents, 300000);
  });

  test('appendTransaction appends the workbook row', () async {
    final client = _FakeClient({
      'POST /v4/spreadsheets/sheet-1/values/Transactions!A:M:append': {},
    });
    await _repo(client).appendTransaction(Transaction(
      id: 'x1',
      date: DateTime(2027, 1, 20),
      amountCents: 500,
      note: 'Coffee',
      fromAccount: 'Cash-In-Hand',
      toAccount: 'Expense',
      category: 'Food',
      subCategory: 'Snacks',
      type: TxType.expense,
      paymentMode: 'Cash',
      needOrWant: NeedWant.want,
    ));
    final append = client.calls.singleWhere((c) => c.$2.path.endsWith(':append'));
    expect(jsonDecode(append.$3!)['values'], [
      [
        '2027-01-20', 5.0, 'Coffee', 'Cash-In-Hand', 'Expense', 'Food',
        'Snacks', '', 'Expense', 'Cash', 'Want', 'No', 'x1',
      ],
    ]);
  });

  test('importTransactions appends many rows in one batch', () async {
    final client = _FakeClient({
      'POST /v4/spreadsheets/sheet-1/values/Transactions!A:M:append': {},
    });
    await _repo(client).importTransactions([
      Transaction(
        id: 'a',
        date: DateTime(2027, 1, 1),
        amountCents: 100,
        note: 'One',
      ),
      Transaction(
        id: 'b',
        date: DateTime(2027, 1, 2),
        amountCents: 200,
        note: 'Two',
      ),
    ]);
    final append = client.calls.singleWhere((c) => c.$2.path.endsWith(':append'));
    expect(jsonDecode(append.$3!)['values'].length, 2);
  });
}
