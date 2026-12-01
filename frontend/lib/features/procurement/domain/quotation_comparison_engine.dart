import '../domain/procurement_models.dart';
import 'procurement_learning_engine.dart';
import 'mandi_reference_service.dart';
import 'product_matching_engine.dart';

class QuotationComparisonItem {
  final SupplierQuotationModel quotation;
  final bool isLowestPrice;
  final bool isFastestDelivery;
  final bool isSpecificationMatch;
  final bool isUnitCompatible;
  final bool isIncomplete;
  final double utilityScore;
  final List<String> advantages;
  final List<String> warnings;
  final MandiPriceComparison? mandiComparison;
  final ProductMatchResult? productMatch;

  const QuotationComparisonItem({
    required this.quotation,
    required this.isLowestPrice,
    required this.isFastestDelivery,
    this.isSpecificationMatch = true,
    this.isUnitCompatible = true,
    this.isIncomplete = false,
    this.utilityScore = 0.0,
    required this.advantages,
    required this.warnings,
    this.mandiComparison,
    this.productMatch,
  });
}

class QuotationComparisonResult {
  final List<QuotationComparisonItem> items;
  final String? recommendedQuotationId;
  final String recommendationReason;
  final String? lowestPriceQuotationId;
  final String? fastestDeliveryQuotationId;
  final bool hasIncompatibleUnits;
  final bool hasConflictingSpecs;
  final ProcurementLearningPreferenceModel? appliedPreferences;
  final MandiPriceComparison? primaryMandiReference;

  const QuotationComparisonResult({
    required this.items,
    this.recommendedQuotationId,
    required this.recommendationReason,
    this.lowestPriceQuotationId,
    this.fastestDeliveryQuotationId,
    this.hasIncompatibleUnits = false,
    this.hasConflictingSpecs = false,
    this.appliedPreferences,
    this.primaryMandiReference,
  });
}

/// Deterministic on-device engine for multi-attribute supplier quote comparison.
class QuotationComparisonEngine {
  /// Canonical unit equivalence dictionary
  static final Map<String, String> _unitEquivalences = {
    'kg': 'kg',
    'kgs': 'kg',
    'kilogram': 'kg',
    'kilograms': 'kg',
    'kilo': 'kg',
    'g': 'g',
    'gm': 'g',
    'gms': 'g',
    'gram': 'g',
    'grams': 'g',
    'ton': 'ton',
    'tons': 'ton',
    'tonne': 'ton',
    'tonnes': 'ton',
    'mt': 'ton',
    'pc': 'pc',
    'pcs': 'pc',
    'piece': 'pc',
    'pieces': 'pc',
    'nos': 'pc',
    'no': 'pc',
    'unit': 'pc',
    'units': 'pc',
    'ltr': 'ltr',
    'litre': 'ltr',
    'litres': 'ltr',
    'liter': 'ltr',
    'liters': 'ltr',
    'l': 'ltr',
    'm': 'm',
    'meter': 'm',
    'meters': 'm',
    'metre': 'm',
    'metres': 'm',
    'box': 'box',
    'boxes': 'box',
    'pkt': 'box',
    'packet': 'box',
    'packets': 'box',
  };

  /// Normalize raw unit strings to canonical base unit
  static String normalizeUnit(String unit) {
    final clean = unit.trim().toLowerCase();
    return _unitEquivalences[clean] ?? clean;
  }

  /// Compare 2 or more quotations for the same purchase request.
  static QuotationComparisonResult compare(
    List<SupplierQuotationModel> quotes, {
    String? productName,
    String? requiredUnit,
    String? requiredSpecification,
    double? requiredQuantity,
    Map<String, SupplierMemoryModel>? supplierMemories,
    ProcurementLearningPreferenceModel? learningPreferences,
  }) {
    if (quotes.isEmpty) {
      return const QuotationComparisonResult(
        items: [],
        recommendationReason: 'No quotations available for comparison.',
      );
    }

    // 1. Detect unit compatibility with canonical normalization
    final firstUnit = normalizeUnit(requiredUnit ?? quotes.first.unit);
    final unitMismatchExists = quotes.any((q) => normalizeUnit(q.unit) != firstUnit);

    // 2. Detect specification conflicts
    final firstSpec = (requiredSpecification ?? quotes.first.specification ?? '').trim().toLowerCase();
    final specConflictExists = requiredSpecification != null &&
        requiredSpecification.trim().isNotEmpty &&
        quotes.any((q) =>
            q.specification != null &&
            q.specification!.trim().isNotEmpty &&
            !q.specification!.trim().toLowerCase().contains(firstSpec));

    if (quotes.length == 1) {
      final q = quotes.first;
      final warnings = <String>[];
      final advantages = <String>['Single available quotation'];

      final mem = supplierMemories?[q.supplierId];
      if (mem != null && mem.hasHistory) {
        advantages.add('Verified track record: ${mem.totalOrdersCompleted} completed orders');
        if (mem.hasQualityIssues) {
          warnings.add('Supplier Memory: ${mem.defectIncidents} past defect/rejection reported');
        }
      } else {
        warnings.add('No purchase history available with this supplier');
      }

      if (q.freightMinorUnits == 0) warnings.add('Freight charges not explicitly itemized');
      if (q.validUntil == null || q.validUntil!.isEmpty) warnings.add('Validity period unstated');
      if (q.specification == null || q.specification!.isEmpty) warnings.add('Specification details unverified');

      MandiPriceComparison? mandiComp;
      ProductMatchResult? prodMatch;
      if (productName != null) {
        final unitPrice = q.quantity > 0 ? (q.totalLandedCostInr / q.quantity) : q.totalLandedCostInr;
        prodMatch = ProductMatchingEngine.matchProducts(
          productA: productName,
          productB: q.specification ?? productName,
          unitA: requiredUnit,
          unitB: q.unit,
        );
        mandiComp = MandiReferenceService.comparePrice(
          productName: productName,
          quotationPrice: unitPrice,
          quotationUnit: q.unit,
        );
        if (mandiComp != null) {
          advantages.add('Mandi Benchmark: ${mandiComp.explanation}');
        }
      }

      final isIncomplete = warnings.isNotEmpty;

      return QuotationComparisonResult(
        items: [
          QuotationComparisonItem(
            quotation: q,
            isLowestPrice: true,
            isFastestDelivery: true,
            isSpecificationMatch: true,
            isUnitCompatible: true,
            isIncomplete: isIncomplete,
            advantages: advantages,
            warnings: warnings,
            mandiComparison: mandiComp,
            productMatch: prodMatch,
          ),
        ],
        recommendedQuotationId: q.id,
        recommendationReason: 'Only one quotation submitted.',
        lowestPriceQuotationId: q.id,
        fastestDeliveryQuotationId: q.id,
        hasIncompatibleUnits: false,
        hasConflictingSpecs: false,
        primaryMandiReference: mandiComp,
      );
    }

    // Determine minimum landed cost and fastest delivery days among unit-compatible quotes
    bool qtyMatches(SupplierQuotationModel q) =>
        requiredQuantity == null || (q.quantity - requiredQuantity).abs() < 1e-6;

    // Only quotes with the requested unit AND quantity are directly price-comparable.
    var comparableQuotes = quotes
        .where((q) => normalizeUnit(q.unit) == firstUnit && qtyMatches(q))
        .toList();
    if (comparableQuotes.isEmpty) {
      comparableQuotes = unitMismatchExists
          ? quotes.where((q) => normalizeUnit(q.unit) == firstUnit).toList()
          : quotes;
    }

    final minCost = comparableQuotes.isNotEmpty
        ? comparableQuotes.map((q) => q.totalLandedCostMinorUnits).reduce((a, b) => a < b ? a : b)
        : quotes.map((q) => q.totalLandedCostMinorUnits).reduce((a, b) => a < b ? a : b);

    final minDelivery = quotes.map((q) => q.deliveryDays).reduce((a, b) => a < b ? a : b);

    final comparedItems = <QuotationComparisonItem>[];
    String? lowestPriceId;
    String? fastestDeliveryId;

    for (final q in quotes) {
      final isUnitOk = normalizeUnit(q.unit) == firstUnit;
      final isLowest = isUnitOk && qtyMatches(q) && (q.totalLandedCostMinorUnits == minCost);
      final isFastest = q.deliveryDays == minDelivery;

      if (isLowest && lowestPriceId == null) lowestPriceId = q.id;
      if (isFastest && fastestDeliveryId == null) fastestDeliveryId = q.id;

      final advantages = <String>[];
      final warnings = <String>[];

      // Supplier Memory integration
      final mem = supplierMemories?[q.supplierId];
      if (mem != null && mem.hasHistory) {
        if (mem.onTimeDeliveries > 0) {
          advantages.add('Verified Supplier: ${mem.onTimeRatePercent.toInt()}% on-time across ${mem.totalOrdersCompleted} past orders');
        }
        if (mem.delayedDeliveries > 0) {
          warnings.add('Historical delay: ${mem.delayedDeliveries} of ${mem.totalOrdersCompleted} orders arrived late');
        }
        if (mem.hasQualityIssues) {
          warnings.add('Quality alert: ${mem.defectIncidents} past defect/rejection reported');
        }
      } else {
        warnings.add('No purchase history available');
      }

      if (isLowest) {
        advantages.add('Lowest total landed cost (₹${q.totalLandedCostInr.toStringAsFixed(2)})');
      }
      if (isFastest) {
        advantages.add('Fastest delivery timeline (${q.deliveryDays} days)');
      }
      if (q.paymentTerms.contains('30') || q.paymentTerms.contains('CREDIT') || q.paymentTerms.contains('NET_')) {
        advantages.add('Flexible payment terms: ${q.paymentTerms}');
      }
      if (q.discountMinorUnits > 0) {
        advantages.add('Itemized discount of ₹${q.discountInr.toStringAsFixed(2)} applied');
      }

      // Check missing fields / warnings
      if (!qtyMatches(q)) {
        warnings.add('Quantity mismatch: quoted ${q.quantity} vs requested $requiredQuantity. Total cost is not directly comparable.');
      }
      if (!isUnitOk) {
        warnings.add('Unit mismatch: quoted in "${q.unit}" vs expected "$firstUnit". Normalize before purchase.');
      }
      if (q.isGstInclusive) {
        warnings.add('Quote is GST-inclusive (base ₹${(q.totalLandedCostMinorUnits / 100.0).toStringAsFixed(2)})');
      }
      if (q.freightMinorUnits == 0) {
        warnings.add('Freight charges not explicitly itemized');
      }
      if (q.validUntil == null || q.validUntil!.isEmpty) {
        warnings.add('Validity period unstated');
      }
      if (q.specification == null || q.specification!.isEmpty) {
        warnings.add('Specification details unverified');
      } else if (requiredSpecification != null &&
          requiredSpecification.trim().isNotEmpty &&
          !q.specification!.trim().toLowerCase().contains(firstSpec)) {
        warnings.add('Specification differs: quoted "${q.specification}" vs required "$requiredSpecification"');
      }

      // Mandi and Product Matching Intelligence
      MandiPriceComparison? mandiComp;
      ProductMatchResult? prodMatch;
      if (productName != null) {
        final unitPrice = q.quantity > 0 ? (q.totalLandedCostInr / q.quantity) : q.totalLandedCostInr;
        prodMatch = ProductMatchingEngine.matchProducts(
          productA: productName,
          productB: q.specification ?? productName,
          unitA: requiredUnit,
          unitB: q.unit,
        );
        if (prodMatch.tier == ProductMatchTier.variant) {
          warnings.add('Product Variant Alert: ${prodMatch.explanation}');
        } else if (prodMatch.tier == ProductMatchTier.none) {
          warnings.add('Product Mismatch: Quoted item may differ from requested "$productName"');
        }

        mandiComp = MandiReferenceService.comparePrice(
          productName: productName,
          quotationPrice: unitPrice,
          quotationUnit: q.unit,
        );
        if (mandiComp != null) {
          advantages.add('Mandi Benchmark: ${mandiComp.explanation}');
          if (mandiComp.evaluation == 'SIGNIFICANTLY_ABOVE_MARKET') {
            warnings.add('Market Rate Alert: Exceeds Mandi ceiling by +${mandiComp.percentageDifference}%');
          }
        }
      }

      final isIncomplete = q.freightMinorUnits == 0 ||
          (q.validUntil == null || q.validUntil!.isEmpty) ||
          (q.specification == null || q.specification!.isEmpty) ||
          !isUnitOk;

      double utility = 0.0;
      if (learningPreferences != null) {
        utility = ProcurementLearningEngine.calculateUtilityScore(
          quote: q,
          allQuotes: quotes,
          supplierMemory: mem,
          preferences: learningPreferences,
        );
      }

      comparedItems.add(
        QuotationComparisonItem(
          quotation: q,
          isLowestPrice: isLowest,
          isFastestDelivery: isFastest,
          isSpecificationMatch: requiredSpecification == null ||
              q.specification == null ||
              q.specification!.trim().toLowerCase().contains(firstSpec),
          isUnitCompatible: isUnitOk,
          isIncomplete: isIncomplete,
          utilityScore: utility,
          advantages: advantages,
          warnings: warnings,
          mandiComparison: mandiComp,
          productMatch: prodMatch,
        ),
      );
    }

    // Recommendation logic:
    // Only recommend a quote if unit is compatible and spec is matching.
    final eligibleQuotes = comparedItems.where((i) => i.isUnitCompatible && i.isSpecificationMatch).toList();

    QuotationComparisonItem recommended;
    if (learningPreferences != null && learningPreferences.learningEnabled) {
      final sortedByUtility = List<QuotationComparisonItem>.from(eligibleQuotes)
        ..sort((a, b) => b.utilityScore.compareTo(a.utilityScore));
      recommended = sortedByUtility.isNotEmpty
          ? sortedByUtility.first
          : (eligibleQuotes.isNotEmpty ? eligibleQuotes.first : comparedItems.first);
    } else {
      final lowestEligible = eligibleQuotes.where((i) => i.isLowestPrice).toList();
      recommended = lowestEligible.isNotEmpty
          ? lowestEligible.first
          : (eligibleQuotes.isNotEmpty ? eligibleQuotes.first : comparedItems.first);
    }

    String reason;
    if (unitMismatchExists) {
      reason = 'Warning: Conflicting units detected across quotes. Review unit conversions before committing.';
    } else {
      final diffToNext = comparedItems.length > 1 && eligibleQuotes.length > 1
          ? (eligibleQuotes[1].quotation.totalLandedCostInr - eligibleQuotes[0].quotation.totalLandedCostInr).abs()
          : 0.0;

      final recMem = supplierMemories?[recommended.quotation.supplierId];
      final memNote = recMem != null && recMem.hasHistory
          ? ' Verified supplier (${recMem.totalOrdersCompleted} past orders, ${recMem.onTimeRatePercent.toInt()}% on-time).'
          : ' (Note: No prior purchase history with this vendor).';

      if (learningPreferences != null && learningPreferences.learningEnabled && !recommended.isLowestPrice) {
        reason = '${recommended.quotation.supplierName} recommended via local procurement learning (Utility: ${recommended.utilityScore.toStringAsFixed(1)}/100, Reliability: ${(learningPreferences.reliabilityWeight * 100).toInt()}%, Speed: ${(learningPreferences.leadTimeWeight * 100).toInt()}%).'
            ' Landed cost: ₹${recommended.quotation.totalLandedCostInr.toStringAsFixed(2)}.'
            '$memNote';
      } else {
        final savingsText = diffToNext > 0 ? ' Saves ₹${diffToNext.toStringAsFixed(2)} vs next alternative.' : '';
        final incompleteText = recommended.isIncomplete ? ' (Note: Incomplete details flagged for verification).' : '';
        reason = '${recommended.quotation.supplierName} offers best commercial value with verified landed cost of ₹${recommended.quotation.totalLandedCostInr.toStringAsFixed(2)}.'
            '$savingsText'
            '$memNote'
            '$incompleteText';
      }
    }

    MandiPriceComparison? primaryMandi;
    for (final item in comparedItems) {
      if (item.mandiComparison != null) {
        primaryMandi = item.mandiComparison;
        break;
      }
    }

    return QuotationComparisonResult(
      items: comparedItems,
      recommendedQuotationId: recommended.quotation.id,
      recommendationReason: reason,
      lowestPriceQuotationId: lowestPriceId,
      fastestDeliveryQuotationId: fastestDeliveryId,
      hasIncompatibleUnits: unitMismatchExists,
      hasConflictingSpecs: specConflictExists,
      appliedPreferences: learningPreferences,
      primaryMandiReference: primaryMandi,
    );
  }
}
