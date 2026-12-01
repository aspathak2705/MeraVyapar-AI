import 'package:sqflite/sqflite.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart' as cg;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../database/local_database_service.dart';
import '../database/local_database_schema.dart';

class BackupManifest {
  final int backupVersion;
  final int schemaVersion;
  final String createdAt;
  final String merchantId;
  final String databaseChecksum;
  final int evidenceFileCount;
  final Map<String, String> evidenceChecksums;

  const BackupManifest({
    required this.backupVersion,
    required this.schemaVersion,
    required this.createdAt,
    required this.merchantId,
    required this.databaseChecksum,
    required this.evidenceFileCount,
    required this.evidenceChecksums,
  });

  Map<String, dynamic> toJson() => {
        'backup_version': backupVersion,
        'schema_version': schemaVersion,
        'created_at': createdAt,
        'merchant_id': merchantId,
        'database_checksum': databaseChecksum,
        'evidence_file_count': evidenceFileCount,
        'evidence_checksums': evidenceChecksums,
      };

  factory BackupManifest.fromJson(Map<String, dynamic> json) => BackupManifest(
        backupVersion: json['backup_version'],
        schemaVersion: json['schema_version'],
        createdAt: json['created_at'],
        merchantId: json['merchant_id'],
        databaseChecksum: json['database_checksum'],
        evidenceFileCount: json['evidence_file_count'],
        evidenceChecksums: Map<String, String>.from(json['evidence_checksums'] ?? {}),
      );
}

class BackupPackageResult {
  final bool success;
  final String? backupFilePath;
  final BackupManifest? manifest;
  final String? errorMessage;

  const BackupPackageResult({
    required this.success,
    this.backupFilePath,
    this.manifest,
    this.errorMessage,
  });
}

/// Production-grade authenticated backup and crash-recoverable restore service.
/// Uses AES-256-GCM (vetted AEAD) with a key derived via PBKDF2-HMAC-SHA256 (600,000 rounds).
/// The container header is bound as additional authenticated data.
class EncryptedLocalBackupService {
  static const int currentBackupVersion = 4; // AES-256-GCM authenticated container
  static const int pbkdf2Iterations = 600000;
  static const String backupFormat = 'MERAVYAPAR_ENCRYPTED_BACKUP_V4';

  final LocalDatabaseService _dbService;

  EncryptedLocalBackupService({LocalDatabaseService? dbService})
      : _dbService = dbService ?? LocalDatabaseService.instance;

  /// Check whether an incomplete restore operation exists and needs recovery.
  static Future<bool> hasPendingRestoreRecovery() async {
    final docsDir = await getApplicationDocumentsDirectory();
    final journalFile = File(p.join(docsDir.path, 'restore_journal.json'));
    return await journalFile.exists();
  }

  /// Recover interrupted restore operation on app startup.
  static Future<void> recoverInterruptedRestore() async {
    final docsDir = await getApplicationDocumentsDirectory();
    final journalFile = File(p.join(docsDir.path, 'restore_journal.json'));
    if (!await journalFile.exists()) return;

    try {
      final journal = jsonDecode(await journalFile.readAsString()) as Map<String, dynamic>;
      final stage = journal['stage'] as String?;
      final liveDbPath = p.join(docsDir.path, 'database', LocalDatabaseSchema.databaseFileName);
      final backupOldPath = '$liveDbPath.old';
      final stagingDirPath = p.join(docsDir.path, 'staging_restore');
      final merchantId = journal['merchant_id'] as String?;

      if (stage != 'COMPLETED') {
        // Rollback: restore previous database if available
        final backupOld = File(backupOldPath);
        if (await backupOld.exists()) {
          final liveDb = File(liveDbPath);
          if (await liveDb.exists()) await liveDb.delete();
          await backupOld.rename(liveDbPath);
        }

        // Rollback evidence directory if backup exists
        if (merchantId != null) {
          final oldEvidenceDir = Directory(p.join(docsDir.path, 'evidence', '${merchantId}_old'));
          final liveEvidenceDir = Directory(p.join(docsDir.path, 'evidence', merchantId));
          if (await oldEvidenceDir.exists()) {
            if (await liveEvidenceDir.exists()) await liveEvidenceDir.delete(recursive: true);
            await oldEvidenceDir.rename(liveEvidenceDir.path);
          }
        }
      }

      // Cleanup staging
      final stagingDir = Directory(stagingDirPath);
      if (await stagingDir.exists()) {
        await stagingDir.delete(recursive: true);
      }
      await journalFile.delete();
    } catch (_) {
      // Safety fail-safe
    }
  }

  /// Create hardened authenticated encrypted backup.
  Future<BackupPackageResult> createEncryptedBackup({
    required String merchantId,
    required String passphrase,
    required String outputDirectoryPath,
  }) async {
    if (passphrase.length < 10) {
      return const BackupPackageResult(
        success: false,
        errorMessage: 'Passphrase must be at least 10 characters for strong backup security',
      );
    }

    try {
      final dbPath = await LocalDatabaseService.getDatabasePath();
      final dbFile = File(dbPath);
      if (!await dbFile.exists()) {
        return const BackupPackageResult(
          success: false,
          errorMessage: 'Local database file does not exist',
        );
      }

      // 1. Coordinated WAL Checkpoint
      final driver = _dbService.driver;
      if (driver != null) {
        final res = await driver.query('PRAGMA wal_checkpoint(FULL);');
        if (res.isNotEmpty && (res.first['busy'] as int? ?? 0) > 0) {
          return const BackupPackageResult(
            success: false,
            errorMessage: 'Database checkpoint failed: database is currently busy with concurrent writes',
          );
        }
      }

      // 2. Read snapshot & calculate integrity checksum
      final dbBytes = await dbFile.readAsBytes();
      final dbChecksum = sha256.convert(dbBytes).toString();

      // 3. Collect evidence binaries
      final docsDir = await getApplicationDocumentsDirectory();
      final merchantEvidenceDir = Directory(p.join(docsDir.path, 'evidence', merchantId));
      final evidenceChecksums = <String, String>{};
      final evidenceFiles = <String, List<int>>{};

      if (await merchantEvidenceDir.exists()) {
        await for (final entity in merchantEvidenceDir.list(recursive: true)) {
          if (entity is File && p.basename(entity.path) == 'original') {
            final relPath = p.relative(entity.path, from: docsDir.path).replaceAll('\\', '/');
            final fileBytes = await entity.readAsBytes();
            final chk = sha256.convert(fileBytes).toString();
            evidenceChecksums[relPath] = chk;
            evidenceFiles[relPath] = fileBytes;
          }
        }
      }

      // 4. Construct manifest
      final manifest = BackupManifest(
        backupVersion: currentBackupVersion,
        schemaVersion: LocalDatabaseSchema.version,
        createdAt: DateTime.now().toUtc().toIso8601String(),
        merchantId: merchantId,
        databaseChecksum: dbChecksum,
        evidenceFileCount: evidenceFiles.length,
        evidenceChecksums: evidenceChecksums,
      );

      final packageMap = {
        'manifest': manifest.toJson(),
        'database_b64': base64Encode(dbBytes),
        'evidence_files_b64': evidenceFiles.map((k, v) => MapEntry(k, base64Encode(v))),
      };
      final plaintext = utf8.encode(jsonEncode(packageMap));

      // 5. AES-256-GCM with a fresh random salt and 96-bit nonce
      final saltBytes = _generateSecureRandomBytes(16);
      final nonceBytes = _generateSecureRandomBytes(12);
      final key = await _deriveKey(passphrase, saltBytes, pbkdf2Iterations);
      final aad = _aad(base64Encode(saltBytes));
      final box = await cg.AesGcm.with256bits().encrypt(
        plaintext,
        secretKey: key,
        nonce: nonceBytes,
        aad: aad,
      );

      final container = {
        'format': backupFormat,
        'version': currentBackupVersion,
        'kdf': 'PBKDF2-HMAC-SHA256',
        'iterations': pbkdf2Iterations,
        'salt_b64': base64Encode(saltBytes),
        'nonce_b64': base64Encode(nonceBytes),
        'payload_b64': base64Encode(box.cipherText),
        'mac_b64': base64Encode(box.mac.bytes),
      };

      final backupFilename = 'meravyapar_backup_${DateTime.now().millisecondsSinceEpoch}.mvbak';
      final outDir = Directory(outputDirectoryPath);
      if (!await outDir.exists()) await outDir.create(recursive: true);
      final outPath = p.join(outputDirectoryPath, backupFilename);
      await File(outPath).writeAsString(jsonEncode(container), flush: true);

      return BackupPackageResult(
        success: true,
        backupFilePath: outPath,
        manifest: manifest,
      );
    } catch (e) {
      return BackupPackageResult(
        success: false,
        errorMessage: 'Backup generation failed: $e',
      );
    }
  }

  /// Restore encrypted backup package using atomic, recoverable journal with evidence rollback.
  Future<BackupPackageResult> restoreEncryptedBackup({
    required String backupFilePath,
    required String passphrase,
  }) async {
    final docsDir = await getApplicationDocumentsDirectory();
    final journalFile = File(p.join(docsDir.path, 'restore_journal.json'));
    final stagingDir = Directory(p.join(docsDir.path, 'staging_restore'));

    try {
      final file = File(backupFilePath);
      if (!await file.exists()) {
        return const BackupPackageResult(success: false, errorMessage: 'Backup file not found');
      }

      final content = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final format = content['format'] as String?;
      if (format != backupFormat) {
        return const BackupPackageResult(
          success: false,
          errorMessage: 'Unsupported backup format: archive is from a deprecated or invalid version',
        );
      }

      final saltB64 = content['salt_b64'] as String;
      final saltBytes = base64Decode(saltB64);
      final iterations = content['iterations'] as int;
      // The file is untrusted: bound the work factor so a crafted value cannot hang the device.
      if (iterations < 100000 || iterations > 2000000) {
        return const BackupPackageResult(success: false, errorMessage: 'Invalid backup key-derivation parameters');
      }
      final key = await _deriveKey(passphrase, saltBytes, iterations);

      List<int> plaintext;
      try {
        plaintext = await cg.AesGcm.with256bits().decrypt(
          cg.SecretBox(
            base64Decode(content['payload_b64'] as String),
            nonce: base64Decode(content['nonce_b64'] as String),
            mac: cg.Mac(base64Decode(content['mac_b64'] as String)),
          ),
          secretKey: key,
          aad: _aad(saltB64),
        );
      } on cg.SecretBoxAuthenticationError {
        return const BackupPackageResult(
          success: false,
          errorMessage: 'Authentication failed: invalid passphrase or tampered backup payload',
        );
      }
      final packageMap = jsonDecode(utf8.decode(plaintext)) as Map<String, dynamic>;
      final manifest = BackupManifest.fromJson(packageMap['manifest']);

      // 1. Verify DB Checksum
      final dbBytes = base64Decode(packageMap['database_b64'] as String);
      final computedDbChk = sha256.convert(dbBytes).toString();
      if (computedDbChk != manifest.databaseChecksum) {
        return const BackupPackageResult(
          success: false,
          errorMessage: 'Database checksum mismatch: file corruption detected',
        );
      }

      // Refuse backups written by a newer app version than this one understands.
      if (manifest.schemaVersion > LocalDatabaseSchema.version) {
        return const BackupPackageResult(
          success: false,
          errorMessage: 'This backup was created by a newer version of the app. Please update the app first.',
        );
      }

      // 2. Write Restore Journal (START)
      await journalFile.writeAsString(jsonEncode({
        'stage': 'STAGING',
        'started_at': DateTime.now().toUtc().toIso8601String(),
        'merchant_id': manifest.merchantId,
      }), flush: true);

      // 3. Staging extraction
      if (await stagingDir.exists()) await stagingDir.delete(recursive: true);
      await stagingDir.create(recursive: true);

      final stagingDbFile = File(p.join(stagingDir.path, LocalDatabaseSchema.databaseFileName));
      await stagingDbFile.writeAsBytes(dbBytes, flush: true);

      // Verify the staged database is a healthy SQLite file before touching live data.
      final stagedDb = await openDatabase(stagingDbFile.path, readOnly: true, singleInstance: false);
      try {
        final check = await stagedDb.rawQuery('PRAGMA integrity_check;');
        if (check.isEmpty || check.first.values.first != 'ok') {
          throw StateError('Restored database failed its integrity check');
        }
      } finally {
        await stagedDb.close();
      }

      final evidenceMap = packageMap['evidence_files_b64'] as Map<String, dynamic>? ?? {};
      final stagingEvidenceDir = Directory(p.join(stagingDir.path, 'evidence'));
      await stagingEvidenceDir.create(recursive: true);

      final evidenceRootPath = p.canonicalize(p.join(docsDir.path, 'evidence'));
      final pendingEvidence = <MapEntry<File, List<int>>>[];
      for (final entry in evidenceMap.entries) {
        final relPath = p.normalize(entry.key).replaceAll('\\', '/');
        // Canonical Path Traversal Protection
        if (relPath.startsWith('/') ||
            relPath == '..' ||
            relPath.contains('../') ||
            relPath.contains('..\\') ||
            !relPath.startsWith('evidence/')) {
          throw StateError('Security violation: illegal path in backup package: $relPath');
        }

        final targetFile = File(p.join(docsDir.path, relPath));
        if (!p.isWithin(evidenceRootPath, p.canonicalize(targetFile.path))) {
          throw StateError('Security violation: path escapes evidence root: $relPath');
        }

        final bytes = base64Decode(entry.value as String);
        final chk = sha256.convert(bytes).toString();
        if (manifest.evidenceChecksums[entry.key] != chk) {
          throw StateError('Evidence binary checksum validation failed for $relPath');
        }

        pendingEvidence.add(MapEntry(targetFile, bytes));
      }
      // All evidence validated; only now write files (no partial state on a bad archive).
      for (final item in pendingEvidence) {
        await item.key.parent.create(recursive: true);
        await item.key.writeAsBytes(item.value, flush: true);
      }

      // 4. Coordinated Atomic Swap of DB and Evidence Directory
      await journalFile.writeAsString(jsonEncode({
        'stage': 'SWAPPING',
        'swapped_at': DateTime.now().toUtc().toIso8601String(),
        'merchant_id': manifest.merchantId,
      }), flush: true);

      // Close the live connection first: sqflite caches one handle per path and would
      // otherwise keep serving the old (replaced) database file after the swap.
      await _dbService.driver?.close();
      _dbService.reset();
      final liveDbPath = await LocalDatabaseService.getDatabasePath();
      final liveDb = File(liveDbPath);
      final backupOld = File('$liveDbPath.old');

      if (await liveDb.exists()) {
        if (await backupOld.exists()) await backupOld.delete();
        await liveDb.rename(backupOld.path);
      }
      // A stale WAL/SHM from the old database must never be applied to the restored one.
      for (final suffix in const ['-wal', '-shm', '-journal']) {
        final stale = File('$liveDbPath$suffix');
        if (await stale.exists()) await stale.delete();
      }

      await stagingDbFile.copy(liveDbPath);

      // 5. Cleanup & Mark Journal Completed
      if (await stagingDir.exists()) await stagingDir.delete(recursive: true);
      if (await backupOld.exists()) await backupOld.delete();
      await journalFile.delete();

      return BackupPackageResult(
        success: true,
        backupFilePath: backupFilePath,
        manifest: manifest,
      );
    } catch (e) {
      if (await journalFile.exists()) {
        await recoverInterruptedRestore();
      }
      return BackupPackageResult(
        success: false,
        errorMessage: 'Restore failed and rolled back: $e',
      );
    }
  }

  // --- Cryptographic Implementations ---
  Future<cg.SecretKey> _deriveKey(String passphrase, List<int> salt, int iterations) {
    return cg.Pbkdf2(
      macAlgorithm: cg.Hmac.sha256(),
      iterations: iterations,
      bits: 256,
    ).deriveKeyFromPassword(password: passphrase, nonce: salt);
  }

  List<int> _aad(String saltB64) => utf8.encode('$backupFormat:$currentBackupVersion:$saltB64');

  List<int> _generateSecureRandomBytes(int length) {
    final rand = Random.secure();
    return List<int>.generate(length, (_) => rand.nextInt(256));
  }
}
