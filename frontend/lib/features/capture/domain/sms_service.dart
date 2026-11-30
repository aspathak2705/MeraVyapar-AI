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

  final parsed = SmsParser.parse(body);
  if (parsed == null || !parsed.isEligible) return;

  final id = smsIdentity(message);
  final DateTime date;
  if (message.dateSent != null && message.dateSent! > 0) {
    date = DateTime.fromMillisecondsSinceEpoch(message.dateSent!, isUtc: true);
  } else if (message.date != null && message.date! > 0) {
    date = DateTime.fromMillisecondsSinceEpoch(message.date!, isUtc: true);
  } else {
    date = DateTime.now().toUtc();
  }

  await SmsService.persistParsedSmsTransaction(
    smsId: id,
    parsed: parsed,
    senderAddress: message.address ?? 'SMS',
    occurredAt: date,
    rawBody: body,
  );
}

class SmsService {
  static final SmsService _instance = SmsService._internal();
  factory SmsService() => _instance;
  SmsService._internal();

  final Telephony _telephony = Telephony.instance;
  bool _listening = false;
  Future<void>? _sync;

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

  /// Subscribe to incoming SMS broadcasts (foreground & background)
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
      syncInbox();
    } catch (e) {
      debugPrint('SMS listener registration failed: $e');
    }
  }

  /// Recover missed SMS transactions from the past 30 days
  Future<void> syncInbox() => _sync ??= _syncInbox().whenComplete(() {
        _sync = null;
      });

  Future<void> _syncInbox() async {
    if (!isPlatformSupported) return;
    try {
      final granted = await checkSmsPermissions();
      if (!granted) return;

      final since = DateTime.now().subtract(const Duration(days: 30));
      final messages = await _telephony.getInboxSms(
        columns: [
          SmsColumn.ADDRESS,
          SmsColumn.BODY,
          SmsColumn.DATE,
          SmsColumn.DATE_SENT,
        ],
        filter: SmsFilter.where(SmsColumn.DATE)
            .greaterThanOrEqualTo(since.millisecondsSinceEpoch.toString()),
      );

      for (final msg in messages) {
        await backgroundMessageHandler(msg);
      }
    } catch (error) {
      debugPrint('SMS inbox sync failed: $error');
    }
  }

  /// Resume listener and sync on app foreground
  Future<void> resume() async {
    if (!isPlatformSupported) return;
    final granted = await checkSmsPermissions();
    if (granted) {
      startListening();
      await syncInbox();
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

    // 6. Persist Evidence, Candidate, and Canonical Ledger entry atomically via repository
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
    );

    return !isGated;
  }
}
