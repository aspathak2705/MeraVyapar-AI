import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/core/database/local_database_service.dart';
import 'package:frontend/core/database/local_database_schema.dart';
import 'package:frontend/features/capture/domain/sms_parser.dart';
import 'package:frontend/features/capture/domain/sms_service.dart';
import 'package:frontend/features/intelligence/data/local_financial_intelligence_repository.dart';
import 'package:frontend/features/intelligence/domain/local_financial_intelligence_engine.dart';

/// Test in-memory driver simulating SQLite behavior for isolated unit tests
class TestSmsDatabaseDriver implements LocalDatabaseDriver {
  final Map<String, List<Map<String, dynamic>>> tables = {
    LocalDatabaseSchema.tableMerchantProfile: [],
    LocalDatabaseSchema.tableCanonicalTransactions: [],
    LocalDatabaseSchema.tableEvidenceMetadata: [],
    LocalDatabaseSchema.tableTransactionCandidates: [],
    LocalDatabaseSchema.tableEvidenceTombstones: [],
    LocalDatabaseSchema.tableCounterpartyOverrides: [],
    LocalDatabaseSchema.tablePaymentPromises: [],
    LocalDatabaseSchema.tableSmsProcessingQueue: [],
    LocalDatabaseSchema.tableSmsSyncCheckpoints: [],
  };

  @override
  Future<void> open(String path) async {}

  @override
  Future<void> close() async {}

  @override
  Future<void> execute(String sql, [List<dynamic>? arguments]) async {
    final lower = sql.toLowerCase().trim();

    if (lower.startsWith('insert into') || lower.startsWith('insert or ignore into')) {
      final tableName = _extractTableName(sql);
      tables.putIfAbsent(tableName, () => []);

      if (arguments != null && arguments.isNotEmpty) {
        if (tableName == LocalDatabaseSchema.tableCanonicalTransactions) {
          tables[tableName]!.add({
            'id': arguments[0],
            'merchant_id': arguments[1],
            'amount_minor_units': arguments[2],
            'currency': arguments[3],
            'transaction_type': arguments[4],
            'payment_mode': arguments[5],
            'counterparty_name': arguments[6],
            'counterparty_id': arguments[7],
            'transaction_reference': arguments[8],
            'description': arguments[9],
            'occurred_at': arguments[10],
            'reconciliation_status': arguments[11],
            'source_type': arguments[12],
            'source_provider': arguments[13],
            'is_simulated': arguments[14],
            'idempotency_key': arguments[15],
            'created_at': arguments[16],
            'updated_at': arguments[17],
          });
        } else if (tableName == LocalDatabaseSchema.tableEvidenceMetadata) {
          tables[tableName]!.add({
            'id': arguments[0],
            'merchant_id': arguments[1],
            'filename': arguments[2],
            'mime_type': arguments[3],
            'file_size_bytes': arguments[4],
            'sha256_hash': arguments[5],
            'storage_relative_path': arguments[6],
            'captured_at': arguments[7],
            'source_type': arguments[8],
          });
        } else if (tableName == LocalDatabaseSchema.tableTransactionCandidates) {
          tables[tableName]!.add({
            'id': arguments[0],
            'merchant_id': arguments[1],
            'primary_evidence_id': arguments[2],
            'transaction_type': arguments[3],
            'amount_minor_units': arguments[4],
            'currency': arguments[5],
            'transaction_timestamp': arguments[6],
            'counterparty_name': arguments[7],
            'payment_mode': arguments[8],
            'description': arguments[9],
            'lifecycle_status': arguments[10],
            'created_at': arguments[11],
            'updated_at': arguments[12],
          });
        } else if (tableName == LocalDatabaseSchema.tableEvidenceTombstones) {
          tables[tableName]!.add({
            'id': arguments[0],
            'merchant_id': arguments[1],
            'evidence_fingerprint': arguments[2],
            'source_reference': arguments[3],
            'reason': arguments[4],
            'created_at': arguments[5],
          });
        } else if (tableName == LocalDatabaseSchema.tableSmsProcessingQueue) {
          final exists = tables[tableName]!.any((r) => r['message_identity'] == arguments[2]);
          if (!exists) {
            tables[tableName]!.add({
              'id': arguments[0],
              'merchant_id': arguments[1],
              'message_identity': arguments[2],
              'sender_address': arguments[3],
              'evidence_fingerprint': arguments[4],
              'message_timestamp_ms': arguments[5],
              'raw_body': arguments[6],
              'status': 'pending',
              'retry_count': 0,
              'last_error': null,
              'associated_tx_id': null,
              'created_at': arguments[7],
              'updated_at': arguments[8],
            });
          }
        } else if (tableName == LocalDatabaseSchema.tableSmsSyncCheckpoints) {
          final idx = tables[tableName]!.indexWhere((r) => r['merchant_id'] == arguments[0]);
          if (idx >= 0) {
            final prev = tables[tableName]![idx]['last_synced_timestamp_ms'] as int? ?? 0;
            final next = arguments[1] as int;
            tables[tableName]![idx]['last_synced_timestamp_ms'] = next > prev ? next : prev;
            tables[tableName]![idx]['last_processed_at'] = arguments[2];
          } else {
            tables[tableName]!.add({
              'merchant_id': arguments[0],
              'last_synced_timestamp_ms': arguments[1],
              'last_processed_at': arguments[2],
            });
          }
        }
      }
    } else if (lower.startsWith('update')) {
      final tableName = _extractTableName(sql);
      if (tableName == LocalDatabaseSchema.tableSmsProcessingQueue && arguments != null) {
        final rows = tables[tableName] ?? [];
        if (lower.contains("set status = 'pending'") && lower.contains("status = 'processing'")) {
          final merchantId = arguments[1];
          for (final r in rows) {
            if (r['merchant_id'] == merchantId && r['status'] == 'processing' && (r['retry_count'] as int) < 3) {
              r['status'] = 'pending';
              r['updated_at'] = arguments[0];
            }
          }
        } else if (lower.contains("set status = 'processing'")) {
          final id = arguments[1];
          for (final r in rows) {
            if (r['id'] == id) {
              r['status'] = 'processing';
              r['updated_at'] = arguments[0];
            }
          }
        } else if (lower.contains("set status = 'failed'")) {
          final id = arguments[2];
          for (final r in rows) {
            if (r['id'] == id) {
              r['status'] = 'failed';
              r['retry_count'] = (r['retry_count'] as int) + 1;
              r['last_error'] = arguments[0];
              r['updated_at'] = arguments[1];
            }
          }
        } else if (lower.contains('associated_tx_id = ?')) {
          // Atomic persistCapturedSms update
          final status = arguments[0] as String;
          final txId = arguments[1];
          final updated = arguments[3];
          final id = arguments[4];
          for (final r in rows) {
            if (r['id'] == id) {
              r['status'] = status;
              r['associated_tx_id'] = txId;
              if (status == 'processed') r['raw_body'] = null;
              r['updated_at'] = updated;
            }
          }
        } else if (lower.contains('raw_body = null')) {
          final status = arguments[0];
          final txId = arguments[1];
          final updated = arguments[2];
          final id = arguments[3];
          for (final r in rows) {
            if (r['id'] == id) {
              r['status'] = status;
              if (txId != null) r['associated_tx_id'] = txId;
              r['raw_body'] = null;
              r['updated_at'] = updated;
            }
          }
        }
      }
    }
  }

  @override
  Future<List<Map<String, dynamic>>> query(String sql, [List<dynamic>? arguments]) async {
    final lower = sql.toLowerCase().trim();

    if (lower.contains('pragma user_version')) {
      return [{'user_version': 7}];
    }

    final tableName = _extractTableName(sql);
    final rows = tables[tableName] ?? [];

    if (tableName == LocalDatabaseSchema.tableMerchantProfile) {
      return rows.where((r) => r['status'] == 'ACTIVE').toList();
    }

    if (tableName == LocalDatabaseSchema.tableCanonicalTransactions) {
      if (lower.contains('where merchant_id = ? and (')) {
        final merchantId = arguments?[0];
        final idemp = arguments?[1];
        final ref = arguments?[2];
        final type = (arguments != null && arguments.length > 3) ? arguments[3] : null;
        return rows.where((r) {
          final matchesMerchant = r['merchant_id'] == merchantId;
          final matchesIdemp = idemp != null && r['idempotency_key'] == idemp;
          final matchesRef = ref != null &&
              ref.toString().isNotEmpty &&
              r['transaction_reference'] == ref &&
              (type == null || r['transaction_type'] == type);
          return matchesMerchant && (matchesIdemp || matchesRef);
        }).toList();
      }

      if (lower.contains('where merchant_id = ?')) {
        final merchantId = arguments?[0];
        return rows.where((r) => r['merchant_id'] == merchantId).toList();
      }
    }

    if (tableName == LocalDatabaseSchema.tableSmsProcessingQueue) {
      final merchantId = arguments?[0];
      return rows
          .where((r) =>
              r['merchant_id'] == merchantId &&
              (r['status'] == 'pending' || r['status'] == 'failed') &&
              (r['retry_count'] as int) < 3)
          .toList();
    }

    if (tableName == LocalDatabaseSchema.tableSmsSyncCheckpoints) {
      final merchantId = arguments?[0];
      return rows.where((r) => r['merchant_id'] == merchantId).toList();
    }

    if (tableName == LocalDatabaseSchema.tableEvidenceTombstones) {
      final merchantId = arguments?[0];
      final idemp = arguments?[1];
      final ref = arguments?[2];
      return rows.where((r) {
        final matchesMerchant = r['merchant_id'] == merchantId;
        final matchesIdemp = r['evidence_fingerprint'] == idemp;
        final matchesRef = ref != null &&
            ref.toString().isNotEmpty &&
            r['source_reference'] == ref;
        return matchesMerchant && (matchesIdemp || matchesRef);
      }).toList();
    }

    if (tableName == LocalDatabaseSchema.tableCounterpartyOverrides) {
      return [];
    }

    if (tableName == LocalDatabaseSchema.tablePaymentPromises) {
      return [];
    }

    return rows;
  }

  @override
  Future<void> transaction(Future<void> Function(LocalDatabaseDriver txn) action) async {
    await action(this);
  }

  String _extractTableName(String sql) {
    final clean = sql.replaceAll(RegExp(r'\s+'), ' ').trim();
    final lower = clean.toLowerCase();

    if (lower.startsWith('insert into') || lower.startsWith('insert or ignore into')) {
      final parts = clean.split(' ');
      final intoIdx = parts.indexWhere((p) => p.toLowerCase() == 'into');
      if (intoIdx != -1 && intoIdx + 1 < parts.length) {
        return parts[intoIdx + 1].replaceAll('(', '').trim();
      }
    }

    if (lower.startsWith('update ')) {
      final afterUpdate = clean.substring(7).trim();
      return afterUpdate.split(' ').first.trim();
    }

    if (lower.contains('from ')) {
      final fromIdx = clean.toLowerCase().indexOf('from ');
      final afterFrom = clean.substring(fromIdx + 5).trim();
      final tableToken = afterFrom.split(' ').first;
      return tableToken.trim();
    }

    return '';
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('1. Parser Unit Tests — Realistic Indian Bank & UPI Formats', () {
    test('Debit SMS (verb-first): debited by Rs. 500.00', () {
      const sms = 'A/c *1234 debited by Rs. 500.00 on 28-Nov-26 by UPI Swiggy Ref: 9876543210';
      final parsed = SmsParser.parse(sms);

      expect(parsed, isNotNull);
      expect(parsed!.isEligible, isTrue);
      expect(parsed.rawDirection, 'debit');
      expect(parsed.type, 'MONEY_OUT');
      expect(parsed.amount, '500.00');
      expect(parsed.amountPaise, 50000);
      expect(parsed.merchant, 'Swiggy');
      expect(parsed.paymentMode, 'UPI');
      expect(parsed.bankRefNo, '9876543210');
      expect(parsed.accountNo, '1234');
    });

    test('Credit SMS (amount-first): Rs. 1,250.50 credited to A/c', () {
      const sms = 'Rs. 1,250.50 credited to A/c XX5678 on 28-Nov-26 from Kavita UPI Ref 1122334455';
      final parsed = SmsParser.parse(sms);

      expect(parsed, isNotNull);
      expect(parsed!.isEligible, isTrue);
      expect(parsed.rawDirection, 'credit');
      expect(parsed.type, 'MONEY_IN');
      expect(parsed.amount, '1250.50');
      expect(parsed.amountPaise, 125050);
      expect(parsed.merchant, 'Kavita');
      expect(parsed.paymentMode, 'UPI');
      expect(parsed.bankRefNo, '1122334455');
    });

    test('Person-to-Merchant Credit: X paid you ₹1,500.00', () {
      const sms = 'KAVITA SANDEEP PATHAK paid you ₹1,500.00 on PhonePe UPI Ref 88776655';
      final parsed = SmsParser.parse(sms);

      expect(parsed, isNotNull);
      expect(parsed!.isEligible, isTrue);
      expect(parsed.type, 'MONEY_IN');
      expect(parsed.amountPaise, 150000);
      expect(parsed.merchant, 'KAVITA SANDEEP PATHAK');
      expect(parsed.paymentMode, 'UPI');
      expect(parsed.bankRefNo, '88776655');
    });

    test('Card Debit at POS: INR 250.00 debited at DMART', () {
      const sms = 'Your card ending with 4321 debited for INR 250.00 at DMART on 28-Nov-26';
      final parsed = SmsParser.parse(sms);

      expect(parsed, isNotNull);
      expect(parsed!.isEligible, isTrue);
      expect(parsed.type, 'MONEY_OUT');
      expect(parsed.amountPaise, 25000);
      expect(parsed.merchant, 'DMart');
      expect(parsed.paymentMode, 'Card');
      expect(parsed.accountNo, '4321');
    });

    test('Postfix currency: 500.00 INR debited at Store', () {
      const sms = 'A/c XX1234 debited for 500.00 INR at Reliance Fresh on 28-Nov-26';
      final parsed = SmsParser.parse(sms);

      expect(parsed, isNotNull);
      expect(parsed!.isEligible, isTrue);
      expect(parsed.type, 'MONEY_OUT');
      expect(parsed.amount, '500.00');
      expect(parsed.amountPaise, 50000);
      expect(parsed.merchant, 'Reliance Fresh');
    });

    test('Refund / Reversal: Rs 350.00 refunded', () {
      const sms = 'Rs 350.00 refunded to your A/c XX1234 for Swiggy txn ref 77665544';
      final parsed = SmsParser.parse(sms);

      expect(parsed, isNotNull);
      expect(parsed!.isEligible, isTrue);
      expect(parsed.type, 'MONEY_IN');
      expect(parsed.amountPaise, 35000);
      expect(parsed.merchant, 'Swiggy');
      expect(parsed.lifecycleStatus, SmsLifecycleStatus.refund);
      expect(parsed.lifecycleConfidence, 0.98);
      expect(parsed.overallConfidence, greaterThanOrEqualTo(0.85));
    });

    test('Pending transaction SMS lifecycle status', () {
      const sms = 'Rs 450.00 debited from A/c XX1234 for payment initiated, txn pending confirmation';
      final parsed = SmsParser.parse(sms);

      expect(parsed, isNotNull);
      expect(parsed!.isEligible, isTrue);
      expect(parsed.lifecycleStatus, SmsLifecycleStatus.pending);
      expect(parsed.overallConfidence, greaterThanOrEqualTo(0.80));
    });
  });

  group('2. Amount & Paise Normalization Tests', () {
    test('Converts formatted INR strings to exact integer minor units (paise)', () {
      expect(SmsParser.parsePaise('500'), 50000);
      expect(SmsParser.parsePaise('500.00'), 50000);
      expect(SmsParser.parsePaise('1,250.50'), 125050);
      expect(SmsParser.parsePaise('12,34,567.89'), 123456789);
      expect(SmsParser.parsePaise('0.75'), 75);
      expect(SmsParser.parsePaise('0.05'), 5);
      expect(SmsParser.parsePaise('100.5'), 10050);
    });
  });

  group('3. Non-Transactional & Filter Checks', () {
    test('Filters out OTP messages', () {
      const sms = 'Your one time password (OTP) is 482910 for txn of Rs 500.00 at Amazon. Do not share.';
      final parsed = SmsParser.parse(sms);

      expect(parsed, isNotNull);
      expect(parsed!.isEligible, isFalse);
      expect(parsed.classification, 'OTP');
    });

    test('Filters out Promotional & Loan offers', () {
      const sms = 'Pre-approved business loan of Rs 5,00,000 for you. Apply now on MeraVyapar.';
      final parsed = SmsParser.parse(sms);

      expect(parsed, isNotNull);
      expect(parsed!.isEligible, isFalse);
      expect(parsed.classification, 'PROMO');
    });

    test('Filters out Payment Collect Requests', () {
      const sms = 'Sharma Traders has requested Rs 4,500.00 from you on Google Pay. Review and pay.';
      final parsed = SmsParser.parse(sms);

      expect(parsed, isNotNull);
      expect(parsed!.isEligible, isFalse);
      expect(parsed.classification, 'PAYMENT_REQUEST');
    });

    test('Filters out Failed / Declined Transactions', () {
      const sms = 'Transaction of Rs 1,200.00 failed at POS terminal. If debited, will be reversed in 3 days.';
      final parsed = SmsParser.parse(sms);

      expect(parsed, isNotNull);
      expect(parsed!.isEligible, isFalse);
      expect(parsed.classification, 'FAILED');
    });

    test('Filters out Balance Inquiry notifications without movement', () {
      const sms = 'Avail Bal in A/c XX1234 is Rs 45,210.00 as on 28-Nov-26.';
      final parsed = SmsParser.parse(sms);

      expect(parsed, isNotNull);
      expect(parsed!.isEligible, isFalse);
      expect(parsed.classification, 'BALANCE_ONLY');
    });
  });

  group('4. Persistence, Deduplication & Cash-Flow Engine Integration', () {
    late TestSmsDatabaseDriver testDriver;
    const testMerchantId = 'merchant_test_123';

    setUp(() async {
      testDriver = TestSmsDatabaseDriver();
      LocalDatabaseService.instance.reset();
      await LocalDatabaseService.instance.initialize(
        customDriver: testDriver,
        customDbPath: ':memory:',
      );
      testDriver.tables[LocalDatabaseSchema.tableMerchantProfile]!.add({
        'id': testMerchantId,
        'display_name': 'Test Merchant Store',
        'status': 'ACTIVE',
      });
    });

    tearDown(() {
      LocalDatabaseService.instance.reset();
    });

    test('Persists incoming credit SMS and updates total inflows', () async {
      const creditSms = 'Rs. 1,250.50 credited to A/c XX5678 on 28-Nov-26 from Kavita UPI Ref 1122334455';
      final parsed = SmsParser.parse(creditSms)!;

      final success = await SmsService.persistParsedSmsTransaction(
        smsId: 'sms:HDFCBK:1795840000:credit1',
        parsed: parsed,
        senderAddress: 'VM-HDFCBK',
        occurredAt: DateTime.utc(2026, 11, 28, 10, 0),
        rawBody: creditSms,
        dbService: LocalDatabaseService.instance,
      );

      expect(success, isTrue);

      final canonicalTable = testDriver.tables[LocalDatabaseSchema.tableCanonicalTransactions]!;
      expect(canonicalTable.length, 1);
      final row = canonicalTable.first;
      expect(row['merchant_id'], testMerchantId);
      expect(row['transaction_type'], 'MONEY_IN');
      expect(row['amount_minor_units'], 125050);
      expect(row['counterparty_name'], 'Kavita');
      expect(row['transaction_reference'], '1122334455');
      expect(row['source_type'], 'SMS');
    });

    test('Persists outgoing debit SMS and updates total outflows', () async {
      const debitSms = 'A/c *1234 debited by Rs. 500.00 on 28-Nov-26 by UPI Swiggy Ref: 9876543210';
      final parsed = SmsParser.parse(debitSms)!;

      final success = await SmsService.persistParsedSmsTransaction(
        smsId: 'sms:HDFCBK:1795840001:debit1',
        parsed: parsed,
        senderAddress: 'VM-HDFCBK',
        occurredAt: DateTime.utc(2026, 11, 28, 10, 5),
        rawBody: debitSms,
        dbService: LocalDatabaseService.instance,
      );

      expect(success, isTrue);

      final canonicalTable = testDriver.tables[LocalDatabaseSchema.tableCanonicalTransactions]!;
      expect(canonicalTable.length, 1);
      final row = canonicalTable.first;
      expect(row['transaction_type'], 'MONEY_OUT');
      expect(row['amount_minor_units'], 50000);
      expect(row['counterparty_name'], 'Swiggy');
      expect(row['transaction_reference'], '9876543210');
    });

    test('Deduplicates repeated SMS broadcast or inbox sync with same identity', () async {
      const creditSms = 'Rs. 1,250.50 credited to A/c XX5678 on 28-Nov-26 from Kavita UPI Ref 1122334455';
      final parsed = SmsParser.parse(creditSms)!;
      final db = LocalDatabaseService.instance;

      final firstInsert = await SmsService.persistParsedSmsTransaction(
        smsId: 'sms:HDFCBK:1795840000:credit1',
        parsed: parsed,
        senderAddress: 'VM-HDFCBK',
        occurredAt: DateTime.utc(2026, 11, 28, 10, 0),
        rawBody: creditSms,
        dbService: db,
      );
      expect(firstInsert, isTrue);

      // Repeat with identical ID (e.g. Inbox Sync runs after live broadcast)
      final secondInsert = await SmsService.persistParsedSmsTransaction(
        smsId: 'sms:HDFCBK:1795840000:credit1',
        parsed: parsed,
        senderAddress: 'VM-HDFCBK',
        occurredAt: DateTime.utc(2026, 11, 28, 10, 0),
        rawBody: creditSms,
        dbService: db,
      );
      expect(secondInsert, isFalse);

      final canonicalTable = testDriver.tables[LocalDatabaseSchema.tableCanonicalTransactions]!;
      expect(canonicalTable.length, 1); // No duplicate
    });

    test('Prevents re-importing merchant-tombstoned deleted transactions', () async {
      const creditSms = 'Rs. 500.00 credited to A/c XX5678 UPI Ref 99887766';
      final parsed = SmsParser.parse(creditSms)!;
      final db = LocalDatabaseService.instance;

      // Add tombstone for this reference
      testDriver.tables[LocalDatabaseSchema.tableEvidenceTombstones]!.add({
        'id': 'tomb_1',
        'merchant_id': testMerchantId,
        'evidence_fingerprint': 'sms_tomb_fingerprint',
        'source_reference': '99887766',
        'reason': 'MERCHANT_DELETED',
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });

      final insertAttempt = await SmsService.persistParsedSmsTransaction(
        smsId: 'sms:HDFCBK:1795840002:tomb',
        parsed: parsed,
        senderAddress: 'VM-HDFCBK',
        occurredAt: DateTime.utc(2026, 11, 28, 10, 10),
        rawBody: creditSms,
        dbService: db,
      );

      expect(insertAttempt, isFalse);
      final canonicalTable = testDriver.tables[LocalDatabaseSchema.tableCanonicalTransactions]!;
      expect(canonicalTable.isEmpty, isTrue);
    });

    test('Financial Intelligence Engine calculates net cash movement from persisted SMS', () async {
      final db = LocalDatabaseService.instance;

      // 1. Ingest Inflow (+₹1,250.50)
      const creditSms = 'Rs. 1,250.50 credited to A/c XX5678 on 28-Nov-26 from Kavita UPI Ref 1122334455';
      final creditParsed = SmsParser.parse(creditSms)!;
      await SmsService.persistParsedSmsTransaction(
        smsId: 'sms:HDFCBK:1:credit',
        parsed: creditParsed,
        senderAddress: 'VM-HDFCBK',
        occurredAt: DateTime.utc(2026, 11, 28, 10, 0),
        rawBody: creditSms,
        dbService: db,
      );

      // 2. Ingest Outflow (-₹500.00)
      const debitSms = 'A/c *1234 debited by Rs. 500.00 on 28-Nov-26 by UPI Swiggy Ref: 9876543210';
      final debitParsed = SmsParser.parse(debitSms)!;
      await SmsService.persistParsedSmsTransaction(
        smsId: 'sms:HDFCBK:2:debit',
        parsed: debitParsed,
        senderAddress: 'VM-HDFCBK',
        occurredAt: DateTime.utc(2026, 11, 28, 10, 5),
        rawBody: debitSms,
        dbService: db,
      );

      // 3. Compute Financial Position
      final engine = LocalFinancialIntelligenceEngine(
        repository: LocalFinancialIntelligenceRepository(dbService: db),
      );
      final metrics = await engine.calculatePosition(merchantId: testMerchantId);

      expect(metrics.totalInflowsPaise, 125050);
      expect(metrics.totalOutflowsPaise, 50000);
      expect(metrics.netCashMovementPaise, 75050);
      expect(metrics.totalInflowsInr, 1250.50);
      expect(metrics.totalOutflowsInr, 500.00);
      expect(metrics.netCashMovementInr, 750.50);
      expect(metrics.transactionCount, 2);
    });

    test('Financial Integrity Gate blocks pending transactions from entering canonical ledger', () async {
      final db = LocalDatabaseService.instance;
      const pendingSms = 'Rs 450.00 debited from A/c XX1234 for payment initiated, txn pending confirmation Ref 998877';
      final pendingParsed = SmsParser.parse(pendingSms)!;

      final success = await SmsService.persistParsedSmsTransaction(
        smsId: 'sms:HDFCBK:3:pending',
        parsed: pendingParsed,
        senderAddress: 'VM-HDFCBK',
        occurredAt: DateTime.utc(2026, 11, 28, 11, 0),
        rawBody: pendingSms,
        dbService: db,
      );

      // Should return false (gated from canonical ledger)
      expect(success, isFalse);

      // Canonical transactions should remain untouched
      final canonicalRows = testDriver.tables[LocalDatabaseSchema.tableCanonicalTransactions]!;
      expect(canonicalRows.any((r) => r['transaction_reference'] == '998877'), isFalse);

      // Candidate table MUST have the gated record with PENDING_CONFIRMATION status
      final candidateRows = testDriver.tables[LocalDatabaseSchema.tableTransactionCandidates]!;
      final gatedCandidate = candidateRows.firstWhere((r) => r['lifecycle_status'] == 'PENDING_CONFIRMATION');
      expect(gatedCandidate['amount_minor_units'], 45000);
      expect(gatedCandidate['lifecycle_status'], 'PENDING_CONFIRMATION');
    });

    test('Refund referencing same bankRefNo as debit is NOT blocked as duplicate', () async {
      final db = LocalDatabaseService.instance;
      const debitSms = 'A/c *1234 debited by Rs. 500.00 on 28-Nov-26 by UPI Swiggy Ref: 9876543210';
      final debitParsed = SmsParser.parse(debitSms)!;

      final debitOk = await SmsService.persistParsedSmsTransaction(
        smsId: 'sms:HDFCBK:debit:unique1',
        parsed: debitParsed,
        senderAddress: 'VM-HDFCBK',
        occurredAt: DateTime.utc(2026, 11, 28, 10, 0),
        rawBody: debitSms,
        dbService: db,
      );
      expect(debitOk, isTrue);

      // Now a refund arrives with the same bankRefNo
      const refundSms = 'Rs 500.00 refunded to your A/c XX1234 for Swiggy txn ref 9876543210';
      final refundParsed = SmsParser.parse(refundSms)!;

      final refundOk = await SmsService.persistParsedSmsTransaction(
        smsId: 'sms:HDFCBK:refund:unique2',
        parsed: refundParsed,
        senderAddress: 'VM-HDFCBK',
        occurredAt: DateTime.utc(2026, 11, 28, 11, 0),
        rawBody: refundSms,
        dbService: db,
      );
      expect(refundOk, isTrue);

      final canonicalRows = testDriver.tables[LocalDatabaseSchema.tableCanonicalTransactions]!;
      final matchingRows = canonicalRows.where((r) => r['transaction_reference'] == '9876543210').toList();
      expect(matchingRows.length, 2);
      expect(matchingRows.any((r) => r['transaction_type'] == 'MONEY_OUT'), isTrue);
      expect(matchingRows.any((r) => r['transaction_type'] == 'MONEY_IN'), isTrue);
    });
  });

  group('5. Durable Queue, Crash Recovery & Privacy Minimization Tests', () {
    late TestSmsDatabaseDriver testDriver;
    late LocalDatabaseService db;
    const testMerchantId = 'merchant-queue-test-001';

    setUp(() async {
      testDriver = TestSmsDatabaseDriver();
      testDriver.tables[LocalDatabaseSchema.tableMerchantProfile]!.add({
        'id': testMerchantId,
        'status': 'ACTIVE',
      });
      db = LocalDatabaseService.instance;
      db.reset();
      await db.initialize(customDriver: testDriver);
    });

    test('enqueueAndProcessSms commits atomically, updates checkpoint, and clears raw_body', () async {
      const sms = 'Your A/c XX4321 is credited by Rs. 2,500.00 via UPI from KiranaBuyer. Ref 5566778899.';
      final parsed = SmsParser.parse(sms)!;
      final tsMs = DateTime.utc(2026, 11, 30, 9, 0).millisecondsSinceEpoch;

      final ok = await SmsService.enqueueAndProcessSms(
        smsId: 'sms:HDFCBK:$tsMs:unique_q1',
        parsed: parsed,
        senderAddress: 'VM-HDFCBK',
        occurredAt: DateTime.fromMillisecondsSinceEpoch(tsMs, isUtc: true),
        messageTimestampMs: tsMs,
        rawBody: sms,
        dbService: db,
      );

      expect(ok, isTrue);
      expect(testDriver.tables[LocalDatabaseSchema.tableCanonicalTransactions]!.length, 1);

      final queueRows = testDriver.tables[LocalDatabaseSchema.tableSmsProcessingQueue]!;
      expect(queueRows.length, 1);
      expect(queueRows.first['status'], 'processed');
      expect(queueRows.first['associated_tx_id'], isNotNull);
      // Privacy minimization: raw_body must be cleared once processed
      expect(queueRows.first['raw_body'], isNull);

      final checkpoints = testDriver.tables[LocalDatabaseSchema.tableSmsSyncCheckpoints]!;
      expect(checkpoints.length, 1);
      expect(checkpoints.first['last_synced_timestamp_ms'], tsMs);
    });

    test('processPendingQueue recovers interrupted processing item (crash recovery) idempotently', () async {
      const sms = 'Your A/c XX4321 debited by Rs. 350.00 at DMart. Ref 1122334455.';
      final tsMs = DateTime.utc(2026, 11, 30, 10, 0).millisecondsSinceEpoch;

      // Simulate crash: item left in 'processing' state before commit completed
      testDriver.tables[LocalDatabaseSchema.tableSmsProcessingQueue]!.add({
        'id': 'q-crash-1',
        'merchant_id': testMerchantId,
        'message_identity': 'sms:ICICI:$tsMs:crash1',
        'sender_address': 'VM-ICICIB',
        'evidence_fingerprint': 'sms_fp_crash_1',
        'message_timestamp_ms': tsMs,
        'raw_body': sms,
        'status': 'processing',
        'retry_count': 0,
        'last_error': null,
        'associated_tx_id': null,
        'created_at': DateTime.now().toUtc().toIso8601String(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });

      final recovered = await SmsService.processPendingQueue(dbService: db);
      expect(recovered, 1);
      expect(testDriver.tables[LocalDatabaseSchema.tableCanonicalTransactions]!.length, 1);
      expect(testDriver.tables[LocalDatabaseSchema.tableSmsProcessingQueue]!.first['status'], 'processed');
      expect(testDriver.tables[LocalDatabaseSchema.tableSmsProcessingQueue]!.first['raw_body'], isNull);

      // Re-running processPendingQueue must be a no-op
      final secondRun = await SmsService.processPendingQueue(dbService: db);
      expect(secondRun, 0);
      expect(testDriver.tables[LocalDatabaseSchema.tableCanonicalTransactions]!.length, 1);
    });
  });
}
