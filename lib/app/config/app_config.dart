/// Compile-time & default runtime configuration for Dumbbell Windows Desktop.
/// Inject Ed25519 PUBLIC key at release build time using:
///   flutter build windows --release --obfuscate --split-debug-info=./symbols \
///     --dart-define=DUMBBELL_LICENSE_PUBLIC_KEY=HEX_PUBLIC_KEY \
///     --dart-define=DUMBBELL_CLOUD_URL=https://dumbbell.stagebase.cloud
class AppConfig {
  static const String appName = 'Dumbbell Desktop';
  static const String appVersion = '1.0.0';

  static const String defaultCloudUrl = String.fromEnvironment(
    'DUMBBELL_CLOUD_URL',
    defaultValue: 'https://dumbbell.stagebase.cloud',
  );

  /// Embedded Ed25519 PUBLIC key (hex). Private key NEVER exists in the desktop app.
  static const String licensePublicKeyHex = String.fromEnvironment(
    'DUMBBELL_LICENSE_PUBLIC_KEY',
    defaultValue: '',
  );

  static const Duration syncOutboxPollInterval = Duration(milliseconds: 350);
  static const Duration syncFallbackPullInterval = Duration(seconds: 15);
  static const Duration syncChecksumInterval = Duration(minutes: 20);
  static const Duration autoBackupInterval = Duration(hours: 6);
  static const int licenseGraceDays = 7;
}
