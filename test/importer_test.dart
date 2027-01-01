import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ledger/data/importer.dart';
import 'package:ledger/models/transaction.dart';

ArchiveFile _file(String name, String content) {
  final bytes = utf8.encode(content);
  return ArchiveFile(name, bytes.length, bytes);
}

List<int> _buildXlsx() {
  final strings = [
    'Date', 'Amount', 'Note', 'FromAccount', 'ToAccount', 'Category',
    'SubCategory', 'SpentFor', 'TransactionType', 'PaymentMode',
    'NeedOrWant', 'IsRecurring', '_UniqueIdentifier',
    '2024-3-01', 'Office lunch', 'Cash-In-Hand', 'Expense', 'Food',
    'Daily Food', 'Self', 'Expense', 'UPI', 'Need', 'No', 'uid-1',
  ];
  final archive = Archive();
  archive.addFile(_file(
    'xl/workbook.xml',
    '<workbook xmlns:r="http://schemas.openxmlformats.org/office'
    ' document/2006/relationships"><sheets>'
    '<sheet name="Dashboard" sheetId="1" r:id="rId1"/>'
    '<sheet name="Transactions" sheetId="2" r:id="rId2"/>'
    '</sheets></workbook>',
  ));
  archive.addFile(_file(
    'xl/_rels/workbook.xml.rels',
    '<Relationships>'
    '<Relationship Id="rId1" Target="worksheets/sheet1.xml"/>'
    '<Relationship Id="rId2" Target="worksheets/sheet2.xml"/>'
    '</Relationships>',
  ));
  archive.addFile(_file(
    'xl/sharedStrings.xml',
    '<sst>${strings.map((s) => '<si><t>$s</t></si>').join()}</sst>',
  ));
  archive.addFile(_file(
    'xl/worksheets/sheet1.xml',
    '<worksheet><sheetData><row r="1">'
    '<c r="A1" t="s"><v>0</v></c></row></sheetData></worksheet>',
  ));
  archive.addFile(_file(
    'xl/worksheets/sheet2.xml',
    '<worksheet><sheetData>'
    '<row r="1">'
    '${[for (var i = 0; i < 13; i++) '<c r="${_col(i)}1" t="s"><v>$i</v></c>'].join()}'
    '</row>'
    '<row r="2">'
    '<c r="A2" t="s"><v>13</v></c>'
    '<c r="B2"><v>48.50</v></c>'
    '<c r="C2" t="s"><v>14</v></c>'
    '<c r="D2" t="s"><v>15</v></c>'
    '<c r="E2" t="s"><v>16</v></c>'
    '<c r="F2" t="s"><v>17</v></c>'
    '<c r="G2" t="s"><v>18</v></c>'
    '<c r="H2" t="s"><v>19</v></c>'
    '<c r="I2" t="s"><v>20</v></c>'
    '<c r="J2" t="s"><v>21</v></c>'
    '<c r="K2" t="s"><v>22</v></c>'
    '<c r="L2" t="s"><v>23</v></c>'
    '<c r="M2" t="s"><v>24</v></c>'
    '</row></sheetData></worksheet>',
  ));
  return ZipEncoder().encode(archive) ?? <int>[];
}

String _col(int index) {
  var letter = '';
  var n = index + 1;
  while (n > 0) {
    letter = String.fromCharCode((n - 1) % 26 + 65) + letter;
    n = (n - 1) ~/ 26;
  }
  return letter;
}

void main() {
  test('CSV import maps workbook headers, mixed dates and quoting', () {
    final outcome = TransactionsImporter.parseCsv(
      'Date,Amount,Note,FromAccount,ToAccount,Category,SubCategory,'
      'SpentFor,TransactionType,PaymentMode,NeedOrWant,IsRecurring,'
      '_UniqueIdentifier\n'
      '2024-3-01,48.50,"Lunch, office",Cash-In-Hand,Expense,Food,'
      'Daily Food,Self,Expense,UPI,Need,No,uid-1\n'
      '2024-01-15,"1,200.50",Salary,Ginni System Limited,'
      'Bank : HDFC Bank ( Primary Salary Account ),Salary,,,Income,'
      'Bank Transfer,,Yes,uid-2\n'
      'bad-row,not-an-amount\n',
    );
    expect(outcome.transactions, hasLength(2));
    expect(outcome.skipped, 1);
    final lunch = outcome.transactions.first;
    expect(lunch.date, DateTime(2024, 3, 1));
    expect(lunch.amountCents, 4850);
    expect(lunch.note, 'Lunch, office');
    expect(lunch.fromAccount, 'Cash-In-Hand');
    expect(lunch.type, TxType.expense);
    expect(lunch.needOrWant, NeedWant.need);
    expect(outcome.transactions.last.amountCents, 120050);
    expect(outcome.transactions.last.isIncome, isTrue);
    expect(outcome.transactions.last.isRecurring, isTrue);
  });

  test('XLSX import finds the Transactions sheet by name', () {
    final outcome = TransactionsImporter.parseXlsx(_buildXlsx());
    expect(outcome.transactions, hasLength(1));
    final t = outcome.transactions.single;
    expect(t.id, 'uid-1');
    expect(t.date, DateTime(2024, 3, 1));
    expect(t.amountCents, 4850);
    expect(t.note, 'Office lunch');
    expect(t.category, 'Food');
    expect(t.paymentMode, 'UPI');
  });

  test('CSV import throws when no usable rows', () {
    expect(
      () => TransactionsImporter.parseCsv('Date,Amount\n,'),
      throwsA(isA<ImportException>()),
    );
  });
}
