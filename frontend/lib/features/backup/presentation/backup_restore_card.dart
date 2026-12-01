import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../../core/backup/encrypted_local_backup_service.dart';

/// Merchant-facing export / restore controls for the encrypted local backup.
/// Everything stays on the device until the merchant explicitly shares the file.
class BackupRestoreCard extends StatefulWidget {
  final String merchantId;
  const BackupRestoreCard({super.key, required this.merchantId});

  @override
  State<BackupRestoreCard> createState() => _BackupRestoreCardState();
}

class _BackupRestoreCardState extends State<BackupRestoreCard> {
  final EncryptedLocalBackupService _service = EncryptedLocalBackupService();
  bool _busy = false;

  Future<String?> _askPassphrase({required String title, required bool confirm}) {
    final first = TextEditingController();
    final second = TextEditingController();
    String? error;
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: first,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Backup passphrase (min 10 characters)'),
              ),
              if (confirm)
                TextField(
                  controller: second,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Repeat passphrase'),
                ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(error!, style: const TextStyle(color: Colors.red, fontSize: 12)),
                ),
              if (confirm)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'If you forget this passphrase the backup cannot be recovered.',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                if (first.text.length < 10) {
                  setLocal(() => error = 'Use at least 10 characters');
                } else if (confirm && first.text != second.text) {
                  setLocal(() => error = 'Passphrases do not match');
                } else {
                  Navigator.pop(ctx, first.text);
                }
              },
              child: const Text('Continue'),
            ),
          ],
        ),
      ),
    );
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _createBackup() async {
    final pass = await _askPassphrase(title: 'Protect your backup', confirm: true);
    if (pass == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final tmp = await getTemporaryDirectory();
      final result = await _service.createEncryptedBackup(
        merchantId: widget.merchantId,
        passphrase: pass,
        outputDirectoryPath: tmp.path,
      );
      if (!result.success || result.backupFilePath == null) {
        _toast(result.errorMessage ?? 'Backup failed');
        return;
      }
      await SharePlus.instance.share(
        ShareParams(files: [XFile(result.backupFilePath!)], text: 'MeraVyapar encrypted backup'),
      );
    } catch (e) {
      _toast('Backup failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restoreBackup() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Replace all current data?'),
        content: const Text(
          'Restoring a backup replaces ALL data currently on this phone with the contents of the backup. '
          'This cannot be undone. Create a backup of the current data first if you need it.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Choose backup file'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final picked = await FilePicker.platform.pickFiles(type: FileType.any);
    final path = picked?.files.single.path;
    if (path == null || !mounted) return;
    final pass = await _askPassphrase(title: 'Enter backup passphrase', confirm: false);
    if (pass == null || !mounted) return;

    setState(() => _busy = true);
    try {
      final result = await _service.restoreEncryptedBackup(backupFilePath: path, passphrase: pass);
      if (!mounted) return;
      if (result.success) {
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            title: const Text('Restore complete'),
            content: const Text('Your data has been restored. The app will now close; open it again to continue.'),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
          ),
        );
        await SystemNavigator.pop();
      } else {
        _toast(result.errorMessage ?? 'Restore failed');
      }
    } catch (e) {
      _toast('Restore failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.lock_outline, color: Color(0xFF4338CA), size: 22),
                SizedBox(width: 10),
                Expanded(
                  child: Text('Encrypted Backup & Restore', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Your backup is encrypted with AES-256 and a passphrase only you know. '
              'You choose where to save it; nothing is uploaded automatically.',
              style: TextStyle(fontSize: 12, color: Color(0xFF64748B), height: 1.35),
            ),
            const SizedBox(height: 12),
            if (_busy)
              const Center(child: Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator()))
            else
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _createBackup,
                      icon: const Icon(Icons.upload_file, size: 18),
                      label: const Text('Create backup'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _restoreBackup,
                      icon: const Icon(Icons.restore, size: 18),
                      label: const Text('Restore'),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
