import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:frontend/core/database/local_database_service.dart';
import 'package:frontend/core/database/local_database_schema.dart';
import 'package:frontend/features/capture/domain/sms_parser.dart';
import 'package:frontend/features/capture/domain/sms_service.dart';
import 'package:frontend/features/procurement/data/local_procurement_repository.dart';

/// Runs on a real device against a REAL SQLite file (isolated temp database,
/// never the app's live ledger) using only synthetic messages.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const merchantId = 'itest-merchant';
  late LocalDatabaseService db;

  setUp(() async {
    final dir = await getTemporaryDirectory();
    final path = p.join(dir.path, 'itest_${DateTime.now().microsecondsSinceEpoch}.db');
    LocalDatabaseService.instance.reset();
    db = LocalDatabaseService.instance;
    await db.initialize(customDbPath: path);
    final now = DateTime.now().toUtc().toIso8601String();
    await db.driver!.execute(
      'INSERT INTO ${LocalDatabaseSchema.tableMerchantProfile} (id, display_name, currency, created_at, updated_at, status) '
      "VALUES (?, 'Test Store', 'INR', ?, ?, 'ACTIVE')",
      [merchantId, now, now],
    );
  });

  tearDown(() => LocalDatabaseService.instance.reset());

  testWidgets('SMS credit/debit reach the real ledger exactly once', (tester) async {
    const credit = 'Rs. 1,250.50 credited to A/c XX5678 on 28-Nov-26 from Kavita UPI Ref 1122334455';
    final parsed = SmsParser.parse(credit)!;

    final first = await SmsService.persistParsedSmsTransaction(
      smsId: 'sms:HDFCBK:1:credit1',
      parsed: parsed,
      senderAddress: 'VM-HDFCBK',
      occurredAt: DateTime.utc(2026, 11, 28, 10),
      rawBody: credit,
      dbService: db,
    );
    expect(first, isTrue, reason: 'real SQLite insert must succeed');

    // Same SMS replayed (broadcast + inbox sync) must not duplicate.
    await SmsService.persistParsedSmsTransaction(
      smsId: 'sms:HDFCBK:1:credit1',
      parsed: parsed,
      senderAddress: 'VM-HDFCBK',
      occurredAt: DateTime.utc(2026, 11, 28, 10),
      rawBody: credit,
      dbService: db,
    );

    final rows = await db.driver!.query(
      'SELECT amount_minor_units, transaction_type FROM ${LocalDatabaseSchema.tableCanonicalTransactions} WHERE merchant_id = ?',
      [merchantId],
    );
    expect(rows.length, 1);
    expect(rows.first['amount_minor_units'], 125050);
  });

  testWidgets('Quotation approval is atomic, single-use and closes the request', (tester) async {
    final repo = LocalProcurementRepository(dbService: db);
    final supplier = await repo.createSupplier(merchantId: merchantId, name: 'Patel Mart');
    final req = await repo.createPurchaseRequest(
      merchantId: merchantId,
      title: 'Rice',
      itemName: 'Basmati',
      quantity: 500,
      unit: 'kg',
    );
    final quote = await repo.createQuotation(
      merchantId: merchantId,
      purchaseRequestId: req.id,
      supplierId: supplier.id,
      supplierName: supplier.name,
      itemName: 'Basmati',
      quantity: 500,
      unit: 'kg',
      unitPriceMinorUnits: 10000,
      gstRatePercent: 18.0,
      freightMinorUnits: 120000,
    );
    // 500kg * Rs100 = 50,000 + 18% GST 9,000 + freight 1,200 = Rs 60,200
    expect(quote.totalLandedCostMinorUnits, 6020000);

    final ob = await repo.approveQuotationAndCreateObligation(
      merchantId: merchantId,
      quotationId: quote.id,
      paymentDueDate: DateTime.now().add(const Duration(days: 30)),
    );
    expect(ob.outstandingMinorUnits, 6020000);
    expect(ob.status, 'PENDING');

    await expectLater(
      repo.approveQuotationAndCreateObligation(
        merchantId: merchantId,
        quotationId: quote.id,
        paymentDueDate: DateTime.now(),
      ),
      throwsA(isA<StateError>()),
    );
    expect((await repo.getSupplierObligations(merchantId: merchantId)).length, 1);

    final reqs = await repo.getPurchaseRequests(merchantId: merchantId);
    expect(reqs.first.status, 'ORDERED');
    await expectLater(
      repo.updatePurchaseRequest(
        id: req.id,
        merchantId: merchantId,
        title: 'x',
        itemName: 'x',
        quantity: 1,
        unit: 'kg',
      ),
      throwsA(isA<StateError>()),
    );
  });
}
