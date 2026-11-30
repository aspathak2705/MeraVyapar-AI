import 'dart:math';
import 'mandi_reference_data.dart';

class MandiPriceComparison {
  final String commodity;
  final double quotationPricePerKg;
  final double mandiModalPerKg;
  final double mandiMinPerKg;
  final double mandiMaxPerKg;
  final double mandiP25PerKg;
  final double mandiP75PerKg;
  final double priceDeltaPerKg;
  final double percentageDifference;
  final String evaluation; // BELOW_MANDI_MIN, WITHIN_NORMAL_MANDI_BAND, ABOVE_MANDI_MODAL, ABOVE_MANDI_P75_PREMIUM, SIGNIFICANTLY_ABOVE_MARKET
  final String explanation;
  final int reportCount;

  const MandiPriceComparison({
    required this.commodity,
    required this.quotationPricePerKg,
    required this.mandiModalPerKg,
    required this.mandiMinPerKg,
    required this.mandiMaxPerKg,
    required this.mandiP25PerKg,
    required this.mandiP75PerKg,
    required this.priceDeltaPerKg,
    required this.percentageDifference,
    required this.evaluation,
    required this.explanation,
    required this.reportCount,
  });

  Map<String, dynamic> toJson() => {
    'commodity': commodity,
    'quotationPricePerKg': quotationPricePerKg,
    'mandiModalPerKg': mandiModalPerKg,
    'mandiMinPerKg': mandiMinPerKg,
    'mandiMaxPerKg': mandiMaxPerKg,
    'mandiP25PerKg': mandiP25PerKg,
    'mandiP75PerKg': mandiP75PerKg,
    'priceDeltaPerKg': priceDeltaPerKg,
    'percentageDifference': percentageDifference,
    'evaluation': evaluation,
    'explanation': explanation,
    'reportCount': reportCount,
  };
}

/// Offline agricultural commodity price reference service.
/// Uses 320 Agmarknet Mandi commodity benchmarks derived from K2 (AGMARKNET Daily) & K3 (Mandi Historical Daily).
class MandiReferenceService {
  /// Find matching commodity reference from the 320 Mandi indexed commodities.
  static MandiCommodityRef? findCommodity(String productName) {
    final clean = productName.trim().toLowerCase();
    if (clean.isEmpty) return null;

    // 1. Direct key match
    if (kMandiCommodityIndex.containsKey(clean)) {
      return kMandiCommodityIndex[clean];
    }

    // 2. Exact alias match
    for (final entry in kMandiCommodityIndex.entries) {
      if (entry.value.aliases.contains(clean)) {
        return entry.value;
      }
    }

    // 3. Direct token match: Check if any individual word is a commodity
    final words = clean.split(RegExp(r'\s+')).where((t) => t.length > 2).toList();
    for (final w in words) {
      if (kMandiCommodityIndex.containsKey(w)) {
        return kMandiCommodityIndex[w];
      }
    }

    // 4. Substring / Token containment
    final tokens = words.toSet();
    MandiCommodityRef? bestRef;
    int maxMatch = 0;

    for (final entry in kMandiCommodityIndex.entries) {
      final ref = entry.value;
      int matchCount = 0;
      for (final alias in ref.aliases) {
        final aliasTokens = alias.split(RegExp(r'\s+')).toSet();
        final common = tokens.intersection(aliasTokens);
        if (common.length > matchCount) {
          matchCount = common.length;
        }
      }
      if (matchCount > maxMatch) {
        maxMatch = matchCount;
        bestRef = ref;
      }
    }

    return bestRef;
  }

  /// Compare quotation landed price against authoritative Mandi modal prices.
  static MandiPriceComparison? comparePrice({
    required String productName,
    required double quotationPrice,
    required String quotationUnit,
  }) {
    final ref = findCommodity(productName);
    if (ref == null) return null;

    // Convert quotation price to per-kg price
    // Note: If unit is kg, ratio is 1.0. If unit is quintal, 1 quintal = 100 kg, so price per kg = price / 100.0.
    final unit = quotationUnit.trim().toLowerCase();
    double quotationPricePerKg = quotationPrice;

    if (unit == 'quintal' || unit == 'quintals' || unit == 'qtl') {
      quotationPricePerKg = quotationPrice / 100.0;
    } else if (unit == 'ton' || unit == 'tons' || unit == 'tonne' || unit == 'tonnes' || unit == 'mt') {
      quotationPricePerKg = quotationPrice / 1000.0;
    } else if (unit == 'gm' || unit == 'g' || unit == 'grams' || unit == 'gram') {
      quotationPricePerKg = quotationPrice * 1000.0;
    } else if (unit != 'kg' && unit != 'kgs' && unit != 'kilogram' && unit != 'kilograms') {
      // Incompatible unit (e.g. pieces or boxes without conversion)
      return null;
    }

    quotationPricePerKg = double.parse(quotationPricePerKg.toStringAsFixed(2));
    final modal = ref.modalPricePerKg;
    final delta = double.parse((quotationPricePerKg - modal).toStringAsFixed(2));
    final pctDiff = modal > 0 ? double.parse(((delta / modal) * 100.0).toStringAsFixed(1)) : 0.0;

    // Robust statistical market ceiling:
    // Some portals have data entry outliers in max_price; use robust 1.5x p75 or 1.6x modal
    final robustCeiling = max(ref.p75PricePerKg * 1.5, ref.modalPricePerKg * 1.6);

    String evaluation;
    String explanation;

    if (quotationPricePerKg < ref.minPricePerKg) {
      evaluation = 'BELOW_MANDI_MIN';
      explanation = 'Quotation price (₹$quotationPricePerKg/kg) is below Mandi minimum price (₹${ref.minPricePerKg}/kg). Verify grade and defect specs.';
    } else if (quotationPricePerKg > robustCeiling) {
      evaluation = 'SIGNIFICANTLY_ABOVE_MARKET';
      explanation = 'Quotation price (₹$quotationPricePerKg/kg) exceeds Mandi maximum price threshold (₹${robustCeiling.toStringAsFixed(2)}/kg) by $pctDiff%. Strong grounds to negotiate or request price justification.';
    } else if (quotationPricePerKg <= ref.p75PricePerKg && quotationPricePerKg >= ref.p25PricePerKg) {
      evaluation = 'WITHIN_NORMAL_MANDI_BAND';
      explanation = 'Quotation price (₹$quotationPricePerKg/kg) aligns with normal Mandi 25th-75th percentile band (₹${ref.p25PricePerKg} - ₹${ref.p75PricePerKg}/kg).';
    } else if (quotationPricePerKg > ref.p75PricePerKg) {
      evaluation = 'ABOVE_MANDI_P75_PREMIUM';
      explanation = 'Quotation price (₹$quotationPricePerKg/kg) is ${pctDiff > 0 ? '+$pctDiff%' : '$pctDiff%'} above Mandi modal price (₹$modal/kg), within premium grade band.';
    } else {
      evaluation = 'ABOVE_MANDI_MODAL';
      explanation = 'Quotation price (₹$quotationPricePerKg/kg) differs by $pctDiff% from Mandi modal price (₹$modal/kg).';
    }

    return MandiPriceComparison(
      commodity: ref.commodity,
      quotationPricePerKg: quotationPricePerKg,
      mandiModalPerKg: modal,
      mandiMinPerKg: ref.minPricePerKg,
      mandiMaxPerKg: ref.maxPricePerKg,
      mandiP25PerKg: ref.p25PricePerKg,
      mandiP75PerKg: ref.p75PricePerKg,
      priceDeltaPerKg: delta,
      percentageDifference: pctDiff,
      evaluation: evaluation,
      explanation: explanation,
      reportCount: ref.reportCount,
    );
  }
}
