import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/features/procurement/domain/product_matching_engine.dart';
import 'package:frontend/features/procurement/domain/mandi_reference_service.dart';
import 'package:frontend/features/procurement/domain/quotation_comparison_engine.dart';
import 'package:frontend/features/procurement/domain/procurement_models.dart';

void main() {
  group('K1 Product Matching & Equivalence Engine Tests', () {
    test('Exact product and compatible unit matching', () {
      final res = ProductMatchingEngine.matchProducts(
        productA: 'Premium Sharbati Wheat',
        productB: 'Sharbati Wheat Premium',
        unitA: 'kg',
        unitB: 'kg',
      );
      expect(res.tier, ProductMatchTier.exact);
      expect(res.similarityScore, 1.0);
      expect(res.isMatch, isTrue);
      expect(res.isVariant, isFalse);
    });

    test('Equivalent product with unit conversion (quintal to kg)', () {
      final ratio = ProductMatchingEngine.getUnitConversionRatio('quintal', 'kg');
      expect(ratio, isNotNull);
      expect(ratio, 0.01); // 100 kg per quintal, so price per quintal * 0.01 = price per kg

      final ratioReverse = ProductMatchingEngine.getUnitConversionRatio('kg', 'quintal');
      expect(ratioReverse, 100.0);

      final res = ProductMatchingEngine.matchProducts(
        productA: 'MP Sharbati Wheat Premium',
        productB: 'Sharbati Wheat MP Cleaned',
        unitA: 'quintal',
        unitB: 'kg',
      );
      // Shares "sharbati", "wheat", "mp" beyond single root
      expect(res.unitConversionRatio, isNotNull);
    });

    test('Quality spec preservation: raw vs cleaned cannot match as equivalent', () {
      final res = ProductMatchingEngine.matchProducts(
        productA: 'Basmati Raw Rice',
        productB: 'Basmati Cleaned Rice',
        unitA: 'kg',
        unitB: 'kg',
      );
      expect(res.tier, ProductMatchTier.variant);
      expect(res.isMatch, isFalse);
      expect(res.isVariant, isTrue);
      expect(res.explanation, contains('differing quality/processing'));
    });

    test('Shared commodity root cannot independently establish confirmed equivalence', () {
      // "Mustard Oil" vs "Sunflower Oil" shares only "oil" root
      final oilRes = ProductMatchingEngine.matchProducts(
        productA: 'Mustard Oil',
        productB: 'Sunflower Oil',
        unitA: 'ltr',
        unitB: 'ltr',
      );
      expect(oilRes.tier, ProductMatchTier.variant);
      expect(oilRes.isMatch, isFalse);
      expect(oilRes.isVariant, isTrue);

      // Generic "Rice" vs "Basmati Brown Organic Rice"
      final riceRes = ProductMatchingEngine.matchProducts(
        productA: 'Rice',
        productB: 'Basmati Brown Organic Rice',
        unitA: 'kg',
        unitB: 'kg',
      );
      expect(riceRes.tier, ProductMatchTier.variant);
      expect(riceRes.isMatch, isFalse);
      expect(riceRes.isVariant, isTrue);
    });

    test('Variant detection for related agricultural products', () {
      final res = ProductMatchingEngine.matchProducts(
        productA: 'Basmati Rice 1121 Extra Long',
        productB: 'Sona Masoori Raw Rice',
        unitA: 'kg',
        unitB: 'kg',
      );
      // Both are rice variants, sharing commodity root
      expect(res.tier, ProductMatchTier.variant);
      expect(res.isVariant, isTrue);
      expect(res.isMatch, isFalse);
    });

    test('Different non-matching product discrimination', () {
      final res = ProductMatchingEngine.matchProducts(
        productA: 'Mustard Seeds Yellow',
        productB: 'Polyethylene Packaging Bags',
        unitA: 'kg',
        unitB: 'pc',
      );
      expect(res.tier, ProductMatchTier.none);
      expect(res.isMatch, isFalse);
      expect(res.similarityScore, lessThan(0.20));
    });
  });

  group('K2 & K3 Mandi Commodity Reference Service Tests', () {
    test('Authoritative Mandi commodity lookup across 320 commodities', () {
      final wheatRef = MandiReferenceService.findCommodity('Wheat');
      expect(wheatRef, isNotNull);
      expect(wheatRef!.commodity, 'Wheat');
      expect(wheatRef.modalPricePerKg, greaterThan(15.0));
      expect(wheatRef.reportCount, greaterThan(1000));

      final onionRef = MandiReferenceService.findCommodity('Red Onion Nasik');
      expect(onionRef, isNotNull);
      expect(onionRef!.commodity, 'Onion');

      final potatoRef = MandiReferenceService.findCommodity('Potato');
      expect(potatoRef, isNotNull);
      expect(potatoRef!.modalPricePerKg, greaterThan(5.0));
    });

    test('Price comparison against Mandi benchmarks with quintal conversion', () {
      // Quoting ₹2,400 per quintal (= ₹24.00 per kg)
      final comp = MandiReferenceService.comparePrice(
        productName: 'Wheat',
        quotationPrice: 2400.0,
        quotationUnit: 'quintal',
      );

      expect(comp, isNotNull);
      expect(comp!.quotationPricePerKg, 24.00);
      expect(comp.commodity, 'Wheat');
      expect(comp.evaluation, isNotEmpty);
      expect(comp.explanation, contains('Mandi'));
    });

    test('Significantly above market rate alert', () {
      // Quoting ₹95.00 per kg for Onion when Mandi max is typically ~₹40-50/kg
      final comp = MandiReferenceService.comparePrice(
        productName: 'Onion',
        quotationPrice: 95.0,
        quotationUnit: 'kg',
      );

      expect(comp, isNotNull);
      expect(comp!.quotationPricePerKg, 95.0);
      expect(comp.evaluation, 'SIGNIFICANTLY_ABOVE_MARKET');
      expect(comp.percentageDifference, greaterThan(50.0));
      expect(comp.explanation, contains('exceeds Mandi maximum'));
    });
  });

  group('KharidSaathi Quotation Comparison with Mandi Integration', () {
    test('Embeds Mandi reference and advantages in comparison items', () {
      final q1 = SupplierQuotationModel(
        id: 'q1',
        merchantId: 'm1',
        purchaseRequestId: 'req_1',
        supplierId: 's1',
        supplierName: 'Kisan Mandi Traders',
        itemName: 'Wheat',
        unitPriceMinorUnits: 2350, // ₹23.50/kg
        quantity: 100,
        unit: 'kg',
        freightMinorUnits: 5000,
        discountMinorUnits: 0,
        totalLandedCostMinorUnits: 240000, // ₹2,400.00
        paymentTerms: 'NET_15',
        deliveryDays: 2,
        specification: 'Grade A Sharbati Wheat',
        validUntil: '2026-12-15',
        createdAt: DateTime.now(),
      );

      final q2 = SupplierQuotationModel(
        id: 'q2',
        merchantId: 'm1',
        purchaseRequestId: 'req_1',
        supplierId: 's2',
        supplierName: 'City Agro Corp',
        itemName: 'Wheat',
        unitPriceMinorUnits: 2800, // ₹28.00/kg
        quantity: 100,
        unit: 'kg',
        freightMinorUnits: 3000,
        discountMinorUnits: 0,
        totalLandedCostMinorUnits: 283000, // ₹2,830.00
        paymentTerms: 'ADVANCE',
        deliveryDays: 5,
        specification: 'Standard Wheat',
        validUntil: '2026-12-15',
        createdAt: DateTime.now(),
      );

      final result = QuotationComparisonEngine.compare(
        [q1, q2],
        productName: 'Wheat',
        requiredUnit: 'kg',
      );

      expect(result.items.length, 2);
      expect(result.primaryMandiReference, isNotNull);
      expect(result.primaryMandiReference!.commodity, 'Wheat');
      expect(result.recommendedQuotationId, 'q1');

      final item1 = result.items.firstWhere((i) => i.quotation.id == 'q1');
      expect(item1.mandiComparison, isNotNull);
      expect(item1.advantages.any((a) => a.contains('Mandi')), isTrue);
    });
  });
}
