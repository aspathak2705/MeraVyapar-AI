/// Counterparty normalization and category override stored locally by the merchant.
class SmsCounterpartyOverride {
  final String normalizedName;
  final String? assignedCategory;

  const SmsCounterpartyOverride({
    required this.normalizedName,
    this.assignedCategory,
  });
}

/// Domain repository contract for SMS evidence ingestion and canonical ledger checks.
/// Decouples VyaparSutra ingestion orchestration from raw SQLite queries.
abstract class SmsCaptureRepository {
  Future<String?> getActiveMerchantId();

  Future<bool> isEvidenceTombstoned({
    required String merchantId,
    required String idempotencyKey,
    required String bankRefNo,
  });

  Future<bool> isCanonicalTransactionDuplicate({
    required String merchantId,
    required String idempotencyKey,
    required String bankRefNo,
    required String transactionType,
  });

  Future<SmsCounterpartyOverride?> getCounterpartyOverride({
    required String merchantId,
    required String rawCounterpartyAlias,
  });

  Future<void> persistCapturedSms({
    required String merchantId,
    required String evidenceId,
    required String candidateId,
    required String txId,
    required String idempotencyKey,
    required String shaHash,
    required String occurredIso,
    required String nowIso,
    required int rawBodyLength,
    required String transactionType,
    required int amountPaise,
    required String paymentMode,
    required String effectiveCounterparty,
    required String bankRefNo,
    required String sourceProvider,
    required String description,
    required String candidateStatus,
    required bool commitToCanonicalLedger,
  });
}
