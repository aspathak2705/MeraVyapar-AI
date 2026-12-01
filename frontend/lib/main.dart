import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/theme/app_theme.dart';
import 'core/router/app_router.dart';
import 'core/localization/locale_provider.dart';
import 'core/backup/encrypted_local_backup_service.dart';
import 'features/capture/domain/sms_service.dart';
import 'l10n/app_localizations.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Roll back any restore that was interrupted (crash/kill) before the database opens.
  await EncryptedLocalBackupService.recoverInterruptedRestore();

  final smsService = SmsService();
  if (await smsService.checkSmsPermissions()) {
    smsService.startListening();
  }

  runApp(const ProviderScope(child: MeraVyaparApp()));
}

class MeraVyaparApp extends ConsumerWidget {
  const MeraVyaparApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentLocale = ref.watch(localeProvider);

    return MaterialApp(
      title: 'MeraVyapar AI',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.lightTheme,
      themeMode: ThemeMode.light,
      locale: currentLocale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: const AppRouter(),
    );
  }
}
