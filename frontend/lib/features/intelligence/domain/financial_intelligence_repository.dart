/// Pure domain data records returned by [FinancialIntelligenceRepository].
/// Decoupled from SQLite column schemas and database drivers.
class LedgerTransactionRecord {
  final String transactionType;
  final int amountMinorUnits;
  final String occurredAt;
  final String? counterpartyName;
  final String? description;

  const LedgerTransactionRecord({
    required this.transactionType,
    required this.amountMinorUnits,
    required this.occurredAt,
    this.counterpartyName,
    this.description,
  });
}

class PaymentPromiseRecord {
  final String id;
  final String? counterpartyId;
  final String counterpartyName;
  final String direction;
  final String status;
  final int amountMinorUnits;
  final String currency;
  final String dueDate;

  const PaymentPromiseRecord({
    required this.id,
    this.counterpartyId,
    required this.counterpartyName,
    required this.direction,
    required this.status,
    required this.amountMinorUnits,
    required this.currency,
    required this.dueDate,
  });
}

class CounterpartyVolumeRecord {
  final String counterpartyName;
  final int totalVolumePaise;
  final int transactionCount;

  const CounterpartyVolumeRecord({
    required this.counterpartyName,
    required this.totalVolumePaise,
    required this.transactionCount,
  });
}

/// Domain repository contract for local financial intelligence queries.
abstract class FinancialIntelligenceRepository {
  Future<List<LedgerTransactionRecord>> getCanonicalTransactions({
    required String merchantId,
  });

  Future<List<LedgerTransactionRecord>> getDebitTransactionsInRange({
    required String merchantId,
    required String startDateYmd,
    required String endDateYmd,
  });

  Future<List<LedgerTransactionRecord>> getDebitTransactionsSince({
    required String merchantId,
    required String sinceDateYmd,
  });

  Future<List<PaymentPromiseRecord>> getActivePaymentPromises({
    required String merchantId,
  });

  Future<List<PaymentPromiseRecord>> getOpenIncomingPromises({
    required String merchantId,
  });

  Future<int> getPendingSupplierObligationsTotalPaise({
    required String merchantId,
  });

  Future<int> getCounterpartyCount({
    required String merchantId,
  });

  Future<List<CounterpartyVolumeRecord>> getTopCounterpartyVolumes({
    required String merchantId,
    required int limit,
  });

  Future<int> getTotalCanonicalVolumePaise({
    required String merchantId,
  });
}
