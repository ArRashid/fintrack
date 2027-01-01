import 'package:flutter_test/flutter_test.dart';
import 'package:ledger/data/exporter.dart';
import 'package:ledger/data/importer.dart';
import 'package:ledger/models/transaction.dart';

void main() {
  final sample = Transaction(
    id: 'x1',
    date: DateTime(2026, 1, 15),
    amountCents: 123456,
    note: 'Salary, "Ginni"',
    fromAccount: 'Ginni System Limited',
    toAccount: 'Bank : HDFC Bank ( Primary Salary Account )',
    category: 'Salary',
    subCategory: 'Income',
    spentFor: '',
    type: TxType.income,
    paymentMode: 'Bank Transfer',
    needOrWant: NeedWant.need,
    isRecurring: true,
  );

  test('CSV export round-trips through the importer', () {
    final outcome = TransactionsImporter.parseCsv(
      TransactionsExporter.toCsv([sample]),
    );
    expect(outcome.transactions, hasLength(1));
    final t = outcome.transactions.single;
    expect(t.amountCents, 123456);
    expect(t.date, DateTime(2026, 1, 15));
    expect(t.note, 'Salary, "Ginni"');
    expect(t.fromAccount, 'Ginni System Limited');
    expect(t.isRecurring, true);
  });

  test('XLSX export round-trips through the importer', () {
    final bytes = TransactionsExporter.toXlsx([sample]);
    final outcome = TransactionsImporter.parseXlsx(bytes);
    expect(outcome.transactions, hasLength(1));
    final t = outcome.transactions.single;
    expect(t.amountCents, 123456);
    expect(t.date, DateTime(2026, 1, 15));
    expect(t.note, 'Salary, "Ginni"');
    expect(t.type, TxType.income);
    expect(t.needOrWant, NeedWant.need);
    expect(t.id, 'x1');
  });

  test('CSV header matches the workbook Transactions sheet', () {
    expect(
      TransactionsExporter.toCsv([]).split('\n').first,
      'Date,Amount,Note,FromAccount,ToAccount,Category,SubCategory,SpentFor,'
          'TransactionType,PaymentMode,NeedOrWant,IsRecurring,_UniqueIdentifier,'
          'Email Address,Timestamp',
    );
    expect(TransactionsExporter.header, hasLength(15));
  });
}
