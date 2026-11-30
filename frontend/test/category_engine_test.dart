import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/features/transactions/domain/category_engine.dart';
import 'package:frontend/core/database/local_database_service.dart';
import 'package:frontend/features/intelligence/data/local_financial_intelligence_repository.dart';
import 'package:frontend/features/intelligence/domain/local_financial_intelligence_engine.dart';

class MockExpenseDatabaseDriver implements LocalDatabaseDriver {
  final List<Map<String, dynamic>> canonicalTxRows;
  MockExpenseDatabaseDriver(this.canonicalTxRows);

  @override
  Future<void> open(String path) async {}
  @override
  Future<void> close() async {}
  @override
  Future<void> execute(String sql, [List<dynamic>? arguments]) async {}
  @override
  Future<void> transaction(Future<void> Function(LocalDatabaseDriver txn) action) async {
    await action(this);
  }

  @override
  Future<List<Map<String, dynamic>>> query(String sql, [List<dynamic>? arguments]) async {
    if (sql.contains('PRAGMA user_version')) {
      return [{'user_version': 8}];
    }
    if (sql.contains('canonical_transactions')) {
      final merchantId = arguments?[0] as String?;
      final startStr = arguments?[1] as String?;
      final endStr = arguments?[2] as String?;
      return canonicalTxRows.where((r) {
        if (merchantId != null && r['merchant_id'] != merchantId) return false;
        final type = r['transaction_type'] as String?;
        if (type != 'DEBIT' && type != 'MONEY_OUT') return false;
        final occ = (r['occurred_at'] as String? ?? '').trim();
        final day = occ.length >= 10 ? occ.substring(0, 10) : '';
        if (startStr != null && day.compareTo(startStr) < 0) return false;
        if (endStr != null && day.compareTo(endStr) > 0) return false;
        return true;
      }).toList();
    }
    return [];
  }
}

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

  group('Expense Intelligence - Daily & Weekly Aggregation Boundaries', () {
    const merchantId = 'merchant-test-exp-001';

    test('Aggregates multi-debit day, respects space and ISO T formats, handles empty days', () async {
      final txRows = [
        // Day 1: 2026-11-25 - Space formatted timestamp
        {
          'merchant_id': merchantId,
          'transaction_type': 'DEBIT',
          'amount_minor_units': 50000, // ₹500
          'occurred_at': '2026-11-25 09:30:00',
          'counterparty_name': 'Indian Oil Petrol Pump',
          'description': 'Petrol refuel',
        },
        {
          'merchant_id': merchantId,
          'transaction_type': 'DEBIT',
          'amount_minor_units': 25000, // ₹250
          'occurred_at': '2026-11-25 18:45:00',
          'counterparty_name': 'Swiggy',
          'description': 'Snacks delivery',
        },
        // Day 2: 2026-11-26 - Zero transactions (intentionally empty)

        // Day 3: 2026-11-27 - ISO T timestamp with subsecond precision
        {
          'merchant_id': merchantId,
          'transaction_type': 'MONEY_OUT',
          'amount_minor_units': 120000, // ₹1200
          'occurred_at': '2026-11-27T14:15:30.456Z',
          'counterparty_name': 'DMart Supermarket',
          'description': 'Provisions',
        },
        // Day 4: 2026-11-28 - Unclassified counterparty falling back to OTHER_EXPENSE
        {
          'merchant_id': merchantId,
          'transaction_type': 'DEBIT',
          'amount_minor_units': 30000, // ₹300
          'occurred_at': '2026-11-28T23:59:59.999Z',
          'counterparty_name': 'Unknown Random Payee Ltd',
          'description': 'Payment ref 998877',
        },
      ];

      final mockDriver = MockExpenseDatabaseDriver(txRows);
      LocalDatabaseService.instance.reset();
      await LocalDatabaseService.instance.initialize(customDriver: mockDriver);

      final engine = LocalFinancialIntelligenceEngine(
        repository: LocalFinancialIntelligenceRepository(),
      );
      final refDate = DateTime(2026, 11, 28, 20, 0);

      final dailyPoints = await engine.getDailyExpensePoints(
        merchantId: merchantId,
        days: 4,
        referenceDate: refDate,
      );

      expect(dailyPoints.length, 4);

      // 2026-11-25: Multi-debit, space-separated format
      final p1 = dailyPoints.firstWhere((p) => p.date == '2026-11-25');
      expect(p1.totalExpensePaise, 75000); // 50000 + 25000
      expect(p1.transactionCount, 2);
      expect(p1.topCategory, 'FUEL'); // 50000 FUEL > 25000 FOOD_DINING

      // 2026-11-26: Zero transactions day
      final p2 = dailyPoints.firstWhere((p) => p.date == '2026-11-26');
      expect(p2.totalExpensePaise, 0);
      expect(p2.transactionCount, 0);
      expect(p2.topCategory, 'NONE');

      // 2026-11-27: ISO T format with subseconds
      final p3 = dailyPoints.firstWhere((p) => p.date == '2026-11-27');
      expect(p3.totalExpensePaise, 120000);
      expect(p3.transactionCount, 1);
      expect(p3.topCategory, 'GROCERIES');

      // 2026-11-28: Ambiguous category safe fallback
      final p4 = dailyPoints.firstWhere((p) => p.date == '2026-11-28');
      expect(p4.totalExpensePaise, 30000);
      expect(p4.transactionCount, 1);
      expect(p4.topCategory, 'OTHER_EXPENSE');
    });

    test('Weekly expense breakdown aggregates 7 days correctly with average daily calculation', () async {
      // Reference date: Sunday 2026-11-29
      final refDate = DateTime(2026, 11, 29);
      final txRows = [
        {
          'merchant_id': merchantId,
          'transaction_type': 'DEBIT',
          'amount_minor_units': 70000,
          'occurred_at': '2026-11-23 10:00:00', // Monday
          'counterparty_name': 'Indian Oil Petrol Pump',
          'description': 'Fuel',
        },
        {
          'merchant_id': merchantId,
          'transaction_type': 'DEBIT',
          'amount_minor_units': 140000,
          'occurred_at': '2026-11-27T12:00:00', // Friday
          'counterparty_name': 'DMart Supermarket',
          'description': 'Groceries',
        },
      ];

      final mockDriver = MockExpenseDatabaseDriver(txRows);
      LocalDatabaseService.instance.reset();
      await LocalDatabaseService.instance.initialize(customDriver: mockDriver);

      final engine = LocalFinancialIntelligenceEngine(
        repository: LocalFinancialIntelligenceRepository(),
      );
      final weekly = await engine.getWeeklyExpenseBreakdown(
        merchantId: merchantId,
        referenceDate: refDate,
      );

      expect(weekly.startDate, '2026-11-23'); // Monday
      expect(weekly.endDate, '2026-11-29'); // Sunday
      expect(weekly.totalExpensePaise, 210000); // 70000 + 140000
      expect(weekly.dailyPoints.length, 7);
      expect(weekly.averageDailyExpensePaise, 30000); // 210000 ~/ 7
      expect(weekly.categoryTotalsPaise['FUEL'], 70000);
      expect(weekly.categoryTotalsPaise['GROCERIES'], 140000);
    });
  });
}
