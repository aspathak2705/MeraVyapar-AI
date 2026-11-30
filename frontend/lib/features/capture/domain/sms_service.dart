import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:crypto/crypto.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:telephony/telephony.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/local_database_service.dart';
import '../data/local_sms_capture_repository.dart';
import 'sms_capture_repository.dart';
import 'sms_parser.dart';

/// Deterministic ID to avoid duplicate entries between live broadcasts and inbox sync.
String smsIdentity(SmsMessage message, {bool receiptTime = false}) {
  final timestamp = !receiptTime && (message.dateSent ?? 0) > 0
      ? message.dateSent
      : message.date;
  return 'sms:${message.address}:$timestamp:${message.body}';
}

/// Must be a top-level function for telephony background isolate execution.
@pragma('vm:entry-point')
Future<void> backgroundMessageHandler(SmsMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();

  final body = message.body;
  if (body == null || body.trim().isEmpty) return;

  // Lightweight relevance filter: never store OTPs or non-financial SMS in SQLite
  final parsed = SmsParser.parse(body);
  if (parsed == null || !parsed.isEligible) return;

  final id = smsIdentity(message);
  final int msgTsMs;
  final DateTime date;
  if (message.dateSent != null && message.dateSent! > 0) {
    msgTsMs = message.dateSent!;
    date = DateTime.fromMillisecondsSinceEpoch(msgTsMs, isUtc: true);
  } else if (message.date != null && message.date! > 0) {
    msgTsMs = message.date!;
    date = DateTime.fromMillisecondsSinceEpoch(msgTsMs, isUtc: true);
  } else {
    date = DateTime.now().toUtc();
    msgTsMs = date.millisecondsSinceEpoch;
  }

  await SmsService.enqueueAndProcessSms(
    smsId: id,
    parsed: parsed,
    senderAddress: message.address ?? 'SMS',
    occurredAt: date,
    messageTimestampMs: msgTsMs,
    rawBody: body,
  );
}

class SmsService {
  static final SmsService _instance = SmsService._internal();
  factory SmsService() => _instance;
  SmsService._internal();

  final Telephony _telephony = Telephony.instance;
  bool _listening = false;
  Future<int>? _sync;

  bool get isListening => _listening;

  bool get isPlatformSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Check runtime SMS permissions
  Future<bool> checkSmsPermissions() async {
    if (!isPlatformSupported) return false;
    try {
      final status = await Permission.sms.status;
      return status.isGranted;
    } catch (_) {
      return false;
    }
  }

  /// Request runtime SMS permissions
  Future<bool> requestSmsPermissions() async {
    if (!isPlatformSupported) return false;
    try {
      final status = await Permission.sms.request();
      return status.isGranted;
    } catch (_) {
      return false;
    }
  }

  /// Subscribe to incoming SMS broadcasts (foreground & background).
  /// Does not trigger a full inbox scan on registration.
  void startListening() {
    if (!isPlatformSupported) return;
    if (_listening) return;

    try {
      _telephony.listenIncomingSms(
        onNewMessage: (SmsMessage message) {
          backgroundMessageHandler(message);
        },
        onBackgroundMessage: backgroundMessageHandler,
      );
      _listening = true;
    } catch (e) {
      debugPrint('SMS listener registration failed: ${e.runtimeType}');
    }
  }

  /// Bounded, checkpointed incremental SMS recovery.
  /// Never replays the entire 30-day inbox on routine app resume; uses the
  /// durable SQLite checkpoint unless [fullRecovery] is explicitly requested.
  Future<int> syncInbox({
    bool fullRecovery = false,
    SmsCaptureRepository? repository,
    LocalDatabaseService? dbService,
  }) =>
      _sync ??= _syncInbox(
        fullRecovery: fullRecovery,
        repository: repository,
        dbService: dbService,
      ).whenComplete(() {
        _sync = null;
      });

  Future<int> _syncInbox({
    required bool fullRecovery,
    SmsCaptureRepository? repository,
    LocalDatabaseService? dbService,
  }) async {
    if (!isPlatformSupported) return 0;
    int committedCount = 0;
    try {
      final granted = await checkSmsPermissions();
      if (!granted) return 0;

      final repo = repository ?? LocalSmsCaptureRepository(dbService: dbService);
      final merchantId = await repo.getActiveMerchantId();
      if (merchantId == null) return 0;

      final lastCheckpointMs = await repo.getLastSyncedTimestampMs(merchantId: merchantId);
      final int sinceMs;
      if (fullRecovery) {
        sinceMs = DateTime.now().subtract(const Duration(days: 30)).millisecondsSinceEpoch;
      } else if (lastCheckpointMs != null && lastCheckpointMs > 0) {
        // Overlap by 60 seconds to avoid missing boundary-second SMS; idempotency prevents duplicates
        sinceMs = lastCheckpointMs > 60000 ? lastCheckpointMs - 60000 : 0;
      } else {
        sinceMs = DateTime.now().subtract(const Duration(days: 7)).millisecondsSinceEpoch;
      }

      final messages = await _telephony.getInboxSms(
        columns: [
          SmsColumn.ADDRESS,
          SmsColumn.BODY,
          SmsColumn.DATE,
          SmsColumn.DATE_SENT,
        ],
        filter: SmsFilter.where(SmsColumn.DATE)
            .greaterThanOrEqualTo(sinceMs.toString()),
        sortOrder: [OrderBy(SmsColumn.DATE, sort: Sort.ASC)],
      );

      // Bound per-sync batch size for low-resource Android memory safety.
      // Process the OLDEST [maxBatch] messages first (since sorted ASC) so the
      // checkpoint advances chronologically without skipping earlier messages.
      const int maxBatch = 100;
      final boundedMessages = messages.length > maxBatch
          ? messages.sublist(0, maxBatch)
          : messages;

      int maxSeenTsMs = lastCheckpointMs ?? 0;

      for (final msg in boundedMessages) {
        final ts = (msg.dateSent != null && msg.dateSent! > 0)
            ? msg.dateSent!
            : (msg.date ?? 0);
        if (ts > maxSeenTsMs) maxSeenTsMs = ts;

        final body = msg.body;
        if (body == null || body.trim().isEmpty) continue;

        final parsed = SmsParser.parse(body);
        if (parsed == null || !parsed.isEligible) continue;

        final id = smsIdentity(msg);
        final occurredAt = ts > 0
            ? DateTime.fromMillisecondsSinceEpoch(ts, isUtc: true)
            : DateTime.now().toUtc();

        final committed = await enqueueAndProcessSms(
          smsId: id,
          parsed: parsed,
          senderAddress: msg.address ?? 'SMS',
          occurredAt: occurredAt,
          messageTimestampMs: ts,
          rawBody: body,
          repository: repo,
        );
        if (committed) committedCount++;
      }

      if (maxSeenTsMs > (lastCheckpointMs ?? 0)) {
        await repo.updateSyncCheckpoint(
          merchantId: merchantId,
          lastSyncedTimestampMs: maxSeenTsMs,
        );
      } else {
        await repo.updateSyncCheckpoint(
          merchantId: merchantId,
          lastSyncedTimestampMs: lastCheckpointMs ?? DateTime.now().toUtc().millisecondsSinceEpoch,
        );
      }
    } catch (error) {
      debugPrint('SMS incremental sync failed: ${error.runtimeType}');
    }
    return committedCount;
  }

  /// Processes any pending or interrupted queue items from SQLite (crash recovery).
  /// Returns the number of newly committed canonical transactions.
  static Future<int> processPendingQueue({
    SmsCaptureRepository? repository,
    LocalDatabaseService? dbService,
    int limit = 20,
  }) async {
    final repo = repository ?? LocalSmsCaptureRepository(dbService: dbService);
    final merchantId = await repo.getActiveMerchantId();
    if (merchantId == null) return 0;

    final items = await repo.fetchRetryableQueueItems(
      merchantId: merchantId,
      limit: limit,
    );
    if (items.isEmpty) return 0;

    int committedCount = 0;
    for (final item in items) {
      await repo.markQueueItemProcessing(queueId: item.id);
      try {
        final rawBody = item.rawBody;
        if (rawBody == null || rawBody.trim().isEmpty) {
          await repo.markQueueItemTerminal(
            queueId: item.id,
            status: 'ignored',
            clearRawBody: true,
          );
          continue;
        }

        final parsed = SmsParser.parse(rawBody);
        if (parsed == null || !parsed.isEligible) {
          await repo.markQueueItemTerminal(
            queueId: item.id,
            status: 'ignored',
            clearRawBody: true,
          );
          continue;
        }

        final occurredAt = item.messageTimestampMs > 0
            ? DateTime.fromMillisecondsSinceEpoch(item.messageTimestampMs, isUtc: true)
            : DateTime.now().toUtc();

        final committed = await persistParsedSmsTransaction(
          smsId: item.messageIdentity,
          parsed: parsed,
          senderAddress: item.senderAddress,
          occurredAt: occurredAt,
          rawBody: rawBody,
          repository: repo,
          queueId: item.id,
        );
        if (committed) committedCount++;
      } catch (e) {
        await repo.markQueueItemFailed(
          queueId: item.id,
          error: e.runtimeType.toString(),
        );
      }
    }

    return committedCount;
  }

  /// Resume listener, recover pending queue items, and run incremental delta sync.
  /// Returns total newly committed canonical transactions so UI can refresh if > 0.
  Future<int> resume({
    SmsCaptureRepository? repository,
    LocalDatabaseService? dbService,
  }) async {
    if (!isPlatformSupported) return 0;
    int committed = await processPendingQueue(
      repository: repository,
      dbService: dbService,
    );
    final granted = await checkSmsPermissions();
    if (granted) {
      startListening();
      committed += await syncInbox(
        fullRecovery: false,
        repository: repository,
        dbService: dbService,
      );
    }
    return committed;
  }

  /// Durably enqueues an eligible SMS into SQLite first, then processes it atomically.
  /// Guarantees crash recovery if processing is interrupted mid-flight.
  static Future<bool> enqueueAndProcessSms({
    required String smsId,
    required ParsedSmsTransaction parsed,
    required String senderAddress,
    required DateTime occurredAt,
    required int messageTimestampMs,
    required String rawBody,
    SmsCaptureRepository? repository,
    LocalDatabaseService? dbService,
  }) async {
    final repo = repository ?? LocalSmsCaptureRepository(dbService: dbService);
    final merchantId = await repo.getActiveMerchantId();
    if (merchantId == null) return false;

    final shaHash = sha256.convert(utf8.encode(smsId)).toString();
    final idempotencyKey = 'sms_$shaHash';
    final queueId = const Uuid().v4();

    await repo.enqueueSmsMessage(
      queueId: queueId,
      merchantId: merchantId,
      messageIdentity: smsId,
      senderAddress: senderAddress,
      evidenceFingerprint: idempotencyKey,
      messageTimestampMs: messageTimestampMs,
      rawBody: rawBody,
    );

    try {
      final committed = await persistParsedSmsTransaction(
        smsId: smsId,
        parsed: parsed,
        senderAddress: senderAddress,
        occurredAt: occurredAt,
        rawBody: rawBody,
        repository: repo,
        queueId: queueId,
      );
      await repo.updateSyncCheckpoint(
        merchantId: merchantId,
        lastSyncedTimestampMs: messageTimestampMs,
      );
      return committed;
    } catch (e) {
      await repo.markQueueItemFailed(
        queueId: queueId,
        error: e.runtimeType.toString(),
      );
      return false;
    }
  }

  /// Core database persistence implementation for parsed SMS transactions.
  /// Delegates all SQL queries to [SmsCaptureRepository] while preserving
  /// deterministic identity, tombstone checks, and Financial Integrity Gate rules.
  static Future<bool> persistParsedSmsTransaction({
    required String smsId,
    required ParsedSmsTransaction parsed,
    required String senderAddress,
    required DateTime occurredAt,
    required String rawBody,
    SmsCaptureRepository? repository,
    LocalDatabaseService? dbService,
    String? queueId,
  }) async {
    final repo = repository ?? LocalSmsCaptureRepository(dbService: dbService);

    // 1. Locate active merchant ID
    final merchantId = await repo.getActiveMerchantId();
    if (merchantId == null) {
      return false;
    }

    // 2. Deterministic Idempotency Key & Evidence Fingerprint
    final shaHash = sha256.convert(utf8.encode(smsId)).toString();
    final idempotencyKey = 'sms_$shaHash';

    // 3. Deletion Tombstone Check (Prevent resurrecting merchant-deleted items)
    final isTombstoned = await repo.isEvidenceTombstoned(
      merchantId: merchantId,
      idempotencyKey: idempotencyKey,
      bankRefNo: parsed.bankRefNo,
    );
    if (isTombstoned) {
      if (queueId != null) {
        await repo.markQueueItemTerminal(
          queueId: queueId,
          status: 'duplicate',
          clearRawBody: true,
        );
      }
      return false; // Tombstoned by merchant
    }

    // 4. Duplicate Check in Canonical Transactions
    // Distinguishes Evidence Identity (idempotencyKey) vs Financial Event Identity (bankRefNo + transaction_type)
    final isDuplicate = await repo.isCanonicalTransactionDuplicate(
      merchantId: merchantId,
      idempotencyKey: idempotencyKey,
      bankRefNo: parsed.bankRefNo,
      transactionType: parsed.type,
    );
    if (isDuplicate) {
      if (queueId != null) {
        await repo.markQueueItemTerminal(
          queueId: queueId,
          status: 'duplicate',
          clearRawBody: true,
        );
      }
      return false; // Already recorded
    }

    // 5. Merchant Counterparty Categorization Memory Check
    String effectiveCounterparty = parsed.merchant;
    String? assignedCategory;

    if (effectiveCounterparty.isNotEmpty && effectiveCounterparty != 'Unknown') {
      final override = await repo.getCounterpartyOverride(
        merchantId: merchantId,
        rawCounterpartyAlias: effectiveCounterparty,
      );
      if (override != null) {
        effectiveCounterparty = override.normalizedName;
        assignedCategory = override.assignedCategory;
      }
    }

    final txId = const Uuid().v4();
    final evidenceId = const Uuid().v4();
    final candidateId = const Uuid().v4();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final occurredIso = occurredAt.toIso8601String();

    final desc = assignedCategory != null
        ? 'SMS from $senderAddress [Category: $assignedCategory]'
        : 'SMS from $senderAddress';

    // Financial Integrity Gate:
    // If pending or overall confidence is below conservative threshold (< 0.60),
    // or if direction/amount confidence is ambiguous (< 0.80),
    // record to transaction candidates as PENDING_CONFIRMATION / REQUIRES_REVIEW
    // and do NOT commit to canonical ledger.
    final isGated = parsed.lifecycleStatus == SmsLifecycleStatus.pending ||
        parsed.overallConfidence < 0.60 ||
        parsed.directionConfidence < 0.80 ||
        parsed.amountConfidence < 0.80;
    final candidateStatus = isGated
        ? (parsed.lifecycleStatus == SmsLifecycleStatus.pending ? 'PENDING_CONFIRMATION' : 'REQUIRES_REVIEW')
        : 'PROMOTED';

    // 6. Persist Evidence, Candidate, Canonical Ledger entry, and Queue status atomically
    await repo.persistCapturedSms(
      merchantId: merchantId,
      evidenceId: evidenceId,
      candidateId: candidateId,
      txId: txId,
      idempotencyKey: idempotencyKey,
      shaHash: shaHash,
      occurredIso: occurredIso,
      nowIso: nowIso,
      rawBodyLength: rawBody.length,
      transactionType: parsed.type,
      amountPaise: parsed.amountPaise,
      paymentMode: parsed.paymentMode,
      effectiveCounterparty: effectiveCounterparty,
      bankRefNo: parsed.bankRefNo,
      sourceProvider: senderAddress,
      description: desc,
      candidateStatus: candidateStatus,
      commitToCanonicalLedger: !isGated,
      queueId: queueId,
    );

    return !isGated;
  }
}
