import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:frontend/core/backup/encrypted_local_backup_service.dart';
import 'package:frontend/core/database/local_database_schema.dart';
import 'package:frontend/core/database/local_database_service.dart';

/// Real-device round trip of the AES-256-GCM backup against the app's own
/// (test-install) database. Uses synthetic data only.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'encrypted backup: wrong passphrase rejected, correct passphrase restores data',
    timeout: const Timeout(Duration(minutes: 6)),
    (tester) async {
      const merchantId = 'bk-merchant';
      LocalDatabaseService.instance.reset();
      final db = LocalDatabaseService.instance;
      await db.initialize();
      final now = DateTime.now().toUtc().toIso8601String();
      await db.driver!.execute(
        'INSERT OR REPLACE INTO ${LocalDatabaseSchema.tableMerchantProfile} (id, display_name, currency, created_at, updated_at, status) '
        "VALUES (?, 'Backup Store', 'INR', ?, ?, 'ACTIVE')",
        [merchantId, now, now],
      );
      await db.driver!.execute(
        'INSERT INTO ${LocalDatabaseSchema.tableCanonicalTransactions} '
        '(id, merchant_id, amount_minor_units, currency, transaction_type, payment_mode, reconciliation_status, is_simulated, idempotency_key, created_at) '
        "VALUES ('bk-tx-1', ?, 420000, 'INR', 'CREDIT', 'CASH', 'SETTLED', 0, 'bk-key-1', ?)",
        [merchantId, now],
      );

      final svc = EncryptedLocalBackupService(dbService: db);
      final outDir = (await getTemporaryDirectory()).path;
      const pass = 'correct horse battery staple';

      final created = await svc.createEncryptedBackup(
        merchantId: merchantId,
        passphrase: pass,
        outputDirectoryPath: outDir,
      );
      expect(created.success, isTrue, reason: created.errorMessage);

      final wrong = await svc.restoreEncryptedBackup(
        backupFilePath: created.backupFilePath!,
        passphrase: 'a totally wrong passphrase',
      );
      expect(wrong.success, isFalse);

      // Simulate data loss, then restore.
      await db.driver!.execute('DELETE FROM ${LocalDatabaseSchema.tableCanonicalTransactions}');
      final restored = await svc.restoreEncryptedBackup(
        backupFilePath: created.backupFilePath!,
        passphrase: pass,
      );
      expect(restored.success, isTrue, reason: restored.errorMessage);

      LocalDatabaseService.instance.reset();
      await LocalDatabaseService.instance.initialize();
      final rows = await LocalDatabaseService.instance.driver!.query(
        'SELECT amount_minor_units FROM ${LocalDatabaseSchema.tableCanonicalTransactions} WHERE id = ?',
        ['bk-tx-1'],
      );
      expect(rows.length, 1);
      expect(rows.first['amount_minor_units'], 420000);
    },
  );
}
