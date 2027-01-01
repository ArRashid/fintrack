import 'package:flutter_test/flutter_test.dart';

import 'package:ledger/data/dummy_data.dart';
import 'package:ledger/models/transaction.dart';

void main() {
  test('formatMoney uses ₹ with Indian grouping', () {
    expect(formatMoneyUnsigned(12345678), '₹1,23,456.78');
    expect(formatMoneyUnsigned(120000), '₹1,200.00');
    expect(formatMoney(120000), '+₹1,200.00');
    expect(formatMoney(-4850), '-₹48.50');
    expect(formatMoneyUnsigned(0), '₹0.00');
  });

  test('parseAmountToCents accepts ₹ and commas', () {
    expect(parseAmountToCents('₹1,200.50'), 120050);
    expect(parseAmountToCents('20'), 2000);
    expect(parseAmountToCents('abc'), isNull);
    expect(parseAmountToCents('0'), isNull);
  });

  test('formatDate is dd MMM yyyy', () {
    expect(formatDate(DateTime(2027, 1, 5)), '05 Jan 2027');
    expect(formatMonthYear(DateTime(2027, 1, 5)), 'January 2027');
  });

  test('sample income minus expense is the balance', () {
    final income = DummyData.transactions
        .where((t) => t.isIncome)
        .fold(0, (sum, t) => sum + t.amountCents);
    final expense = DummyData.transactions
        .where((t) => t.isExpense)
        .fold(0, (sum, t) => sum + t.amountCents);
    expect(income, 4285000);
    expect(expense, 156736);
    expect(income - expense, 4128264);
  });

  test('every budget category has at least one expense', () {
    for (final budget in DummyData.budgets) {
      expect(
        DummyData.transactions.any(
          (t) => t.isExpense && t.category == budget.category,
        ),
        isTrue,
        reason: budget.category,
      );
    }
  });

  test('amounts are positive; direction is From → To', () {
    for (final t in DummyData.transactions) {
      expect(t.amountCents, greaterThan(0));
      expect(t.fromAccount, isNotEmpty);
      expect(t.toAccount, isNotEmpty);
    }
  });
}
