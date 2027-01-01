/// A transaction as stored in the workbook's `Transactions` sheet:
/// always-positive amount, direction given by [fromAccount] → [toAccount].
class Transaction {
  const Transaction({
    required this.id,
    required this.date,
    required this.amountCents,
    this.note = '',
    this.fromAccount = '',
    this.toAccount = '',
    this.category = '',
    this.subCategory = '',
    this.spentFor = '',
    this.type = TxType.expense,
    this.paymentMode = '',
    this.needOrWant = NeedWant.none,
    this.isRecurring = false,
  });

  final String id;
  final DateTime date;
  /// Amount in paise, always positive (₹1 = 100 paise).
  final int amountCents;
  final String note;
  final String fromAccount;
  final String toAccount;
  final String category;
  final String subCategory;
  final String spentFor;
  final TxType type;
  final String paymentMode;
  final NeedWant needOrWant;
  final bool isRecurring;

  double get amountRupees => amountCents / 100;

  bool get isIncome => type == TxType.income;
  bool get isExpense =>
      toAccount == 'Expense' && type != TxType.adjustment;

  String get displayTitle =>
      note.trim().isNotEmpty ? note.trim() : (category.isNotEmpty ? category : 'Transaction');

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Transaction &&
          id == other.id &&
          date == other.date &&
          amountCents == other.amountCents &&
          note == other.note &&
          fromAccount == other.fromAccount &&
          toAccount == other.toAccount &&
          category == other.category &&
          subCategory == other.subCategory &&
          spentFor == other.spentFor &&
          type == other.type &&
          paymentMode == other.paymentMode &&
          needOrWant == other.needOrWant &&
          isRecurring == other.isRecurring;

  @override
  int get hashCode => Object.hash(
        id, date, amountCents, note, fromAccount, toAccount, category,
        subCategory, spentFor, type, paymentMode, needOrWant, isRecurring,
      );
}

enum TxType {
  expense('Expense'),
  income('Income'),
  transfer('Transfer'),
  borrow('Borrow'),
  repayment('Repayment'),
  adjustment('Adjustment'),
  exchange('Exchange'),
  tbd('TBD');

  const TxType(this.label);
  final String label;

  static TxType fromLabel(String? value) {
    for (final t in values) {
      if (t.label.toLowerCase() == value?.trim().toLowerCase()) return t;
    }
    return tbd;
  }
}

enum NeedWant {
  need('Need'),
  want('Want'),
  obligation('Obligation'),
  none('');

  const NeedWant(this.label);
  final String label;

  static NeedWant fromLabel(String? value) {
    for (final n in values) {
      if (n.label.toLowerCase() == value?.trim().toLowerCase()) return n;
    }
    return none;
  }
}

const List<String> monthNames = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

const List<String> monthShortNames = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// `01 Jan 2027`.
String formatDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')} '
    '${monthShortNames[d.month - 1]} ${d.year}';

/// `January 2027`.
String formatMonthYear(DateTime d) => '${monthNames[d.month - 1]} ${d.year}';

/// Indian grouping: last 3 digits, then groups of 2
/// (`₹1,23,456.78`).
String _groupIndian(int rupees) {
  final digits = rupees.toString();
  if (digits.length <= 3) return digits;
  final last3 = digits.substring(digits.length - 3);
  var rest = digits.substring(0, digits.length - 3);
  final parts = <String>[];
  while (rest.length > 2) {
    parts.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) parts.insert(0, rest);
  return '${parts.join(',')},$last3';
}

String _unsignedText(int cents) {
  final abs = cents.abs();
  return '₹${_groupIndian(abs ~/ 100)}.'
      '${(abs % 100).toString().padLeft(2, '0')}';
}

/// Signed money: `+₹1,200.00` / `-₹48.50`.
String formatMoney(int cents) =>
    '${cents < 0 ? '-' : '+'}${_unsignedText(cents)}';

/// Unsigned money: `₹1,200.00`.
String formatMoneyUnsigned(int cents) => _unsignedText(cents);

/// Money for a workbook transaction: expenses get `-₹`, income `+₹`,
/// everything else plain `₹`.
String formatTransactionAmount(Transaction t) {
  final text = _unsignedText(t.amountCents);
  if (t.isIncome) return '+$text';
  if (t.isExpense) return '-$text';
  return text;
}

/// Parses a user amount (`₹1,200`, `1200.50`, `1200`) into paise.
/// Returns null on failure.
int? parseAmountToCents(String input) {
  final cleaned = input.replaceAll('₹', '').replaceAll(',', '').trim();
  if (cleaned.isEmpty) return null;
  final value = double.tryParse(cleaned);
  if (value == null || value <= 0) return null;
  return (value * 100).round();
}
