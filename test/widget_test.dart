import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:ledger/main.dart';
import 'package:ledger/models/transaction.dart';

void main() {
  testWidgets('starts empty and adds a ₹ transaction', (tester) async {
    await tester.pumpWidget(const LedgerApp());

    expect(find.text('FinTrack'), findsWidgets);
    expect(find.text('No transactions yet'), findsOneWidget);

    // Open the add sheet, fill note + amount, and submit.
    await tester.tap(find.text('Add transaction'));
    await tester.pumpAndSettle();
    final fields = tester.widgetList(find.byType(TextField)).toList();
    await tester.enterText(
      find.byWidgetPredicate((w) => identical(w, fields[0])),
      'Test coffee',
    );
    await tester.enterText(
      find.byWidgetPredicate((w) => identical(w, fields[1])),
      '5.00',
    );
    await tester.ensureVisible(find.text('Add'));
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Test coffee'), 200);
    expect(find.text('Test coffee'), findsOneWidget);
    expect(find.text('-₹5.00'), findsOneWidget);
    expect(find.text(formatMonthYear(DateTime.now())), findsOneWidget);
  });
}
