import 'dart:io';
import 'package:dumbbell_desktop/app/config/app_config.dart';
import 'package:dumbbell_desktop/app/di/app_providers.dart';
import 'package:dumbbell_desktop/app/theme/dumbbell_theme.dart';
import 'package:dumbbell_desktop/core/database/local_database.dart';
import 'package:dumbbell_desktop/core/security/secure_vault.dart';
import 'package:dumbbell_desktop/features/onboarding/activation_screen.dart';
import 'package:dumbbell_desktop/shared/layout/desktop_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 1. Configure Native Windows Desktop Window
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    await windowManager.ensureInitialized();
    const options = WindowOptions(
      size: Size(1366, 860),
      minimumSize: Size(1024, 680),
      center: true,
      title: AppConfig.appName,
    );
    await windowManager.waitUntilReadyToShow(options, () async {
      await windowManager.show();
      await windowManager.focus();
    });
  }

  // 2. Open SQLCipher AES-256 Encrypted Database using Windows DPAPI key
  final vault = SecureVault();
  final dbKey = await vault.getOrCreateDatabaseKeyHex();
  await LocalDatabase.instance.initialize(encryptionKeyHex: dbKey);

  // 3. Load saved activation & branding state locally (100% offline boot!)
  final db = LocalDatabase.instance;
  final savedLicense = await db.getState('license_text');
  final savedMode = (await db.getState('desktop_mode')) ?? 'sync';
  final savedGym = (await db.getState('gym_name')) ?? 'Dumbbell Gym';
  final savedBrand = (await db.getState('brand_color')) ?? '#FFD400';

  final container = ProviderContainer();
  container.read(desktopModeProvider.notifier).state = savedMode;
  container.read(gymNameProvider.notifier).state = savedGym;
  container.read(brandHexProvider.notifier).state = savedBrand;

  var isActivated = false;
  if (savedLicense != null && savedLicense.isNotEmpty) {
    if (AppConfig.licensePublicKeyHex.isEmpty) {
      // Development build without embedded public key
      isActivated = true;
    } else {
      final machineId = await container.read(machineIdProvider).getMachineId();
      final lastClock = int.tryParse((await db.getState('license_clock_watermark')) ?? '');
      final verify = await container.read(licenseVerifierProvider).verify(
            licenseText: savedLicense,
            currentMachineId: machineId,
            lastClockWatermarkEpochSec: lastClock,
          );
      isActivated = verify.valid;
      if (verify.valid) {
        final nowSec = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
        if (lastClock == null || nowSec > lastClock) {
          await db.setState('license_clock_watermark', nowSec.toString());
        }
      }
    }
  }

  container.read(isActivatedProvider.notifier).state = isActivated;
  if (isActivated) {
    // Launch non-blocking background Sync + Auto-Backup workers
    await container.read(syncEngineProvider).start();
  }

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const DumbbellDesktopApp(),
    ),
  );
}

class DumbbellDesktopApp extends ConsumerWidget {
  const DumbbellDesktopApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final brandHex = ref.watch(brandHexProvider);
    final isActivated = ref.watch(isActivatedProvider);
    final accent = DumbbellTheme.parseBrandHex(brandHex);

    return MaterialApp(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      themeMode: themeMode,
      theme: DumbbellTheme.build(brightness: Brightness.light, accentColor: accent),
      darkTheme: DumbbellTheme.build(brightness: Brightness.dark, accentColor: accent),
      home: isActivated ? const DesktopShell() : const ActivationScreen(),
    );
  }
}
