import '../../../core/database/local_database_schema.dart';
import '../../../core/database/local_database_service.dart';
import '../domain/sms_capture_repository.dart';

/// SQLite implementation of [SmsCaptureRepository].
/// Encapsulates all SMS capture, tombstone, deduplication, and ledger persistence queries.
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
  }) async {
    final driver = await _ensureDriver();
    if (driver == null) return;

    // 1. Persist to Evidence Metadata
    await driver.execute(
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
    await driver.execute(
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

    if (!commitToCanonicalLedger) {
      return;
    }

    // 3. Persist to Canonical Transactions (Direct Ledger & Cash-Flow Integration)
    await driver.execute(
      '''
      INSERT INTO ${LocalDatabaseSchema.tableCanonicalTransactions} (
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
}
