import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'data/catalog.dart';
import 'data/dummy_data.dart';
import 'data/exporter.dart';
import 'data/importer.dart';
import 'data/sheet_config.dart';
import 'data/sheet_repository.dart';
import 'data/sheet_store.dart';
import 'models/transaction.dart';

void main() {
  runApp(const LedgerApp());
}

const _primary = Color(0xFF1E40AF);
const _accent = Color(0xFF059669);
const _surface = Color(0xFF192134);
const _surfaceContainer = Color(0xFF1E293B);
const _background = Color(0xFF0F172A);

/// Root app: dark trust-blue theme, green accent.
class LedgerApp extends StatelessWidget {
  const LedgerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'FinTrack',
      theme: ThemeData(
        colorScheme: ColorScheme.dark(
          primary: _primary,
          secondary: _accent,
          surface: _surface,
          surfaceContainer: _surfaceContainer,
          onSurface: Colors.white,
          onPrimary: Colors.white,
        ),
        scaffoldBackgroundColor: _background,
        useMaterial3: true,
      ),
      home: const _HomePage(),
    );
  }
}

/// Home: starts empty. Data comes from a Google Sheet (Setup tab),
/// an Excel/CSV import, sample data, or manual entry.
class _HomePage extends StatefulWidget {
  const _HomePage();

  @override
  State<_HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<_HomePage> {
  FinanceRepository _repository = LocalRepository();
  List<Transaction> _transactions = [];
  List<Budget> _budgets = [];
  String _sourceLabel = 'No data yet — import a file or add a transaction.';
  String? _error;
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    _loadStoredConfig();
  }

  Future<void> _loadStoredConfig() async {
    try {
      final config = await SecureSheetStore().read();
      if (config == null || !mounted) return;
      _repository = GoogleSheetsRepository(
        spreadsheetId: config.spreadsheetId,
        credentialsJson: config.credentialsJson,
      );
      await _repository.ensureSheet();
      await _refresh();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _sourceLabel = 'Google Sheet unavailable';
        _error = error.toString();
      });
    }
  }

  Future<void> _refresh() async {
    try {
      final data = await _repository.fetchAll();
      if (!mounted) return;
      setState(() {
        _transactions = data.transactions;
        _budgets = data.budgets;
        _sourceLabel = _repository is GoogleSheetsRepository
            ? 'Google Sheet'
            : 'Local data — on this device only.';
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _sourceLabel = 'Google Sheet unavailable';
        _error = error.toString();
      });
    }
  }

  int get _income => _transactions
      .where((t) => t.isIncome)
      .fold(0, (sum, t) => sum + t.amountCents);

  int get _expense => _transactions
      .where((t) => t.isExpense)
      .fold(0, (sum, t) => sum + t.amountCents);

  int get _balance => _income - _expense;

  Future<void> _addTransaction() async {
    final result = await showModalBottomSheet<Transaction>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const AddTransactionSheet(),
    );
    if (result == null) return;
    setState(() => _transactions = [..._transactions, result]);
    try {
      await _repository.appendTransaction(result);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _editTransaction(Transaction existing) async {
    final result = await showModalBottomSheet<Transaction>(
      context: context,
      isScrollControlled: true,
      builder: (_) => AddTransactionSheet(existing: existing),
    );
    if (result == null) return;
    setState(() => _transactions = _transactions
        .map((t) => t.id == result.id ? result : t)
        .toList());
    try {
      await _repository.updateTransaction(result);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _deleteTransaction(Transaction transaction) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete transaction'),
        content: Text(
          'Delete ${transaction.displayTitle} '
          '(${formatTransactionAmount(transaction)})?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() =>
        _transactions = _transactions.where((t) => t.id != transaction.id).toList());
    try {
      await _repository.deleteTransaction(transaction.id);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _saveBudget(Budget? existing) async {
    final result = await showModalBottomSheet<Budget>(
      context: context,
      isScrollControlled: true,
      builder: (_) => BudgetSheet(existing: existing),
    );
    if (result == null) return;
    final updated = _budgets.map((b) =>
        existing != null && b.category == existing.category ? result : b).toList();
    final budgets = existing != null
        ? updated
        : [..._budgets, result];
    setState(() => _budgets = budgets);
    try {
      await _repository.setBudgets(budgets);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  /// Picks a `.xlsx` / `.csv` (the workbook's Transactions sheet),
  /// previews the parsed rows, then imports them — no partial writes.
  Future<void> _importFile() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx', 'csv'],
    );
    if (files.isEmpty || files.first.path == null) return;
    try {
      final bytes = await File(files.first.path!).readAsBytes();
      final outcome = files.first.name.toLowerCase().endsWith('.csv')
          ? TransactionsImporter.parseCsv(utf8.decode(bytes))
          : TransactionsImporter.parseXlsx(bytes);
      if (outcome.transactions.isEmpty) {
        if (mounted) setState(() => _error = 'No usable rows in that file.');
        return;
      }
      await _repository.importTransactions(outcome.transactions);
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Imported ${outcome.transactions.length} rows'
              '${outcome.skipped > 0 ? ' (${outcome.skipped} skipped)' : ''}.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  /// Exports the current transactions in the exact format the importer
  /// reads (Transactions sheet, CSV or XLSX), via the share sheet.
  Future<void> _exportFile() async {
    if (_transactions.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Nothing to export yet.')),
        );
      }
      return;
    }
    final format = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Export transactions'),
        children: [
          SimpleDialogOption(
            child: const Text('Excel (.xlsx) — Transactions sheet'),
            onPressed: () => Navigator.pop(context, 'xlsx'),
          ),
          SimpleDialogOption(
            child: const Text('CSV (.csv)'),
            onPressed: () => Navigator.pop(context, 'csv'),
          ),
        ],
      ),
    );
    if (format == null) return;
    try {
      final dir = await getTemporaryDirectory();
      final name = 'FinTrack-${formatDate(DateTime.now()).replaceAll(' ', '-')}'
          '.$format';
      final bytes = format == 'xlsx'
          ? TransactionsExporter.toXlsx(_transactions)
          : utf8.encode(TransactionsExporter.toCsv(_transactions));
      final file = File('${dir.path}/$name')..writeAsBytesSync(bytes);
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile(
              file.path,
              mimeType: format == 'xlsx'
                  ? 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
                  : 'text/csv',
            ),
          ],
          subject: 'FinTrack export',
        ),
      );
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _loadSampleData() async {
    try {
      await _repository.loadSampleData();
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Sample data loaded.')),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      OverviewPage(
        transactions: _transactions,
        income: _income,
        expense: _expense,
        balance: _balance,
        onImport: _importFile,
        onSample: _loadSampleData,
        onAdd: _addTransaction,
        onExport: _exportFile,
      ),
      TransactionsPage(
        transactions: _transactions,
        onImport: _importFile,
        onSample: _loadSampleData,
        onExport: _exportFile,
        onEdit: _editTransaction,
        onDelete: _deleteTransaction,
      ),
      BudgetsPage(
        transactions: _transactions,
        budgets: _budgets,
        onAdd: () => _saveBudget(null),
        onEdit: _saveBudget,
      ),
      InsightsPage(
        transactions: _transactions,
        income: _income,
        expense: _expense,
      ),
      SetupPage(
        onSaved: _loadStoredConfig,
        onImport: _importFile,
        onSample: _loadSampleData,
      ),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('FinTrack'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: Text(
                formatMonthYear(DateTime.now()),
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          DataBanner(label: _sourceLabel, error: _error),
          Expanded(child: pages[_tab]),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('Add transaction'),
        onPressed: _addTransaction,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (index) => setState(() => _tab = index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.account_balance),
            label: 'Overview',
          ),
          NavigationDestination(icon: Icon(Icons.list), label: 'Transactions'),
          NavigationDestination(icon: Icon(Icons.pie_chart), label: 'Budgets'),
          NavigationDestination(icon: Icon(Icons.insights), label: 'Insights'),
          NavigationDestination(icon: Icon(Icons.cloud), label: 'Setup'),
        ],
      ),
    );
  }
}

class DataBanner extends StatelessWidget {
  const DataBanner({super.key, required this.label, this.error});

  final String label;
  final String? error;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: _surfaceContainer,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Text(
        error == null ? label : '$label — $error',
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 12),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.onImport,
    required this.onSample,
    this.onAdd,
  });

  final Future<void> Function() onImport;
  final Future<void> Function() onSample;
  final Future<void> Function()? onAdd;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'No transactions yet',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              'Import your Transactions sheet (Excel .xlsx or CSV), '
              'load sample data, or add one manually.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              icon: const Icon(Icons.file_upload),
              label: const Text('Import Excel / CSV'),
              onPressed: onImport,
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: onSample,
              child: const Text('Load sample data'),
            ),
            if (onAdd != null) ...[
              const SizedBox(height: 8),
              TextButton(onPressed: onAdd, child: const Text('Add manually')),
            ],
          ],
        ),
      ),
    );
  }
}

class OverviewPage extends StatelessWidget {
  const OverviewPage({
    super.key,
    required this.transactions,
    required this.income,
    required this.expense,
    required this.balance,
    required this.onImport,
    required this.onSample,
    required this.onAdd,
    required this.onExport,
  });

  final List<Transaction> transactions;
  final int income;
  final int expense;
  final int balance;
  final Future<void> Function() onImport;
  final Future<void> Function() onSample;
  final Future<void> Function() onAdd;
  final Future<void> Function() onExport;

  @override
  Widget build(BuildContext context) {
    if (transactions.isEmpty) {
      return EmptyState(
        onImport: onImport,
        onSample: onSample,
        onAdd: onAdd,
      );
    }
    final byCategory = <String, int>{};
    for (final t in transactions.where((t) => t.isExpense)) {
      byCategory[t.category] = (byCategory[t.category] ?? 0) + t.amountCents;
    }
    final sorted = byCategory.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final maxSpent = sorted.isEmpty ? 1 : sorted.first.value;

    // Account balances, workbook-style: credits − debits per account.
    final balances = <String, int>{};
    for (final t in transactions) {
      balances[t.fromAccount] = (balances[t.fromAccount] ?? 0) - t.amountCents;
      balances[t.toAccount] = (balances[t.toAccount] ?? 0) + t.amountCents;
    }
    final topAccounts = balances.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final needWant = <NeedWant, int>{};
    for (final t in transactions.where((t) => t.isExpense)) {
      needWant[t.needOrWant] =
          (needWant[t.needOrWant] ?? 0) + t.amountCents;
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Balance', style: TextStyle(fontSize: 13)),
                Text(
                  formatMoneyUnsigned(balance),
                  style: const TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _Stat(
                        label: 'Income',
                        value: formatMoneyUnsigned(income),
                        color: _accent,
                      ),
                    ),
                    Expanded(
                      child: _Stat(
                        label: 'Spent',
                        value: formatMoneyUnsigned(expense),
                        color: Colors.redAccent,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'Spending by category',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        for (final entry in sorted.take(5))
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(entry.key),
                    Text(formatMoneyUnsigned(entry.value)),
                  ],
                ),
                const SizedBox(height: 4),
                LinearProgressIndicator(
                  value: entry.value / maxSpent,
                  minHeight: 6,
                  borderRadius: BorderRadius.all(Radius.circular(3)),
                ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        const Text(
          'Needs / Wants / Obligations',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        for (final entry in needWant.entries)
          ListTile(
            title: Text(entry.key.label.isEmpty ? 'Untagged' : entry.key.label),
            trailing: Text(formatMoneyUnsigned(entry.value)),
          ),
        const SizedBox(height: 8),
        const Text(
          'Account balances',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        for (final entry in topAccounts.take(5))
          ListTile(
            title: Text(entry.key),
            trailing: Text(formatMoneyUnsigned(entry.value)),
          ),
        const SizedBox(height: 8),
        const Text(
          'Recent transactions',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        for (final t in transactions.reversed.take(5))
          TransactionTile(transaction: t),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          icon: const Icon(Icons.file_download),
          label: const Text('Export CSV / Excel'),
          onPressed: onExport,
        ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, required this.color});

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(color: color, fontWeight: FontWeight.bold)),
        Text(value, style: const TextStyle(fontSize: 16)),
      ],
    );
  }
}

class TransactionTile extends StatelessWidget {
  const TransactionTile({
    super.key,
    required this.transaction,
    this.onEdit,
    this.onDelete,
  });

  final Transaction transaction;
  final Future<void> Function(Transaction)? onEdit;
  final Future<void> Function(Transaction)? onDelete;

  @override
  Widget build(BuildContext context) {
    final t = transaction;
    final (icon, color) = t.isIncome
        ? (Icons.add_circle, _accent)
        : t.isExpense
            ? (Icons.remove_circle_outline, Colors.redAccent)
            : (Icons.swap_horiz, Colors.blue);
    return ListTile(
      leading: Icon(icon, color: color),
      title: Text(t.displayTitle),
      subtitle: Text('${t.fromAccount} → ${t.toAccount} · ${formatDate(t.date)}'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            formatTransactionAmount(t),
            style: TextStyle(fontWeight: FontWeight.bold, color: color),
          ),
          if (onEdit != null)
            IconButton(
              icon: const Icon(Icons.edit),
              tooltip: 'Edit',
              onPressed: () => onEdit!(t),
            ),
          if (onDelete != null)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Delete',
              onPressed: () => onDelete!(t),
            ),
        ],
      ),
    );
  }
}

class TransactionsPage extends StatefulWidget {
  const TransactionsPage({
    super.key,
    required this.transactions,
    required this.onImport,
    required this.onSample,
    required this.onExport,
    required this.onEdit,
    required this.onDelete,
  });

  final List<Transaction> transactions;
  final Future<void> Function() onImport;
  final Future<void> Function() onSample;
  final Future<void> Function() onExport;
  final Future<void> Function(Transaction) onEdit;
  final Future<void> Function(Transaction) onDelete;

  @override
  State<TransactionsPage> createState() => _TransactionsPageState();
}

class _TransactionsPageState extends State<TransactionsPage> {
  String _query = '';
  String _filter = 'All';
  String _category = 'All';
  String _sort = 'Newest first';

  @override
  Widget build(BuildContext context) {
    if (widget.transactions.isEmpty) {
      return EmptyState(onImport: widget.onImport, onSample: widget.onSample);
    }
    final categories = <String>{'All', ...widget.transactions.map((t) => t.category)}
      ..remove('');
    final filtered = widget.transactions.where((t) {
      final matchesFilter = switch (_filter) {
        'Expense' => t.isExpense,
        'Income' => t.isIncome,
        'Transfer' => t.type == TxType.transfer,
        _ => true,
      };
      final matchesCategory =
          _category == 'All' || t.category == _category;
      final matchesQuery = _query.isEmpty ||
          t.displayTitle.toLowerCase().contains(_query.toLowerCase()) ||
          t.category.toLowerCase().contains(_query.toLowerCase()) ||
          t.fromAccount.toLowerCase().contains(_query.toLowerCase());
      return matchesFilter && matchesCategory && matchesQuery;
    }).toList()
      ..sort((a, b) => switch (_sort) {
            'Largest first' => b.amountCents.compareTo(a.amountCents),
            'Smallest first' => a.amountCents.compareTo(b.amountCents),
            _ => b.date.compareTo(a.date),
          });

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${widget.transactions.length} transactions',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.file_download),
                label: const Text('Export'),
                onPressed: widget.onExport,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            decoration: const InputDecoration(
              hintText: 'Search note, category or account',
              icon: Icon(Icons.search),
              border: OutlineInputBorder(),
            ),
            onChanged: (value) => setState(() => _query = value),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              for (final label in ['All', 'Income', 'Expense', 'Transfer'])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(label),
                    selected: _filter == label,
                    onSelected: (_) => setState(() => _filter = label),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: DropdownButton<String>(
            value: _category,
            items: categories
                .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                .toList(),
            onChanged: (value) => setState(() => _category = value!),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: DropdownButton<String>(
            value: _sort,
            items: ['Newest first', 'Largest first', 'Smallest first']
                .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                .toList(),
            onChanged: (value) => setState(() => _sort = value!),
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(child: Text('No transactions match.'))
              : ListView.builder(
                  itemCount: filtered.length,
                  itemBuilder: (_, index) => TransactionTile(
                      transaction: filtered[index],
                      onEdit: widget.onEdit,
                      onDelete: widget.onDelete,
                    ),
                ),
        ),
      ],
    );
  }
}

class BudgetsPage extends StatelessWidget {
  const BudgetsPage({
    super.key,
    required this.transactions,
    required this.budgets,
    required this.onAdd,
    required this.onEdit,
  });

  final List<Transaction> transactions;
  final List<Budget> budgets;
  final Future<void> Function() onAdd;
  final Future<void> Function(Budget?) onEdit;

  @override
  Widget build(BuildContext context) {
    if (budgets.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'No budgets yet.',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            'Set a monthly limit per category — shown against '
            'what you have spent.',
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Add budget'),
            onPressed: onAdd,
          ),
        ],
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: budgets.length + 1,
      itemBuilder: (context, index) {
        if (index == budgets.length) {
          return Padding(
            padding: const EdgeInsets.only(top: 12),
            child: OutlinedButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Add budget'),
              onPressed: onAdd,
            ),
          );
        }
        final budget = budgets[index];
        final spent = transactions
            .where((t) => t.isExpense && t.category == budget.category)
            .fold(0, (sum, t) => sum + t.amountCents);
        final over = spent > budget.limitCents;
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      budget.category,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.edit),
                      tooltip: 'Edit budget',
                      onPressed: () => onEdit(budget),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: (spent / budget.limitCents).clamp(0.0, 1.0),
                  color: over ? Colors.redAccent : null,
                  minHeight: 8,
                  borderRadius: BorderRadius.all(Radius.circular(4)),
                ),
                const SizedBox(height: 6),
                Text(
                  'Spent ${formatMoneyUnsigned(spent)} of '
                  '${formatMoneyUnsigned(budget.limitCents)}',
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Bottom-sheet budget form: category dropdown + ₹ limit.
class BudgetSheet extends StatefulWidget {
  const BudgetSheet({super.key, this.existing});

  final Budget? existing;

  @override
  State<BudgetSheet> createState() => _BudgetSheetState();
}

class _BudgetSheetState extends State<BudgetSheet> {
  final _amount = TextEditingController();
  String _category = 'Food';
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.existing != null) {
      _category = widget.existing!.category;
      _amount.text = (widget.existing!.limitCents / 100).toString();
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _submit() {
    final cents = parseAmountToCents(_amount.text);
    if (cents == null) {
      setState(() => _error = 'Enter a limit, e.g. 3000.');
      return;
    }
    Navigator.pop(
      context,
      Budget(category: _category, limitCents: cents),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.existing == null ? 'Add budget' : 'Edit budget',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            _labeledDropdown<String>(
              label: 'Category',
              value: _category,
              items: FinanceCatalog.categories,
              onChanged: (value) => setState(() => _category = value),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amount,
              decoration: const InputDecoration(
                labelText: 'Monthly limit',
                prefixText: '₹ ',
                border: OutlineInputBorder(),
              ),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!, style: const TextStyle(color: Colors.redAccent)),
              ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _submit,
              child: Text(widget.existing == null ? 'Add' : 'Save'),
            ),
          ],
        ),
      ),
    );
  }
}
class InsightsPage extends StatelessWidget {
  const InsightsPage({
    super.key,
    required this.transactions,
    required this.income,
    required this.expense,
  });

  final List<Transaction> transactions;
  final int income;
  final int expense;

  @override
  Widget build(BuildContext context) {
    if (transactions.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('Add transactions to see insights.'),
        ),
      );
    }
    final savingsRate = income == 0 ? 0.0 : (income - expense) / income;
    final byCategory = <String, int>{};
    for (final t in transactions.where((t) => t.isExpense)) {
      byCategory[t.category] = (byCategory[t.category] ?? 0) + t.amountCents;
    }
    final entries = byCategory.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    Transaction? largest;
    for (final t in transactions.where((t) => t.isExpense)) {
      if (largest == null || t.amountCents > largest.amountCents) largest = t;
    }
    final byPayment = <String, int>{};
    for (final t in transactions) {
      byPayment[t.paymentMode] =
          (byPayment[t.paymentMode] ?? 0) + t.amountCents;
    }
    final facts = <(String, String)>[
      ('Savings rate', '${(savingsRate * 100).toStringAsFixed(1)}%'),
      ('Top expense', entries.isEmpty ? '—' : entries.first.key),
      ('Average daily spend', formatMoneyUnsigned(expense ~/ 31)),
      ('Transactions', '${transactions.length}'),
      (
        'Largest expense',
        largest == null
            ? '—'
            : '${largest.displayTitle} '
                '(${formatMoneyUnsigned(largest.amountCents)})',
      ),
      (
        'Recurring',
        '${transactions.where((t) => t.isRecurring).length}',
      ),
      (
        'Payment modes',
        byPayment.entries
            .map((e) => '${e.key}: ${formatMoneyUnsigned(e.value)}')
            .join(' · '),
      ),
    ];
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Insights',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        for (final (label, value) in facts)
          Card(
            child: ListTile(
              title: Text(label),
              trailing: Text(
                value,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
      ],
    );
  }
}

/// Dropdown picker with a visible label, 48dp tall.
Widget _labeledDropdown<T>({
  required String label,
  required T value,
  required List<T> items,
  required ValueChanged<T> onChanged,
}) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
      DropdownButton<T>(
        value: value,
        isExpanded: true,
        items: items
            .map((item) => DropdownMenuItem(
                  value: item,
                  child: Text(
                    '$item',
                    overflow: TextOverflow.ellipsis,
                  ),
                ))
            .toList(),
        onChanged: (selected) {
          if (selected != null) onChanged(selected);
        },
      ),
    ],
  );
}

/// Bottom-sheet entry form: dropdown-driven, ₹ amounts, suggested
/// accounts / categories / notes, quick-amount chips.
class AddTransactionSheet extends StatefulWidget {
  const AddTransactionSheet({super.key, this.existing});

  /// When editing, the form opens pre-filled and keeps the same id.
  final Transaction? existing;

  @override
  State<AddTransactionSheet> createState() => _AddTransactionSheetState();
}

class _AddTransactionSheetState extends State<AddTransactionSheet> {
  static const _newAccount = '+ New account';

  final _note = TextEditingController();
  final _amount = TextEditingController();
  final _newAccountName = TextEditingController();
  TxType _type = TxType.expense;
  String _from = FinanceCatalog.hdfc;
  String _to = FinanceCatalog.expenseSink;
  String _category = 'Food';
  String _subCategory = 'Daily Food';
  String _spentFor = 'Self';
  String _paymentMode = 'UPI';
  NeedWant _needOrWant = NeedWant.need;
  bool _isRecurring = false;
  DateTime _date = DateTime.now();
  String? _error;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    if (existing != null) {
      _note.text = existing.note;
      _amount.text = (existing.amountCents / 100).toString();
      _type = existing.type;
      _from = existing.fromAccount;
      _to = existing.toAccount;
      _category = existing.category;
      _subCategory = existing.subCategory;
      _spentFor = existing.spentFor;
      _paymentMode = existing.paymentMode;
      _needOrWant = existing.needOrWant;
      _isRecurring = existing.isRecurring;
      _date = existing.date;
    }
  }

  @override
  void dispose() {
    _note.dispose();
    _amount.dispose();
    _newAccountName.dispose();
    super.dispose();
  }

  bool get _fromIsNew => _from == _newAccount;
  bool get _toIsNew => _to == _newAccount;

  void _setType(TxType type) {
    setState(() {
      _type = type;
      if (type == TxType.expense) {
        _to = FinanceCatalog.expenseSink;
      } else if (type == TxType.income && _to == FinanceCatalog.expenseSink) {
        _to = FinanceCatalog.hdfc;
      }
    });
  }

  String _resolveAccount(String value, bool isNew) =>
      isNew ? _newAccountName.text.trim() : value;

  void _submit() {
    final cents = parseAmountToCents(_amount.text);
    final from = _resolveAccount(_from, _fromIsNew);
    final to = _resolveAccount(_to, _toIsNew);
    if (cents == null || from.isEmpty || to.isEmpty) {
      setState(() => _error =
          'Enter an amount, and choose (or name) both accounts.');
      return;
    }
    Navigator.pop(
      context,
      Transaction(
        id: widget.existing?.id ??
            'new-${DateTime.now().millisecondsSinceEpoch}',
        date: _date,
        amountCents: cents,
        note: _note.text.trim(),
        fromAccount: from,
        toAccount: to,
        category: _category,
        subCategory: _subCategory,
        spentFor: _spentFor,
        type: _type,
        paymentMode: _paymentMode,
        needOrWant: _type == TxType.expense ? _needOrWant : NeedWant.none,
        isRecurring: _isRecurring,
      ),
    );
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _date = picked);
  }

  @override
  Widget build(BuildContext context) {
    final accountItems = <String>[...FinanceCatalog.accounts, _newAccount];
    final subCategories = FinanceCatalog.subCategoriesFor(_category);
    final suggestions = FinanceCatalog.notesFor(_category);
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.existing == null ? 'Add transaction' : 'Edit transaction',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                for (final type in [
                  TxType.expense,
                  TxType.income,
                  TxType.transfer,
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(type.label),
                      selected: _type == type,
                      onSelected: (_) => _setType(type),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              decoration: const InputDecoration(
                labelText: 'Note',
                hintText: 'e.g. Office lunch',
                border: OutlineInputBorder(),
              ),
            ),
            if (suggestions.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final suggestion in suggestions)
                    ChoiceChip(
                      label: Text(suggestion),
                      selected: false,
                      onSelected: (_) => setState(() => _note.text = suggestion),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _amount,
              decoration: const InputDecoration(
                labelText: 'Amount',
                prefixText: '₹ ',
                border: OutlineInputBorder(),
              ),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final quick in FinanceCatalog.quickAmounts)
                  ChoiceChip(
                    label: Text(formatMoneyUnsigned(quick)),
                    selected: false,
                    onSelected: (_) => setState(
                      () => _amount.text = (quick / 100).toString(),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            ElevatedButton(
              onPressed: _pickDate,
              child: Text('Date: ${formatDate(_date)}'),
            ),
            const SizedBox(height: 12),
            _labeledDropdown<String>(
              label: 'From account',
              value: _from,
              items: accountItems,
              onChanged: (value) => setState(() => _from = value),
            ),
            if (_fromIsNew)
              TextField(
                controller: _newAccountName,
                decoration: const InputDecoration(
                  labelText: 'New account name',
                  border: OutlineInputBorder(),
                ),
              ),
            const SizedBox(height: 8),
            _labeledDropdown<String>(
              label: 'To account',
              value: _to,
              items: accountItems,
              onChanged: (value) => setState(() => _to = value),
            ),
            if (_toIsNew)
              TextField(
                controller: _newAccountName,
                decoration: const InputDecoration(
                  labelText: 'New account name',
                  border: OutlineInputBorder(),
                ),
              ),
            const SizedBox(height: 8),
            _labeledDropdown<String>(
              label: 'Category',
              value: _category,
              items: FinanceCatalog.categories,
              onChanged: (value) {
                setState(() {
                  _category = value;
                  _subCategory = FinanceCatalog.subCategoriesFor(value).first;
                });
              },
            ),
            const SizedBox(height: 8),
            _labeledDropdown<String>(
              label: 'Sub-category',
              value: _subCategory,
              items: subCategories,
              onChanged: (value) => setState(() => _subCategory = value),
            ),
            const SizedBox(height: 8),
            _labeledDropdown<String>(
              label: 'Spent for',
              value: _spentFor,
              items: FinanceCatalog.spentFor,
              onChanged: (value) => setState(() => _spentFor = value),
            ),
            const SizedBox(height: 8),
            _labeledDropdown<String>(
              label: 'Payment mode',
              value: _paymentMode,
              items: FinanceCatalog.paymentModes,
              onChanged: (value) => setState(() => _paymentMode = value),
            ),
            if (_type == TxType.expense) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  for (final need in [
                    NeedWant.need,
                    NeedWant.want,
                    NeedWant.obligation,
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(need.label),
                        selected: _needOrWant == need,
                        onSelected: (_) => setState(() => _needOrWant = need),
                      ),
                    ),
                ],
              ),
            ],
            SwitchListTile(
              title: const Text('Recurring'),
              value: _isRecurring,
              onChanged: (value) => setState(() => _isRecurring = value),
            ),
            if (_error != null)
              Text(_error!, style: const TextStyle(color: Colors.redAccent)),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _submit,
              child: Text(widget.existing == null ? 'Add' : 'Save'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Setup: Google Sheet config plus import / sample-data actions.
/// Sheets are created clean — headers only, never seeded rows.
class SetupPage extends StatefulWidget {
  const SetupPage({
    super.key,
    required this.onSaved,
    required this.onImport,
    required this.onSample,
  });

  final Future<void> Function() onSaved;
  final Future<void> Function() onImport;
  final Future<void> Function() onSample;

  @override
  State<SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends State<SetupPage> {
  final _url = TextEditingController();
  String? _credentialsJson;
  String _pickedName = '';
  String? _status;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadStored();
  }

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _loadStored() async {
    try {
      final config = await SecureSheetStore().read();
      if (config != null && mounted) {
        setState(() {
          _url.text = config.spreadsheetId;
          _credentialsJson = config.credentialsJson;
        });
      }
    } catch (_) {
      // Secure storage unavailable (e.g. widget tests): stay unconfigured.
    }
  }

  Future<void> _pickJson() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (files.isEmpty) return;
    final file = files.first;
    try {
      final text = utf8.decode(await File(file.path!).readAsBytes());
      final decoded = jsonDecode(text);
      if (decoded is! Map ||
          decoded['type'] != 'service_account' ||
          decoded['private_key'] is! String ||
          decoded['client_email'] is! String) {
        setState(() => _status = 'Not a service-account JSON.');
        return;
      }
      setState(() {
        _credentialsJson = text;
        _pickedName = file.name;
        _status = null;
      });
    } catch (error) {
      setState(() => _status = 'Could not read JSON: $error');
    }
  }

  Future<void> _checkAndCreate() async {
    final id = SheetConfig.parseSpreadsheetId(_url.text);
    if (id.isEmpty) {
      setState(() => _status = 'Paste a Google Sheet URL or ID first.');
      return;
    }
    if (_credentialsJson == null) {
      setState(() => _status = 'Upload the service-account JSON first.');
      return;
    }
    setState(() => _busy = true);
    try {
      final repository = GoogleSheetsRepository(
        spreadsheetId: id,
        credentialsJson: _credentialsJson!,
      );
      final usedId = await repository.ensureSheet();
      await SecureSheetStore().write(
        SheetConfig(spreadsheetId: usedId, credentialsJson: _credentialsJson!),
      );
      if (mounted) {
        setState(() => _status = 'Sheet ready: $usedId');
      }
      await widget.onSaved();
    } catch (error) {
      if (mounted) setState(() => _status = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _clear() async {
    await SecureSheetStore().clear();
    setState(() {
      _url.clear();
      _credentialsJson = null;
      _pickedName = '';
      _status = 'Configuration cleared.';
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Google Sheets setup',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _url,
          decoration: const InputDecoration(
            labelText: 'Spreadsheet URL or ID',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          _pickedName.isEmpty
              ? 'No JSON uploaded yet.'
              : 'Uploaded: $_pickedName',
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          icon: const Icon(Icons.upload_file),
          label: const Text('Upload service-account JSON'),
          onPressed: _busy ? null : _pickJson,
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _busy ? null : _checkAndCreate,
          child: const Text('Check / create sheet'),
        ),
        const SizedBox(height: 12),
        TextButton(
          onPressed: _busy ? null : _clear,
          child: const Text('Clear configuration'),
        ),
        if (_status != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(_status!),
          ),
        const SizedBox(height: 24),
        const Text(
          'Data',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          icon: const Icon(Icons.file_upload),
          label: const Text('Import Excel (.xlsx) / CSV'),
          onPressed: widget.onImport,
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: widget.onSample,
          child: const Text('Load sample data (demo only)'),
        ),
        const SizedBox(height: 12),
        const Text(
          'Import reads the Transactions sheet from a file and appends '
          'the rows. Sheets are created clean — tabs and headers only, '
          'never seeded with sample rows. The JSON stays on this device '
          'only.',
        ),
      ],
    );
  }
}
