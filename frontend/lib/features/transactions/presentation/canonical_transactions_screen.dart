import 'package:flutter/material.dart';
import '../../../core/money/money.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../l10n/app_localizations.dart';
import '../domain/canonical_transaction_model.dart';

class CanonicalTransactionsScreen extends StatefulWidget {
  final List<CanonicalTransactionModel> transactions;
  final bool isLoading;
  final VoidCallback onRunReconciliation;
  final Function(CanonicalTransactionModel tx) onTransactionTap;
  final VoidCallback? onBack;
  final VoidCallback? onAddTransaction;
  final VoidCallback? onImportStatement;

  const CanonicalTransactionsScreen({
    super.key,
    required this.transactions,
    this.isLoading = false,
    required this.onRunReconciliation,
    required this.onTransactionTap,
    this.onBack,
    this.onAddTransaction,
    this.onImportStatement,
  });

  @override
  State<CanonicalTransactionsScreen> createState() => _CanonicalTransactionsScreenState();
}

class _CanonicalTransactionsScreenState extends State<CanonicalTransactionsScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String _activeFilter = 'ALL'; // ALL, MONEY_IN, MONEY_OUT, RECONCILED, NEEDS_REVIEW

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<CanonicalTransactionModel> _applyFilters() {
    final q = _searchQuery.trim().toLowerCase();
    return widget.transactions.where((tx) {
      if (_activeFilter == 'MONEY_IN') {
        if (tx.transactionType != 'MONEY_IN' && tx.transactionType != 'CREDIT') return false;
      } else if (_activeFilter == 'MONEY_OUT') {
        if (tx.transactionType != 'MONEY_OUT' && tx.transactionType != 'DEBIT') return false;
      } else if (_activeFilter == 'RECONCILED') {
        if (tx.reconciliationStatus != 'RECONCILED') return false;
      } else if (_activeFilter == 'NEEDS_REVIEW') {
        if (tx.reconciliationStatus != 'REQUIRES_REVIEW' && tx.reconciliationStatus != 'UNRESOLVED') {
          return false;
        }
      }

      if (q.isEmpty) return true;
      final cp = (tx.counterpartyName ?? '').toLowerCase();
      final desc = (tx.description ?? '').toLowerCase();
      final mode = tx.paymentMode.toLowerCase();
      final ref = (tx.transactionReference ?? '').toLowerCase();
      return cp.contains(q) || desc.contains(q) || mode.contains(q) || ref.contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final filtered = _applyFilters();

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n?.passbookAndTransactions ?? 'Passbook & Transactions'),
        leading: IconButton(
          icon: const Icon(AppIcons.arrowBack),
          tooltip: l10n?.back ?? 'Back',
          onPressed: widget.onBack ?? () => Navigator.of(context).maybePop(),
        ),
        actions: [
          if (widget.onImportStatement != null)
            IconButton(
              icon: const Icon(Icons.file_upload_outlined),
              tooltip: l10n?.importStatement ?? 'Import Statement',
              onPressed: widget.onImportStatement,
            ),
          IconButton(
            icon: const Icon(AppIcons.refresh),
            tooltip: l10n?.runReconciliationPass ?? 'Run Reconciliation Pass',
            onPressed: widget.onRunReconciliation,
          ),
        ],
      ),
      body: widget.isLoading
          ? const Center(child: CircularProgressIndicator())
          : widget.transactions.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24.0),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(32.0),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: const BoxDecoration(
                                color: AppColors.lightLavender,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                AppIcons.transactions,
                                size: 40,
                                color: AppColors.primaryPurple,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              l10n?.noCanonicalTransactions ?? 'No Canonical Transactions Yet',
                              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              l10n?.noCanonicalTransactionsDesc ?? 'Add financial evidence or reconcile captured receipts to build your private canonical ledger.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 13, height: 1.4),
                            ),
                            const SizedBox(height: 24),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              alignment: WrapAlignment.center,
                              children: [
                                if (widget.onAddTransaction != null)
                                  ElevatedButton.icon(
                                    icon: const Icon(Icons.add),
                                    label: Text(l10n?.addEntry ?? 'Add Entry'),
                                    onPressed: widget.onAddTransaction,
                                  ),
                                if (widget.onImportStatement != null)
                                  OutlinedButton.icon(
                                    icon: const Icon(Icons.file_upload_outlined),
                                    label: Text(l10n?.importStatement ?? 'Import Statement'),
                                    onPressed: widget.onImportStatement,
                                  ),
                                TextButton.icon(
                                  icon: const Icon(AppIcons.refresh),
                                  label: Text(l10n?.runReconciliationPass ?? 'Run Reconciliation'),
                                  onPressed: widget.onRunReconciliation,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                )
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                      child: TextField(
                        controller: _searchController,
                        decoration: InputDecoration(
                          hintText: 'Search party, mode, reference...',
                          prefixIcon: const Icon(Icons.search, size: 20),
                          suffixIcon: _searchQuery.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear, size: 18),
                                  tooltip: 'Clear search',
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() => _searchQuery = '');
                                  },
                                )
                              : null,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onChanged: (val) => setState(() => _searchQuery = val),
                      ),
                    ),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                      child: Row(
                        children: [
                          for (final opt in const [
                            ('ALL', 'All'),
                            ('MONEY_IN', 'Money In'),
                            ('MONEY_OUT', 'Money Out'),
                            ('RECONCILED', 'Reconciled'),
                            ('NEEDS_REVIEW', 'Needs Review'),
                          ])
                            Padding(
                              padding: const EdgeInsets.only(right: 8.0),
                              child: ChoiceChip(
                                label: Text(opt.$2, style: const TextStyle(fontSize: 12)),
                                selected: _activeFilter == opt.$1,
                                onSelected: (_) => setState(() => _activeFilter = opt.$1),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: filtered.isEmpty
                          ? Center(
                              child: Text(
                                'No transactions match your search or filter.',
                                style: const TextStyle(color: AppColors.lightTextMuted),
                              ),
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.all(16),
                              itemCount: filtered.length,
                              separatorBuilder: (_, __) => const SizedBox(height: 10),
                              itemBuilder: (context, index) {
                                final tx = filtered[index];
                          final isCredit = tx.transactionType == 'MONEY_IN' ||
                              tx.transactionType == 'CREDIT';
                          final status = tx.reconciliationStatus;

                          Color statusColor = AppColors.lightTextMuted;
                          String statusText =
                              l10n?.unresolvedStatus ?? 'Unresolved';
                          if (status == 'RECONCILED') {
                            statusColor = AppColors.success;
                            statusText =
                                '✓ ${l10n?.reconciledStatus ?? 'Reconciled'}';
                          } else if (status == 'REQUIRES_REVIEW') {
                            statusColor = AppColors.warning;
                            statusText =
                                l10n?.needsReviewStatus ?? 'Needs Review';
                          }

                          final formattedAmt = tx.amount != null
                              ? '${isCredit ? "+" : "-"} ${Money.formatInr(Money.parseInrToPaise(tx.amount!))}'
                              : null;

                          return Card(
                            child: ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 8),
                              onTap: () => widget.onTransactionTap(tx),
                              leading: Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: isCredit
                                      ? AppColors.successLight
                                      : AppColors.errorLight,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  isCredit ? AppIcons.inflow : AppIcons.outflow,
                                  color: isCredit
                                      ? AppColors.success
                                      : AppColors.error,
                                  size: 20,
                                ),
                              ),
                              title: Text(
                                tx.counterpartyName ??
                                    tx.description ??
                                    'Canonical Transaction',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14),
                              ),
                              subtitle: Padding(
                                padding: const EdgeInsets.only(top: 4.0),
                                child: Text(
                                  '${l10n?.paymentMethod ?? 'Method'}: ${tx.paymentMode} • ${l10n?.state ?? 'Status'}: $statusText',
                                  style: TextStyle(
                                      fontSize: 12, color: statusColor),
                                ),
                              ),
                              trailing: formattedAmt != null
                                  ? Text(
                                      formattedAmt,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 15,
                                        letterSpacing: -0.3,
                                        color: isCredit
                                            ? AppColors.success
                                            : AppColors.error,
                                      ),
                                    )
                                  : null,
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
      floatingActionButton: widget.onAddTransaction != null
          ? FloatingActionButton(
              tooltip: l10n?.addEntry ?? 'Add Entry',
              onPressed: widget.onAddTransaction,
              child: const Icon(Icons.add),
            )
          : null,
    );
  }
}
