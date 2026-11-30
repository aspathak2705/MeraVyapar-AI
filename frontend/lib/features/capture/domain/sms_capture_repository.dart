/// Counterparty normalization and category override stored locally by the merchant.
class SmsCounterpartyOverride {
  final String normalizedName;
  final String? assignedCategory;

  const SmsCounterpartyOverride({
    required this.normalizedName,
    this.assignedCategory,
  });
}

/// Durable local SMS queue entry awaiting or undergoing financial validation.
class SmsQueueItem {
  final String id;
  final String merchantId;
  final String messageIdentity;
  final String senderAddress;
  final String evidenceFingerprint;
  final int messageTimestampMs;
  final String? rawBody;
  final String status;
  final int retryCount;

  const SmsQueueItem({
    required this.id,
    required this.merchantId,
    required this.messageIdentity,
    required this.senderAddress,
    required this.evidenceFingerprint,
    required this.messageTimestampMs,
    this.rawBody,
    required this.status,
    required this.retryCount,
  });
}

/// Merchant-facing capture pipeline summary (no internal paths or debug jargon).
class SmsCaptureStatusSummary {
  final int pendingCount;
  final int needsReviewCount;
  final int processedCount;
  final String? lastProcessedAt;

  const SmsCaptureStatusSummary({
    required this.pendingCount,
    required this.needsReviewCount,
    required this.processedCount,
    this.lastProcessedAt,
  });
}

/// Domain repository contract for SMS evidence ingestion, durable queue,
/// incremental sync checkpoints, and atomic canonical ledger writes.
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

  /// Enqueues an eligible SMS into the durable SQLite queue if not already recorded.
  Future<void> enqueueSmsMessage({
    required String queueId,
    required String merchantId,
    required String messageIdentity,
    required String senderAddress,
    required String evidenceFingerprint,
    required int messageTimestampMs,
    required String rawBody,
  });

  /// Recovers any interrupted 'processing' rows back to 'pending' and returns
  /// a bounded batch of retryable queue items.
  Future<List<SmsQueueItem>> fetchRetryableQueueItems({
    required String merchantId,
    int limit = 20,
  });

  Future<void> markQueueItemProcessing({required String queueId});

  Future<void> markQueueItemFailed({
    required String queueId,
    required String error,
  });

  /// Marks a queue item in a terminal state ('processed', 'duplicate', 'ignored', 'needs_review').
  /// Minimizes raw SMS retention by clearing raw_body when terminal and no review is needed.
  Future<void> markQueueItemTerminal({
    required String queueId,
    required String status,
    String? associatedTxId,
    bool clearRawBody = true,
  });

  Future<int?> getLastSyncedTimestampMs({required String merchantId});

  Future<void> updateSyncCheckpoint({
    required String merchantId,
    required int lastSyncedTimestampMs,
  });

  Future<SmsCaptureStatusSummary> getCaptureStatusSummary({
    required String merchantId,
  });

  /// Atomically persists evidence metadata, transaction candidate, optional canonical transaction,
  /// and updates the durable queue item status in a single SQLite transaction.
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
    String? queueId,
  });
}
