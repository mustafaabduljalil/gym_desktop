import 'package:dumbbell_desktop/core/backup/encrypted_backup_engine.dart';
import 'package:dumbbell_desktop/core/database/local_database.dart';
import 'package:dumbbell_desktop/core/security/license_verifier.dart';
import 'package:dumbbell_desktop/core/security/machine_id.dart';
import 'package:dumbbell_desktop/core/security/secure_vault.dart';
import 'package:dumbbell_desktop/core/sync/background_sync_engine.dart';
import 'package:dumbbell_desktop/core/sync/sync_applier.dart';
import 'package:dumbbell_desktop/features/checkin/checkin_engine.dart';
import 'package:dumbbell_desktop/features/members/gym_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final localDatabaseProvider = Provider<LocalDatabase>((_) => LocalDatabase.instance);
final secureVaultProvider = Provider<SecureVault>((_) => SecureVault());
final machineIdProvider = Provider<MachineIdService>((_) => MachineIdService());
final licenseVerifierProvider = Provider<LicenseVerifier>((_) => LicenseVerifier());

final backupEngineProvider = Provider<EncryptedBackupEngine>((ref) {
  return EncryptedBackupEngine(
    ref.watch(localDatabaseProvider),
    ref.watch(secureVaultProvider),
  );
});

final syncApplierProvider = Provider<SyncApplier>((ref) {
  return SyncApplier(ref.watch(localDatabaseProvider));
});

final syncEngineProvider = Provider<BackgroundSyncEngine>((ref) {
  final engine = BackgroundSyncEngine(
    db: ref.watch(localDatabaseProvider),
    vault: ref.watch(secureVaultProvider),
    machineIdService: ref.watch(machineIdProvider),
    licenseVerifier: ref.watch(licenseVerifierProvider),
    applier: ref.watch(syncApplierProvider),
    backupEngine: ref.watch(backupEngineProvider),
  );
  ref.onDispose(engine.stop);
  return engine;
});

final gymRepositoryProvider = Provider<GymRepository>((ref) {
  return GymRepository(
    db: ref.watch(localDatabaseProvider),
    vault: ref.watch(secureVaultProvider),
  );
});

final checkInEngineProvider = Provider<CheckInEngine>((ref) {
  return CheckInEngine(
    db: ref.watch(localDatabaseProvider),
    vault: ref.watch(secureVaultProvider),
  );
});

final themeModeProvider = StateProvider<ThemeMode>((_) => ThemeMode.light);
final sidebarModeProvider = StateProvider<String>((_) => 'collapsed');
final brandHexProvider = StateProvider<String>((_) => '#FFD400');
final gymNameProvider = StateProvider<String>((_) => 'Dumbbell Gym');
final gymLogoUrlProvider = StateProvider<String?>((_) => null);
final gymLogoPathProvider = StateProvider<String?>((_) => null);
final desktopModeProvider = StateProvider<String>((_) => 'sync');
final isActivatedProvider = StateProvider<bool>((_) => false);
final currentUserProvider = StateProvider<Map<String, Object?>?>((_) => null);
final deviceBranchUuidProvider = StateProvider<String?>((_) => null);
