import '../../../core/database/local_database_schema.dart';
import '../../../core/database/local_database_service.dart';
import '../domain/sms_capture_repository.dart';

/// SQLite implementation of [SmsCaptureRepository].
/// Encapsulates all SMS capture, durable queue, checkpointing, tombstone,
/// deduplication, and atomic ledger persistence queries.
class LocalSmsCaptureRepository implements SmsCaptureRepository {
  final LocalDatabaseService _dbService;

  LocalSmsCaptureRepository({LocalDatabaseService? dbService})
      : _dbService = dbService ?? LocalDatabaseService.instance;

  Future<LocalDatabaseDriver?> _ensureDriver() async {
    if (!_dbService.isInitialized) {
      await _dbService.initialize();
    }
    return _dbService.driver;
  }

  @override
  Future<String?> getActiveMerchantId() async {
    final driver = await _ensureDriver();
    if (driver == null) return null;

    final merchantRows = await driver.query(
      '''
      SELECT id FROM ${LocalDatabaseSchema.tableMerchantProfile}
      WHERE status = 'ACTIVE'
      LIMIT 1
      ''',
    );
    if (merchantRows.isEmpty) return null;
    return merchantRows.first['id'] as String?;
  }

  @override
  Future<bool> isEvidenceTombstoned({
    required String merchantId,
    required String idempotencyKey,
    required String bankRefNo,
  }) async {
    final driver = await _ensureDriver();
    if (driver == null) return false;

    final tombstoneRows = await driver.query(
      '''
      SELECT id FROM ${LocalDatabaseSchema.tableEvidenceTombstones}
      WHERE merchant_id = ? AND (
        evidence_fingerprint = ? OR
        (source_reference IS NOT NULL AND source_reference != '' AND source_reference = ?)
      )
      ''',
      [merchantId, idempotencyKey, bankRefNo],
    );
    return tombstoneRows.isNotEmpty;
  }

  @override
  Future<bool> isCanonicalTransactionDuplicate({
    required String merchantId,
    required String idempotencyKey,
    required String bankRefNo,
    required String transactionType,
  }) async {
    final driver = await _ensureDriver();
    if (driver == null) return false;

    // Distinguishes Evidence Identity (idempotencyKey) vs Financial Event Identity (bankRefNo + transaction_type)
    final existingCanonical = await driver.query(
      '''
      SELECT id FROM ${LocalDatabaseSchema.tableCanonicalTransactions}
      WHERE merchant_id = ? AND (
        idempotency_key = ? OR
        (transaction_reference IS NOT NULL AND transaction_reference != '' AND transaction_reference = ? AND transaction_type = ?)
      )
      ''',
      [merchantId, idempotencyKey, bankRefNo, transactionType],
    );
    return existingCanonical.isNotEmpty;
  }

  @override
  Future<SmsCounterpartyOverride?> getCounterpartyOverride({
    required String merchantId,
    required String rawCounterpartyAlias,
  }) async {
    final driver = await _ensureDriver();
    if (driver == null) return null;

    final overrideRows = await driver.query(
      '''
      SELECT normalized_name, assigned_category
      FROM ${LocalDatabaseSchema.tableCounterpartyOverrides}
      WHERE merchant_id = ? AND raw_counterparty_alias = ?
      ''',
      [merchantId, rawCounterpartyAlias.toLowerCase().trim()],
    );
    if (overrideRows.isEmpty) return null;

    return SmsCounterpartyOverride(
      normalizedName: overrideRows.first['normalized_name'] as String,
      assignedCategory: overrideRows.first['assigned_category'] as String?,
    );
  }

  @override
  Future<void> enqueueSmsMessage({
    required String queueId,
    required String merchantId,
    required String messageIdentity,
    required String senderAddress,
    required String evidenceFingerprint,
    required int messageTimestampMs,
    required String rawBody,
  }) async {
    final driver = await _ensureDriver();
    if (driver == null) return;

    final nowIso = DateTime.now().toUtc().toIso8601String();
    await driver.execute(
      '''
      INSERT OR IGNORE INTO ${LocalDatabaseSchema.tableSmsProcessingQueue} (
        id, merchant_id, message_identity, sender_address, evidence_fingerprint,
        message_timestamp_ms, raw_body, status, retry_count, created_at, updated_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, 'pending', 0, ?, ?)
      ''',
      [
        queueId,
        merchantId,
        messageIdentity,
        senderAddress,
        evidenceFingerprint,
        messageTimestampMs,
        rawBody,
        nowIso,
        nowIso,
      ],
    );
  }

  @override
  Future<List<SmsQueueItem>> fetchRetryableQueueItems({
    required String merchantId,
    int limit = 20,
  }) async {
    final driver = await _ensureDriver();
    if (driver == null) return [];

    final nowIso = DateTime.now().toUtc().toIso8601String();

    // Crash recovery: reset stale 'processing' items back to 'pending' so interrupted work resumes safely
    await driver.execute(
      '''
      UPDATE ${LocalDatabaseSchema.tableSmsProcessingQueue}
      SET status = 'pending', updated_at = ?
      WHERE merchant_id = ? AND status = 'processing' AND retry_count < 3
      ''',
      [nowIso, merchantId],
    );

    final rows = await driver.query(
      '''
      SELECT * FROM ${LocalDatabaseSchema.tableSmsProcessingQueue}
      WHERE merchant_id = ? AND status IN ('pending', 'failed') AND retry_count < 3
      ORDER BY message_timestamp_ms ASC
      LIMIT ?
      ''',
      [merchantId, limit],
    );

    return rows.map((r) {
      return SmsQueueItem(
        id: r['id'] as String,
        merchantId: r['merchant_id'] as String,
        messageIdentity: r['message_identity'] as String,
        senderAddress: r['sender_address'] as String? ?? 'SMS',
        evidenceFingerprint: r['evidence_fingerprint'] as String,
        messageTimestampMs: r['message_timestamp_ms'] as int? ?? 0,
        rawBody: r['raw_body'] as String?,
        status: r['status'] as String? ?? 'pending',
        retryCount: r['retry_count'] as int? ?? 0,
      );
    }).toList();
  }

  @override
  Future<void> markQueueItemProcessing({required String queueId}) async {
    final driver = await _ensureDriver();
    if (driver == null) return;

    final nowIso = DateTime.now().toUtc().toIso8601String();
    await driver.execute(
      '''
      UPDATE ${LocalDatabaseSchema.tableSmsProcessingQueue}
      SET status = 'processing', updated_at = ?
      WHERE id = ?
      ''',
      [nowIso, queueId],
    );
  }

  @override
  Future<void> markQueueItemFailed({
    required String queueId,
    required String error,
  }) async {
    final driver = await _ensureDriver();
    if (driver == null) return;

    final nowIso = DateTime.now().toUtc().toIso8601String();
    // Sanitize error length so no sensitive SMS body leaks into last_error
    final safeError = error.length > 160 ? error.substring(0, 160) : error;
    await driver.execute(
      '''
      UPDATE ${LocalDatabaseSchema.tableSmsProcessingQueue}
      SET status = 'failed', retry_count = retry_count + 1, last_error = ?, updated_at = ?
      WHERE id = ?
      ''',
      [safeError, nowIso, queueId],
    );
  }

  @override
  Future<void> markQueueItemTerminal({
    required String queueId,
    required String status,
    String? associatedTxId,
    bool clearRawBody = true,
  }) async {
    final driver = await _ensureDriver();
    if (driver == null) return;

    final nowIso = DateTime.now().toUtc().toIso8601String();
    if (clearRawBody) {
      await driver.execute(
        '''
        UPDATE ${LocalDatabaseSchema.tableSmsProcessingQueue}
        SET status = ?, associated_tx_id = COALESCE(?, associated_tx_id), raw_body = NULL, updated_at = ?
        WHERE id = ?
        ''',
        [status, associatedTxId, nowIso, queueId],
      );
    } else {
      await driver.execute(
        '''
        UPDATE ${LocalDatabaseSchema.tableSmsProcessingQueue}
        SET status = ?, associated_tx_id = COALESCE(?, associated_tx_id), updated_at = ?
        WHERE id = ?
        ''',
        [status, associatedTxId, nowIso, queueId],
      );
    }
  }

  @override
  Future<int?> getLastSyncedTimestampMs({required String merchantId}) async {
    final driver = await _ensureDriver();
    if (driver == null) return null;

    final rows = await driver.query(
      '''
      SELECT last_synced_timestamp_ms FROM ${LocalDatabaseSchema.tableSmsSyncCheckpoints}
      WHERE merchant_id = ?
      ''',
      [merchantId],
    );
    if (rows.isEmpty) return null;
    return rows.first['last_synced_timestamp_ms'] as int?;
  }

  @override
  Future<void> updateSyncCheckpoint({
    required String merchantId,
    required int lastSyncedTimestampMs,
  }) async {
    final driver = await _ensureDriver();
    if (driver == null) return;

    final nowIso = DateTime.now().toUtc().toIso8601String();
    await driver.execute(
      '''
      INSERT INTO ${LocalDatabaseSchema.tableSmsSyncCheckpoints} (
        merchant_id, last_synced_timestamp_ms, last_processed_at
      ) VALUES (?, ?, ?)
      ON CONFLICT(merchant_id) DO UPDATE SET
        last_synced_timestamp_ms = MAX(last_synced_timestamp_ms, excluded.last_synced_timestamp_ms),
        last_processed_at = excluded.last_processed_at
      ''',
      [merchantId, lastSyncedTimestampMs, nowIso],
    );
  }

  @override
  Future<SmsCaptureStatusSummary> getCaptureStatusSummary({
    required String merchantId,
  }) async {
    final driver = await _ensureDriver();
    if (driver == null) {
      return const SmsCaptureStatusSummary(
        pendingCount: 0,
        needsReviewCount: 0,
        processedCount: 0,
      );
    }

    int pending = 0;
    int needsReview = 0;
    int processed = 0;

    try {
      final rows = await driver.query(
        '''
        SELECT status, COUNT(*) as cnt
        FROM ${LocalDatabaseSchema.tableSmsProcessingQueue}
        WHERE merchant_id = ?
        GROUP BY status
        ''',
        [merchantId],
      );
      for (final r in rows) {
        final st = r['status'] as String? ?? '';
        final cnt = (r['cnt'] as num?)?.toInt() ?? 0;
        if (st == 'pending' || st == 'processing' || st == 'failed') {
          pending += cnt;
        } else if (st == 'needs_review') {
          needsReview += cnt;
        } else if (st == 'processed') {
          processed += cnt;
        }
      }
    } catch (_) {}

    String? lastProcessedAt;
    try {
      final cpRows = await driver.query(
        '''
        SELECT last_processed_at FROM ${LocalDatabaseSchema.tableSmsSyncCheckpoints}
        WHERE merchant_id = ?
        ''',
        [merchantId],
      );
      if (cpRows.isNotEmpty) {
        lastProcessedAt = cpRows.first['last_processed_at'] as String?;
      }
    } catch (_) {}

    return SmsCaptureStatusSummary(
      pendingCount: pending,
      needsReviewCount: needsReview,
      processedCount: processed,
      lastProcessedAt: lastProcessedAt,
    );
  }

  @override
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
  }) async {
    final driver = await _ensureDriver();
    if (driver == null) return;

    await driver.transaction((txn) async {
      // 1. Persist to Evidence Metadata (never stores raw SMS body)
      await txn.execute(
        '''
        INSERT OR IGNORE INTO ${LocalDatabaseSchema.tableEvidenceMetadata} (
          id, merchant_id, filename, mime_type, file_size_bytes,
          sha256_hash, storage_relative_path, captured_at, source_type
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
        ''',
        [
          evidenceId,
          merchantId,
          'sms_${DateTime.tryParse(occurredIso)?.millisecondsSinceEpoch ?? 0}.txt',
          'text/plain',
          rawBodyLength,
          shaHash,
          'evidence/sms_$shaHash.txt',
          occurredIso,
          'SMS',
        ],
      );

      // 2. Persist to Transaction Candidates
      await txn.execute(
        '''
        INSERT OR IGNORE INTO ${LocalDatabaseSchema.tableTransactionCandidates} (
          id, merchant_id, primary_evidence_id, transaction_type,
          amount_minor_units, currency, transaction_timestamp,
          counterparty_name, payment_mode, description,
          lifecycle_status, created_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ''',
        [
          candidateId,
          merchantId,
          evidenceId,
          transactionType,
          amountPaise,
          'INR',
          occurredIso,
          effectiveCounterparty,
          paymentMode,
          description,
          candidateStatus,
          nowIso,
          nowIso,
        ],
      );

      // 3. Persist to Canonical Transactions atomically if validated
      if (commitToCanonicalLedger) {
        await txn.execute(
          '''
          INSERT OR IGNORE INTO ${LocalDatabaseSchema.tableCanonicalTransactions} (
            id, merchant_id, amount_minor_units, currency, transaction_type,
            payment_mode, counterparty_name, counterparty_id, transaction_reference,
            description, occurred_at, reconciliation_status, source_type,
            source_provider, is_simulated, idempotency_key, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
          ''',
          [
            txId,
            merchantId,
            amountPaise,
            'INR',
            transactionType,
            paymentMode,
            effectiveCounterparty,
            null,
            bankRefNo.isNotEmpty ? bankRefNo : null,
            description,
            occurredIso,
            'SETTLED',
            'SMS',
            sourceProvider,
            0,
            idempotencyKey,
            nowIso,
            nowIso,
          ],
        );
      }

      // 4. Atomically update durable queue item if present and minimize raw SMS retention
      if (queueId != null) {
        final terminalStatus = commitToCanonicalLedger ? 'processed' : 'needs_review';
        await txn.execute(
          '''
          UPDATE ${LocalDatabaseSchema.tableSmsProcessingQueue}
          SET status = ?,
              associated_tx_id = ?,
              raw_body = CASE WHEN ? = 'processed' THEN NULL ELSE raw_body END,
              updated_at = ?
          WHERE id = ?
          ''',
          [
            terminalStatus,
            commitToCanonicalLedger ? txId : null,
            terminalStatus,
            nowIso,
            queueId,
          ],
        );
      }
    });
  }
}
