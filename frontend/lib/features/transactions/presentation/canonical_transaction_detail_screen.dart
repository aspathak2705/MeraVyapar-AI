import 'package:flutter/material.dart';
import '../../../core/money/money.dart';
import '../../../core/theme/app_colors.dart';
import '../../../l10n/app_localizations.dart';
import '../domain/canonical_transaction_model.dart';
import '../domain/category_engine.dart';

class CanonicalTransactionDetailScreen extends StatelessWidget {
  final CanonicalTransactionModel transaction;
  final VoidCallback? onBack;
  final Future<void> Function(
    String normalizedName,
    String assignedCategory,
    bool applyToHistorical,
  )? onCorrectCategory;

  const CanonicalTransactionDetailScreen({
    super.key,
    required this.transaction,
    this.onBack,
    this.onCorrectCategory,
  });

  void _showCategoryCorrectionDialog(BuildContext context, String currentCategory) {
    final partyCtrl = TextEditingController(
      text: transaction.counterpartyName ?? 'Unknown',
    );
    String selectedCategory = CategoryEngine.availableCategories.contains(currentCategory)
        ? currentCategory
        : 'OTHER_EXPENSE';
    bool applyToHistorical = true;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Correct Category & Party'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: partyCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Counterparty / Merchant Name',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: selectedCategory,
                  decoration: const InputDecoration(
                    labelText: 'Category',
                    border: OutlineInputBorder(),
                  ),
                  items: CategoryEngine.availableCategories
                      .map((cat) => DropdownMenuItem(
                            value: cat,
                            child: Text(cat.replaceAll('_', ' ')),
                          ))
                      .toList(),
                  onChanged: (val) {
                    if (val != null) setDialogState(() => selectedCategory = val);
                  },
                ),
                const SizedBox(height: 10),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: applyToHistorical,
                  onChanged: (v) => setDialogState(() => applyToHistorical = v ?? true),
                  title: const Text(
                    'Apply to past entries from this party',
                    style: TextStyle(fontSize: 13),
                  ),
                  subtitle: const Text(
                    'Amounts and dates remain untouched.',
                    style: TextStyle(fontSize: 11),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                final cleanName = partyCtrl.text.trim();
                if (cleanName.isEmpty) return;
                Navigator.of(ctx).pop();
                await onCorrectCategory?.call(cleanName, selectedCategory, applyToHistorical);
              },
              child: const Text('Save Correction'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isMoneyIn = transaction.transactionType == 'MONEY_IN' || transaction.transactionType == 'CREDIT';
    final status = transaction.reconciliationStatus;
    final formattedAmt = transaction.amount != null
        ? '${isMoneyIn ? "+" : "-"} ${Money.formatInr(Money.parseInrToPaise(transaction.amount!))}'
        : null;

    final isReconciled = status == 'RECONCILED';
    final statusText = isReconciled
        ? (l10n?.reconciledStatus ?? 'Reconciled')
        : (status == 'REQUIRES_REVIEW' ? (l10n?.needsReviewStatus ?? 'Needs Review') : (l10n?.unresolvedStatus ?? status));

    final catResult = CategoryEngine.categorize(
      merchant: transaction.counterpartyName,
      description: transaction.description,
    );

    final tierDisplay = catResult.tier == 'TIER_1_ALIAS'
        ? 'Deterministic Merchant Alias'
        : (catResult.tier == 'TIER_2_NARRATION'
            ? 'Narration Pattern Match'
            : (catResult.tier == 'TIER_3_STATISTICAL'
                ? 'Statistical Token Association'
                : 'Safe General Default'));

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n?.transactionDetailProvenance ?? 'Transaction Detail & Provenance'),
        leading: onBack != null
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                tooltip: l10n?.back ?? 'Back',
                onPressed: onBack,
              )
            : null,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. Core Transaction Summary Card
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: const BorderSide(color: AppColors.lightBorder),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(20.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              transaction.counterpartyName ?? (l10n?.counterparty ?? 'Canonical Record'),
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: AppColors.lightTextPrimary,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: isReconciled
                                  ? AppColors.successLight
                                  : AppColors.warningLight,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              statusText,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: isReconciled
                                    ? AppColors.success
                                    : AppColors.warning,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (formattedAmt != null)
                        Text(
                          formattedAmt,
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.5,
                            color: isMoneyIn ? AppColors.success : AppColors.error,
                          ),
                        ),
                      const SizedBox(height: 12),
                      Text(
                        '${l10n?.paymentMethod ?? 'Payment Mode'}: ${transaction.paymentMode}',
                        style: const TextStyle(color: AppColors.lightTextSecondary, fontSize: 13),
                      ),
                      if (transaction.occurredAt != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Timestamp: ${transaction.occurredAt}',
                          style: const TextStyle(color: AppColors.lightTextSecondary, fontSize: 13),
                        ),
                      ],
                      if (transaction.transactionReference != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          '${l10n?.reference ?? 'Reference'}: ${transaction.transactionReference}',
                          style: const TextStyle(color: AppColors.lightTextSecondary, fontSize: 13),
                        ),
                      ],
                      if (transaction.description != null && transaction.description!.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Description: ${transaction.description}',
                          style: const TextStyle(color: AppColors.lightTextSecondary, fontSize: 13),
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 16),

              // 2. CategoryLite Intelligence Card
              Card(
                elevation: 0,
                color: AppColors.subtleLavender,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: const BorderSide(color: AppColors.lightBorder),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.category_rounded, size: 18, color: AppColors.primaryPurple),
                              SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  'Category Intelligence',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.primaryPurple,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppColors.lightLavender,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '${(catResult.confidence * 100).toInt()}% Confidence',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: AppColors.primaryPurple,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 10,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: AppColors.primaryPurple,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              catResult.category.replaceAll('_', ' '),
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          Text(
                            tierDisplay,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.lightTextSecondary,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        catResult.explanation,
                        style: const TextStyle(fontSize: 12, color: AppColors.lightTextSecondary),
                      ),
                      if (onCorrectCategory != null) ...[
                        const SizedBox(height: 10),
                        Align(
                          alignment: Alignment.centerRight,
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.edit_outlined, size: 15),
                            label: const Text('Correct Category / Party', style: TextStyle(fontSize: 12)),
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              minimumSize: const Size(0, 34),
                            ),
                            onPressed: () => _showCategoryCorrectionDialog(context, catResult.category),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 24),

              // 3. Evidence Provenance Chain
              Text(
                l10n?.evidenceProvenanceChain ?? 'Evidence Provenance Chain',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.lightTextPrimary),
              ),
              const SizedBox(height: 8),
              const Text(
                'Canonical transactions map directly to underlying evidence candidates without overwriting original records.',
                style: TextStyle(fontSize: 13, color: AppColors.lightTextSecondary),
              ),
              const SizedBox(height: 16),
              if (transaction.candidateLinks.isEmpty)
                const Text('No candidate links recorded.', style: TextStyle(color: AppColors.lightTextMuted))
              else
                ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: transaction.candidateLinks.length,
                  itemBuilder: (context, index) {
                    final link = transaction.candidateLinks[index];
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: const Icon(Icons.link, color: AppColors.info),
                        title: Text('Candidate ID: ${link.transactionCandidateId}'),
                        subtitle: Text('Relationship: ${link.relationshipType} • Linked By: ${link.linkedBy}'),
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}
