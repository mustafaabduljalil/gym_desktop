import 'dart:async';
import 'dart:io';
import 'package:dumbbell_desktop/app/config/app_config.dart';
import 'package:dumbbell_desktop/app/di/app_providers.dart';
import 'package:dumbbell_desktop/app/theme/dumbbell_theme.dart';
import 'package:dumbbell_desktop/core/database/local_database.dart';
import 'package:dumbbell_desktop/core/services/auto_update_service.dart';
import 'package:dumbbell_desktop/core/services/windows_shortcut_service.dart';
import 'package:dumbbell_desktop/features/onboarding/activation_screen.dart';
import 'package:dumbbell_desktop/features/onboarding/staff_login_screen.dart';
import 'package:dumbbell_desktop/shared/layout/desktop_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Configure native desktop window safely without ever blocking runApp()
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    try {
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
    } catch (_) {}
  }

  runApp(
    const ProviderScope(
      child: DumbbellDesktopApp(),
    ),
  );
}

class DumbbellDesktopApp extends ConsumerStatefulWidget {
  const DumbbellDesktopApp({super.key});

  @override
  ConsumerState<DumbbellDesktopApp> createState() => _DumbbellDesktopAppState();
}

class _DumbbellDesktopAppState extends ConsumerState<DumbbellDesktopApp> {
  bool _ready = false;
  String? _bootError;

  @override
  void initState() {
    super.initState();
    Future.microtask(_bootstrap);
  }

  Future<void> _bootstrap() async {
    setState(() {
      _ready = false;
      _bootError = null;
    });

    try {
      final vault = ref.read(secureVaultProvider);
      final dbKey = await vault.getOrCreateDatabaseKeyHex();
      await LocalDatabase.instance.initialize(encryptionKeyHex: dbKey);

      final db = LocalDatabase.instance;
      final savedLicense = await db.getState('license_text');
      final savedMode = (await db.getState('desktop_mode')) ?? 'sync';
      final savedGym = (await db.getState('gym_name')) ?? 'Dumbbell Gym';
      final savedBrand = (await db.getState('brand_color')) ?? '#FFD400';
      final savedBranchUuid = await db.getState('device_branch_uuid');
      final savedLogoUrl = await db.getState('gym_logo_url');
      final savedLogoPath = await db.getState('gym_logo_path');

      ref.read(desktopModeProvider.notifier).state = savedMode;
      ref.read(gymNameProvider.notifier).state = savedGym;
      ref.read(brandHexProvider.notifier).state = savedBrand;
      ref.read(gymLogoUrlProvider.notifier).state =
          (savedLogoUrl != null && savedLogoUrl.isNotEmpty) ? savedLogoUrl : null;
      ref.read(gymLogoPathProvider.notifier).state =
          (savedLogoPath != null && savedLogoPath.isNotEmpty && File(savedLogoPath).existsSync())
              ? savedLogoPath
              : null;
      ref.read(deviceBranchUuidProvider.notifier).state =
          (savedBranchUuid != null && savedBranchUuid.isNotEmpty) ? savedBranchUuid : null;

      var isActivated = false;
      if (savedLicense != null && savedLicense.isNotEmpty) {
        unawaited(WindowsShortcutService.ensureGymShortcut(
          db: db,
          gymName: savedGym,
          logoPath: savedLogoPath,
        ));
        if (AppConfig.licensePublicKeyHex.isEmpty) {
          isActivated = true;
        } else {
          final machineId = await ref.read(machineIdProvider).getMachineId();
          final lastClock = int.tryParse((await db.getState('license_clock_watermark')) ?? '');
          final verify = await ref.read(licenseVerifierProvider).verify(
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

      ref.read(isActivatedProvider.notifier).state = isActivated;
      AutoUpdateService.instance.scheduleSilentCheck(db);
      if (isActivated) {
        ref.read(currentUserProvider.notifier).state =
            await ref.read(gymRepositoryProvider).restoreLoggedInUser();
        await ref.read(syncEngineProvider).start();
      }

      if (mounted) {
        setState(() => _ready = true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _bootError = e.toString());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(themeModeProvider);
    final brandHex = ref.watch(brandHexProvider);
    final isActivated = ref.watch(isActivatedProvider);
    final currentUser = ref.watch(currentUserProvider);
    final accent = DumbbellTheme.parseBrandHex(brandHex);

    Widget home;
    if (_bootError != null) {
      home = _BootErrorView(error: _bootError!, onRetry: _bootstrap);
    } else if (!_ready) {
      home = const _BootSplashView();
    } else if (!isActivated) {
      home = const ActivationScreen();
    } else if (currentUser == null) {
      home = const StaffLoginScreen();
    } else {
      home = const DesktopShell();
    }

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
      themeAnimationDuration: Duration.zero,
      theme: DumbbellTheme.build(brightness: Brightness.light, accentColor: accent),
      darkTheme: DumbbellTheme.build(brightness: Brightness.dark, accentColor: accent),
      home: home,
    );
  }
}

class _BootSplashView extends StatelessWidget {
  const _BootSplashView();

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Scaffold(
      backgroundColor: t.side,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.asset(
                'assets/images/logo.png',
                width: 72,
                height: 72,
                errorBuilder: (_, __, ___) => Container(
                  width: 72,
                  height: 72,
                  color: t.accent,
                  alignment: Alignment.center,
                  child: Text('D', style: TextStyle(fontSize: 36, fontWeight: FontWeight.w900, color: t.accentInk)),
                ),
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(strokeWidth: 2.5, color: t.accent),
            ),
            const SizedBox(height: 14),
            Text(
              'جاري تشغيل Dumbbell Desktop...',
              style: TextStyle(color: t.sideInk, fontSize: 14, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

class _BootErrorView extends StatelessWidget {
  const _BootErrorView({required this.error, required this.onRetry});

  final String error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Scaffold(
      backgroundColor: t.side,
      body: Center(
        child: Container(
          width: 460,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: t.sheet,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: t.rule),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('تعذر بدء التشغيل', style: TextStyle(color: t.danger, fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              SelectableText(error, style: TextStyle(color: t.ink2, fontSize: 12, fontFamily: 'monospace')),
              const SizedBox(height: 16),
              FilledButton(onPressed: onRetry, child: const Text('إعادة المحاولة')),
            ],
          ),
        ),
      ),
    );
  }
}
