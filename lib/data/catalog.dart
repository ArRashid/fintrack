/// Suggested accounts, categories and payment modes observed in the
/// workbook's `Transactions` sheet. Pickers always allow a new value,
/// so this is a suggestion list, not a closed enum.
abstract class FinanceCatalog {
  static const String hdfc = 'Bank : HDFC Bank ( Primary Salary Account )';
  static const String cash = 'Cash-In-Hand';
  static const String expenseSink = 'Expense';

  static const List<String> accounts = [
    hdfc,
    cash,
    'Bank : Kotak Mahindra Bank (Personal Saving Account)',
    'Bank : State Bank of India (EMI)',
    'Bank : Bandhan Bank ( Sahina\'s Saving Account)',
    'Ginni System Limited',
    'Side Income',
    'Bank Interest',
    'Sahin Khatun (Wife)',
    'Hafijul Sardar (Father in Law)',
    'Gift',
    expenseSink,
    'Unknown',
    'TBD',
  ];

  static const List<String> categories = [
    'Food',
    'Grocery',
    'Travel or Petrol',
    'Health',
    'Bills',
    'Dress',
    'Gift',
    'Salary',
    'Online Shopping',
    'Family',
    'Home Maintenance',
    'Donation',
    'Luxury',
    'Household',
    'Tools',
    'Baby Care',
    'Office',
    'Education',
    'Umrah',
    'Borrow',
    'Return Borrowing',
    'App',
    'Saving Deposit',
    'Interest',
    'Exchange',
    'Government',
    'Share',
    'Tax',
    'Shopping',
    'Revenue',
    'Journal Entry',
    'Unknown',
    'TBD',
  ];

  static const Map<String, List<String>> subCategoriesByCategory = {
    'Food': ['Daily Food', 'Snacks', 'Eating Out', 'Sweets', 'Beverages'],
    'Grocery': ['Grocery', 'Beverages', 'Snacks', 'Kitchen Need'],
    'Travel or Petrol': [
      'Bus', 'General Transport', 'Petrol', 'Train', 'Bike Related',
      'Auto/Cab', 'Parking',
    ],
    'Health': [
      'Medicine', 'General Health', 'Doctor/Hospital', 'Diabetic',
      'Maternity', 'Baby Diaper',
    ],
    'Bills': [
      'Mobile Recharge', 'Other Bills', 'Electricity', 'Gas/LPG',
      'Bike Related', 'Credit Card',
    ],
    'Dress': ['Dress', 'Glass', 'Gift'],
    'Gift': ['Gift'],
    'Baby Care': ['Toys', 'Health'],
    'Household': ['Furniture', 'Kitchen Need', 'House Holds', 'Tools'],
    'Home Maintenance': ['Others'],
    'Online Shopping': ['TBD', 'House Holds', 'Grocery', 'Accessories'],
  };

  static List<String> subCategoriesFor(String category) =>
      subCategoriesByCategory[category] ?? const ['TBD'];

  static const Map<String, List<String>> notesByCategory = {
    'Food': ['Office lunch', 'Samosa', 'Ghugni', 'Khabar', 'Dahi'],
    'Grocery': ['Sabji', 'Chicken', 'Fish', 'Water'],
    'Travel or Petrol': [
      'Bus office and home', 'Petrol', 'Train ticket', 'Petrol for bike',
    ],
    'Health': ['Medicine', 'Medicine for sahina', 'Doctor visit'],
    'Bills': ['Mobile recharge', 'Electric bill', 'Gas / LPG'],
    'Dress': ['Hair cut', 'Beard cut'],
    'Salary': ['Monthly salary'],
    'Online Shopping': ['Shopping', 'Shoes'],
  };

  static List<String> notesFor(String category) =>
      notesByCategory[category] ?? const [];

  static const List<String> paymentModes = [
    'UPI',
    'Cash',
    'Net Banking',
    'Bank Transfer',
    'Other',
  ];

  static const List<String> spentFor = [
    'Self',
    'Family',
    'Wife',
    'Office',
    'Father-in-law',
    'Son',
    'Baby',
    'Friends/Extended',
    'Mother/Family',
    'MyFamily',
    'Me',
  ];

  /// Quick amounts in paise: ₹20, ₹50, ₹100, ₹500, ₹1,000.
  static const List<int> quickAmounts = [2000, 5000, 10000, 50000, 100000];

  /// Normalises legacy workbook spellings to the cleaned categories.
  static String cleanCategory(String value) {
    final key = value.trim().toLowerCase();
    return switch (key) {
      'grossory' || 'bazar' => 'Grocery',
      'shoping' || 'online shoping' => 'Online Shopping',
      'house held' || 'house holds' => 'Household',
      _ => value.trim(),
    };
  }
}
