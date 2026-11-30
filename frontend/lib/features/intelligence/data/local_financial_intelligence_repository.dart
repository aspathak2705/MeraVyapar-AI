import '../../../core/database/local_database_schema.dart';
import '../../../core/database/local_database_service.dart';
import '../domain/financial_intelligence_repository.dart';

/// SQLite implementation of [FinancialIntelligenceRepository].
/// Encapsulates all local database queries and row mapping outside the domain engine.
class LocalFinancialIntelligenceRepository implements FinancialIntelligenceRepository {
  final LocalDatabaseService _dbService;

  LocalFinancialIntelligenceRepository({LocalDatabaseService? dbService})
      : _dbService = dbService ?? LocalDatabaseService.instance;

  @override
  Future<List<LedgerTransactionRecord>> getCanonicalTransactions({
    required String merchantId,
  }) async {
    final driver = _dbService.driver;
    if (driver == null) throw StateError('Local database driver not initialized');

    final rows = await driver.query(
      '''
      SELECT transaction_type, amount_minor_units, occurred_at
      FROM ${LocalDatabaseSchema.tableCanonicalTransactions}
      WHERE merchant_id = ?
      ORDER BY occurred_at ASC
      ''',
      [merchantId],
    );

    return rows.map((r) {
      return LedgerTransactionRecord(
        transactionType: (r['transaction_type'] as String?)?.toUpperCase() ?? 'UNKNOWN',
        amountMinorUnits: r['amount_minor_units'] as int? ?? 0,
        occurredAt: r['occurred_at'] as String? ?? '',
      );
    }).toList();
  }

  @override
  Future<List<LedgerTransactionRecord>> getDebitTransactionsInRange({
    required String merchantId,
    required String startDateYmd,
    required String endDateYmd,
  }) async {
    final driver = _dbService.driver;
    if (driver == null) return [];

    final rows = await driver.query(
      '''
      SELECT amount_minor_units, occurred_at, counterparty_name, description
      FROM ${LocalDatabaseSchema.tableCanonicalTransactions}
      WHERE merchant_id = ?
        AND transaction_type IN ('DEBIT', 'MONEY_OUT')
        AND substr(occurred_at, 1, 10) >= ? AND substr(occurred_at, 1, 10) <= ?
      ORDER BY occurred_at ASC
      ''',
      [merchantId, startDateYmd, endDateYmd],
    );

    return rows.map((r) {
      return LedgerTransactionRecord(
        transactionType: 'DEBIT',
        amountMinorUnits: r['amount_minor_units'] as int? ?? 0,
        occurredAt: (r['occurred_at'] as String? ?? '').trim(),
        counterpartyName: r['counterparty_name'] as String?,
        description: r['description'] as String?,
      );
    }).toList();
  }

  @override
  Future<List<LedgerTransactionRecord>> getDebitTransactionsSince({
    required String merchantId,
    required String sinceDateYmd,
  }) async {
    final driver = _dbService.driver;
    if (driver == null) return [];

    final rows = await driver.query(
      '''
      SELECT amount_minor_units, counterparty_name, description
      FROM ${LocalDatabaseSchema.tableCanonicalTransactions}
      WHERE merchant_id = ?
        AND transaction_type IN ('DEBIT', 'MONEY_OUT')
        AND substr(occurred_at, 1, 10) >= ?
      ''',
      [merchantId, sinceDateYmd],
    );

    return rows.map((r) {
      return LedgerTransactionRecord(
        transactionType: 'DEBIT',
        amountMinorUnits: r['amount_minor_units'] as int? ?? 0,
        occurredAt: '',
        counterpartyName: r['counterparty_name'] as String?,
        description: r['description'] as String?,
      );
    }).toList();
  }

  @override
  Future<List<PaymentPromiseRecord>> getActivePaymentPromises({
    required String merchantId,
  }) async {
    final driver = _dbService.driver;
    if (driver == null) throw StateError('Local database driver not initialized');

    final rows = await driver.query(
      '''
      SELECT id, counterparty_id, counterparty_name, direction, status, amount_minor_units, currency, due_date
      FROM ${LocalDatabaseSchema.tablePaymentPromises}
      WHERE merchant_id = ? AND status != 'CANCELLED'
      ''',
      [merchantId],
    );

    return rows.map((pr) {
      return PaymentPromiseRecord(
        id: pr['id'] as String? ?? '',
        counterpartyId: pr['counterparty_id'] as String?,
        counterpartyName: pr['counterparty_name'] as String? ?? 'Counterparty',
        direction: (pr['direction'] as String?)?.toUpperCase() ?? 'EXPECTED_INCOMING',
        status: (pr['status'] as String?)?.toUpperCase() ?? 'OPEN',
        amountMinorUnits: pr['amount_minor_units'] as int? ?? 0,
        currency: pr['currency'] as String? ?? 'INR',
        dueDate: pr['due_date'] as String? ?? '',
      );
    }).toList();
  }

  @override
  Future<List<PaymentPromiseRecord>> getOpenIncomingPromises({
    required String merchantId,
  }) async {
    final driver = _dbService.driver;
    if (driver == null) return [];

    final rows = await driver.query(
      '''
      SELECT p.*
      FROM ${LocalDatabaseSchema.tablePaymentPromises} p
      WHERE p.merchant_id = ?
        AND UPPER(p.direction) = 'EXPECTED_INCOMING'
        AND UPPER(p.status) NOT IN ('FULFILLED', 'CANCELLED', 'SETTLED')
      ORDER BY p.due_date ASC
      ''',
      [merchantId],
    );

    return rows.map((r) {
      return PaymentPromiseRecord(
        id: r['id'] as String,
        counterpartyId: r['counterparty_id'] as String?,
        counterpartyName: r['counterparty_name'] as String? ?? 'Counterparty',
        direction: 'EXPECTED_INCOMING',
        status: (r['status'] as String? ?? 'OPEN').toUpperCase(),
        amountMinorUnits: r['amount_minor_units'] as int? ?? 0,
        currency: r['currency'] as String? ?? 'INR',
        dueDate: r['due_date'] as String? ?? '',
      );
    }).toList();
  }

  @override
  Future<int> getPendingSupplierObligationsTotalPaise({
    required String merchantId,
  }) async {
    final driver = _dbService.driver;
    if (driver == null) return 0;

    int totalPaise = 0;
    try {
      final obligationRows = await driver.query(
        '''
        SELECT outstanding_minor_units, status
        FROM ${LocalDatabaseSchema.tableSupplierObligations}
        WHERE merchant_id = ? AND status != 'FULFILLED'
        ''',
        [merchantId],
      );
      for (final ob in obligationRows) {
        totalPaise += ob['outstanding_minor_units'] as int? ?? 0;
      }
    } catch (_) {}

    return totalPaise;
  }

  @override
  Future<int> getCounterpartyCount({
    required String merchantId,
  }) async {
    final driver = _dbService.driver;
    if (driver == null) return 0;

    final cpRows = await driver.query(
      '''
      SELECT COUNT(*) as count FROM ${LocalDatabaseSchema.tableFinancialCounterparties}
      WHERE merchant_id = ?
      ''',
      [merchantId],
    );
    return cpRows.isNotEmpty ? (cpRows.first['count'] as int? ?? 0) : 0;
  }

  @override
  Future<List<CounterpartyVolumeRecord>> getTopCounterpartyVolumes({
    required String merchantId,
    required int limit,
  }) async {
    final driver = _dbService.driver;
    if (driver == null) return [];

    final rows = await driver.query(
      '''
      SELECT counterparty_name, SUM(amount_minor_units) as total_volume, COUNT(*) as tx_count
      FROM ${LocalDatabaseSchema.tableCanonicalTransactions}
      WHERE merchant_id = ? AND counterparty_name IS NOT NULL
      GROUP BY counterparty_name
      ORDER BY total_volume DESC
      LIMIT ?
      ''',
      [merchantId, limit],
    );

    return rows.map((r) {
      return CounterpartyVolumeRecord(
        counterpartyName: r['counterparty_name'] as String? ?? 'Unknown',
        totalVolumePaise: r['total_volume'] as int? ?? 0,
        transactionCount: r['tx_count'] as int? ?? 0,
      );
    }).toList();
  }

  @override
  Future<int> getTotalCanonicalVolumePaise({
    required String merchantId,
  }) async {
    final driver = _dbService.driver;
    if (driver == null) return 1;

    final totalRows = await driver.query(
      '''
      SELECT SUM(amount_minor_units) as grand_total
      FROM ${LocalDatabaseSchema.tableCanonicalTransactions}
      WHERE merchant_id = ?
      ''',
      [merchantId],
    );
    return totalRows.isNotEmpty ? (totalRows.first['grand_total'] as int? ?? 1) : 1;
  }
}
