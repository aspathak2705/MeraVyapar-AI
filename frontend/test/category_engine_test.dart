import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/features/transactions/domain/category_engine.dart';

void main() {
  group('CategoryLite Engine - 4-Tier Offline Categorizer', () {
    test('Tier 1: Deterministic Merchant Alias Matches', () {
      final res1 = CategoryEngine.categorize(merchant: 'Swiggy');
      expect(res1.category, 'FOOD_DINING');
      expect(res1.tier, 'TIER_1_ALIAS');
      expect(res1.confidence, greaterThanOrEqualTo(0.95));

      final res2 = CategoryEngine.categorize(merchant: 'DMart Supermarket');
      expect(res2.category, 'GROCERIES');
      expect(res2.tier, 'TIER_1_ALIAS');

      final res3 = CategoryEngine.categorize(merchant: 'Indian Oil Petrol Pump');
      expect(res3.category, 'FUEL');
      expect(res3.tier, 'TIER_1_ALIAS');

      final res4 = CategoryEngine.categorize(merchant: 'Reliance Jio');
      expect(res4.category, 'UTILITIES');
      expect(res4.tier, 'TIER_1_ALIAS');

      final res5 = CategoryEngine.categorize(merchant: 'Tata 1mg Healthcare');
      expect(res5.category, 'HEALTHCARE');
      expect(res5.tier, 'TIER_1_ALIAS');

      final res6 = CategoryEngine.categorize(merchant: 'Zerodha Broking');
      expect(res6.category, 'INVESTMENT');
      expect(res6.tier, 'TIER_1_ALIAS');
    });

    test('Tier 2: Narration / Description Pattern Matching', () {
      final res1 = CategoryEngine.categorize(
        merchant: 'Unknown Employer',
        description: 'Monthly salary credit for Nov 2026',
      );
      expect(res1.category, 'SALARY');
      expect(res1.tier, 'TIER_2_NARRATION');
      expect(res1.confidence, 0.95);

      final res2 = CategoryEngine.categorize(
        merchant: 'Sharma Ji',
        description: 'Shop rent for commercial space',
      );
      expect(res2.category, 'RENT');
      expect(res2.tier, 'TIER_2_NARRATION');

      final res3 = CategoryEngine.categorize(
        merchant: 'ATM Terminal',
        description: 'ATM cash withdrawal self',
      );
      expect(res3.category, 'CASH_WITHDRAWAL');
      expect(res3.tier, 'TIER_2_NARRATION');

      final res4 = CategoryEngine.categorize(
        merchant: 'State Bank',
        description: 'SMS chg and annual fee debited',
      );
      expect(res4.category, 'BANK_CHARGES');
      expect(res4.tier, 'TIER_2_NARRATION');

      final res5 = CategoryEngine.categorize(
        merchant: 'Govt Portal',
        description: 'GST payment challan 99201',
      );
      expect(res5.category, 'TAX');
      expect(res5.tier, 'TIER_2_NARRATION');
    });

    test('Tier 3: Statistical Token Association from M2 Dataset', () {
      // Test tokens learned from M2 dataset
      final res1 = CategoryEngine.categorize(
        merchant: 'Apollo Clinic OPD Doctor Consultation',
        description: 'Medical checkup prescription',
      );
      expect(res1.category, 'HEALTHCARE');
      expect(res1.confidence, greaterThanOrEqualTo(0.70));

      final res2 = CategoryEngine.categorize(
        merchant: 'PVR Cinemas Ticket Booking',
        description: 'Movie popcorn combo',
      );
      expect(res2.category, 'ENTERTAINMENT');

      final res3 = CategoryEngine.categorize(
        merchant: 'HPCL Auto Gas Station',
        description: 'CNG refuel',
      );
      expect(res3.category, 'FUEL');
    });

    test('Tier 4: Unclassified Counterparty Fallback', () {
      final res = CategoryEngine.categorize(
        merchant: 'Xyzabc Corp Ltd 99',
        description: 'Misc random ref 12345',
      );
      expect(res.category, 'OTHER_EXPENSE');
      expect(res.tier, 'TIER_4_FALLBACK');
      expect(res.confidence, lessThan(0.50));
    });
  });
}
