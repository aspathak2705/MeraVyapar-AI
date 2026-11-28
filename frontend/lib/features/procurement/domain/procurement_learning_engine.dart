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
    // Prior parameters: alpha = 2 (pseudo-observations), mu0 = 0.50 (neutral prior)
    // R_hat = (onTimeDeliveries + 1.0) / (totalOrdersCompleted + 2.0)
    double reliabilityScore = 0.50; // Neutral unverified baseline (N=0 -> 1/2 = 0.50)
    if (supplierMemory != null && supplierMemory.hasHistory) {
      final smoothedOnTimeRate = (supplierMemory.onTimeDeliveries + 1.0) / (supplierMemory.totalOrdersCompleted + 2.0);
      final qualityPenalty = (supplierMemory.defectIncidents * 0.25).clamp(0.0, 0.75);
      reliabilityScore = (smoothedOnTimeRate - qualityPenalty).clamp(0.10, 1.0);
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

  /// Adapt preference weights when completed delivery and quality outcome is recorded.
  static ProcurementLearningPreferenceModel adaptFromOutcome({
    required ProcurementLearningPreferenceModel current,
    required String deliveryStatus,
    required String qualityStatus,
  }) {
    if (!current.learningEnabled) return current;

    double newPrice = current.priceWeight;
    double newRel = current.reliabilityWeight;
    double newLead = current.leadTimeWeight;
    final outcomes = current.totalCompletedOutcomesLearned + 1;

    if (deliveryStatus == 'DELIVERED_LATE' || qualityStatus == 'REJECTED_DEFECTIVE') {
      // Adverse outcome reinforces supplier reliability vigilance
      newRel += 0.05;
      newPrice -= 0.05;
    } else if (deliveryStatus == 'DELIVERED_ON_TIME' && qualityStatus == 'ACCEPTED_GOOD') {
      // Good outcome confirms current balanced weighting
    }

    return _normalizeWeights(
      current: current,
      price: newPrice,
      reliability: newRel,
      leadTime: newLead,
      overrides: current.totalRecommendationOverrides,
      outcomes: outcomes,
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
