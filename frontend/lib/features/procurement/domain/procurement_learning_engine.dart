import 'procurement_models.dart';

/// Lightweight, model-free local procurement learning engine.
///
/// Uses deterministic multi-attribute utility theory and lightweight contextual
/// bandit weight adaptation. Learns exclusively from verified merchant decisions,
/// overrides, and completed delivery/quality outcomes. Zero synthetic data.
class ProcurementLearningEngine {
  /// Calculate normalized multi-attribute utility score (0.0 to 100.0) for a quote.
  static double calculateUtilityScore({
    required SupplierQuotationModel quote,
    required List<SupplierQuotationModel> allQuotes,
    SupplierMemoryModel? supplierMemory,
    required ProcurementLearningPreferenceModel preferences,
  }) {
    if (allQuotes.isEmpty) return 0.0;

    if (!preferences.learningEnabled) {
      // Default: Pure commercial price ranking
      final minCost = allQuotes.map((q) => q.totalLandedCostMinorUnits).reduce((a, b) => a < b ? a : b);
      return quote.totalLandedCostMinorUnits == minCost ? 100.0 : 50.0;
    }

    // 1. Price Score: normalized against lowest landed cost (0.0 to 1.0)
    final minCost = allQuotes.map((q) => q.totalLandedCostMinorUnits).reduce((a, b) => a < b ? a : b);
    final priceScore = (quote.totalLandedCostMinorUnits > 0 && minCost > 0)
        ? (minCost / quote.totalLandedCostMinorUnits).clamp(0.0, 1.0)
        : 1.0;

    // 2. Lead Time Score: normalized against fastest delivery days (0.0 to 1.0)
    final minDays = allQuotes.map((q) => q.deliveryDays).reduce((a, b) => a < b ? a : b);
    final leadTimeScore = (quote.deliveryDays > 0 && minDays > 0)
        ? (minDays / quote.deliveryDays).clamp(0.0, 1.0)
        : 1.0;

    // 3. Reliability Score: derived from verified Supplier Memory using Laplace-smoothed Empirical Bayes (0.0 to 1.0)
    // Evaluates both on-time fulfillment reliability and accepted-quality reliability independently.
    // Prior parameters: alpha = 2, mu0 = 0.50 (neutral prior).
    double reliabilityScore = 0.50; // Neutral unverified baseline (N=0 -> 1/2 = 0.50)
    if (supplierMemory != null && supplierMemory.hasHistory && supplierMemory.totalOrdersCompleted > 0) {
      final n = supplierMemory.totalOrdersCompleted;
      final smoothedOnTimeRate = (supplierMemory.onTimeDeliveries + 1.0) / (n + 2.0);
      // Normalized quality score: defects evaluated relative to total completed order volume
      final goodOrders = (n - supplierMemory.defectIncidents).clamp(0, n);
      final smoothedQualityRate = (goodOrders + 1.0) / (n + 2.0);

      // Dual-signal composite reliability: 60% on-time fulfillment, 40% accepted quality
      final compositeReliability = (0.60 * smoothedOnTimeRate) + (0.40 * smoothedQualityRate);
      reliabilityScore = compositeReliability.clamp(0.10, 1.0);
    }

    // 4. Weighted Composite Utility
    final composite = (preferences.priceWeight * priceScore) +
        (preferences.reliabilityWeight * reliabilityScore) +
        (preferences.leadTimeWeight * leadTimeScore);

    return (composite * 100.0).clamp(0.0, 100.0);
  }

  /// Adapt preference weights when merchant overrides system recommendation.
  static ProcurementLearningPreferenceModel adaptFromMerchantDecision({
    required ProcurementLearningPreferenceModel current,
    required SupplierQuotationModel recommendedQuote,
    required SupplierQuotationModel selectedQuote,
    SupplierMemoryModel? selectedMemory,
  }) {
    if (!current.learningEnabled) return current;

    double newPrice = current.priceWeight;
    double newRel = current.reliabilityWeight;
    double newLead = current.leadTimeWeight;
    int overrides = current.totalRecommendationOverrides;

    if (selectedQuote.id != recommendedQuote.id) {
      overrides += 1;
      // Merchant chose higher cost quote: check why
      if (selectedQuote.deliveryDays < recommendedQuote.deliveryDays) {
        // Merchant prioritized lead time
        newLead += 0.05;
        newPrice -= 0.05;
      } else if (selectedMemory != null && selectedMemory.hasHistory && selectedMemory.onTimeRatePercent >= 90) {
        // Merchant prioritized proven supplier track record
        newRel += 0.05;
        newPrice -= 0.05;
      }
    }

    // Normalize weights to sum exactly to 1.0 and clamp within [0.10, 0.70]
    return _normalizeWeights(
      current: current,
      price: newPrice,
      reliability: newRel,
      leadTime: newLead,
      overrides: overrides,
      outcomes: current.totalCompletedOutcomesLearned,
    );
  }

  /// Record verified purchase outcome.
  /// Updates outcome audit counter while preserving merchant preference weights intact.
  /// Supplier-specific performance is isolated and learned directly in Supplier Memory.
  static ProcurementLearningPreferenceModel adaptFromOutcome({
    required ProcurementLearningPreferenceModel current,
    required String deliveryStatus,
    required String qualityStatus,
  }) {
    if (!current.learningEnabled) return current;

    final outcomes = current.totalCompletedOutcomesLearned + 1;

    // Supplier performance is isolated to Supplier Memory;
    // Merchant preference weights (priceWeight, reliabilityWeight, leadTimeWeight)
    // adapt strictly via explicit merchant decisions (adaptFromMerchantDecision).
    return current.copyWith(
      totalCompletedOutcomesLearned: outcomes,
      lastUpdatedAt: DateTime.now().toUtc(),
    );
  }

  static ProcurementLearningPreferenceModel _normalizeWeights({
    required ProcurementLearningPreferenceModel current,
    required double price,
    required double reliability,
    required double leadTime,
    required int overrides,
    required int outcomes,
  }) {
    // Clamp each component between 0.10 and 0.70
    var p = price.clamp(0.10, 0.70);
    var r = reliability.clamp(0.10, 0.70);
    var l = leadTime.clamp(0.10, 0.70);

    final sum = p + r + l;
    p = (p / sum);
    r = (r / sum);

    final pw = double.parse(p.toStringAsFixed(2));
    final rw = double.parse(r.toStringAsFixed(2));
    // Derive lead time weight to guarantee exact 1.00 sum
    final lw = double.parse((1.0 - pw - rw).toStringAsFixed(2)).clamp(0.10, 0.70);

    return current.copyWith(
      priceWeight: pw,
      reliabilityWeight: rw,
      leadTimeWeight: lw,
      totalRecommendationOverrides: overrides,
      totalCompletedOutcomesLearned: outcomes,
      lastUpdatedAt: DateTime.now().toUtc(),
    );
  }
}
