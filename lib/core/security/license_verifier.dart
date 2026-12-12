import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import 'package:dumbbell_desktop/app/config/app_config.dart';

class LicenseCheckResult {
  const LicenseCheckResult({
    required this.valid,
    this.reason,
    this.claims,
    this.inGracePeriod = false,
  });

  final bool valid;
  final String? reason;
  final Map<String, dynamic>? claims;
  final bool inGracePeriod;

  String get mode => (claims?['mode'] as String?) ?? 'standalone';
  String get gymName => (claims?['gym_name'] as String?) ?? 'Dumbbell Gym';
  int get maxBranches => (claims?['max_branches'] as num?)?.toInt() ?? 1;
  String? get expiresAt => claims?['expires_at'] as String?;
}

/// 100% Offline Ed25519 Cryptographic License Verifier with Anti-Clock-Rollback detection.
/// Only the PUBLIC key is embedded in the Flutter binary; private key stays on Cloud Super Admin.
class LicenseVerifier {
  final Ed25519 _ed25519 = Ed25519();

  Future<LicenseCheckResult> verify({
    required String licenseText,
    required String currentMachineId,
    int? lastClockWatermarkEpochSec,
    String? overridePublicKeyHex,
  }) async {
    final pubHex = (overridePublicKeyHex ?? AppConfig.licensePublicKeyHex).trim();
    if (pubHex.isEmpty || pubHex.length != 64) {
      return const LicenseCheckResult(valid: false, reason: 'public_key_not_configured');
    }

    try {
      final cleaned = licenseText
          .replaceAll('-----BEGIN DUMBBELL LICENSE-----', '')
          .replaceAll('-----END DUMBBELL LICENSE-----', '')
          .replaceAll(RegExp(r'\s+'), '');

      final envelopeJson = utf8.decode(base64Decode(cleaned));
      final envelope = jsonDecode(envelopeJson) as Map<String, dynamic>;

      final payloadB64 = envelope['payload'] as String?;
      final signatureB64 = envelope['signature'] as String?;
      if (payloadB64 == null || signatureB64 == null) {
        return const LicenseCheckResult(valid: false, reason: 'malformed_envelope');
      }

      final payloadBytes = base64Decode(payloadB64);
      final sigBytes = base64Decode(signatureB64);
      final pubKeyBytes = _hexToBytes(pubHex);

      final isSignatureValid = await _ed25519.verify(
        payloadBytes,
        signature: Signature(
          sigBytes,
          publicKey: SimplePublicKey(pubKeyBytes, type: KeyPairType.ed25519),
        ),
      );

      if (!isSignatureValid) {
        return const LicenseCheckResult(valid: false, reason: 'invalid_signature');
      }

      final claims = jsonDecode(utf8.decode(payloadBytes)) as Map<String, dynamic>;
      final licensedMachine = (claims['machine_id'] as String? ?? '').trim().toUpperCase();
      final actualMachine = currentMachineId.trim().toUpperCase();

      if (licensedMachine != '*' && licensedMachine != actualMachine) {
        return LicenseCheckResult(
          valid: false,
          reason: 'machine_id_mismatch',
          claims: claims,
        );
      }

      // Anti-clock-rollback guard (2 hours tolerance for NTP/DST adjustments)
      final nowEpochSec = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
      if (lastClockWatermarkEpochSec != null && nowEpochSec < (lastClockWatermarkEpochSec - 7200)) {
        return LicenseCheckResult(
          valid: false,
          reason: 'clock_tampering_detected',
          claims: claims,
        );
      }

      // Expiration + grace period check
      var inGrace = false;
      final expiresStr = claims['expires_at'] as String?;
      if (expiresStr != null && expiresStr.isNotEmpty) {
        final expiresAt = DateTime.parse(expiresStr).toUtc();
        final now = DateTime.now().toUtc();
        if (now.isAfter(expiresAt)) {
          final graceEnd = expiresAt.add(const Duration(days: AppConfig.licenseGraceDays));
          if (now.isBefore(graceEnd)) {
            inGrace = true;
          } else {
            return LicenseCheckResult(
              valid: false,
              reason: 'license_expired',
              claims: claims,
            );
          }
        }
      }

      return LicenseCheckResult(
        valid: true,
        claims: claims,
        inGracePeriod: inGrace,
      );
    } catch (_) {
      return const LicenseCheckResult(valid: false, reason: 'corrupt_license_file');
    }
  }

  List<int> _hexToBytes(String hex) {
    final result = <int>[];
    for (var i = 0; i < hex.length; i += 2) {
      result.add(int.parse(hex.substring(i, i + 2), radix: 16));
    }
    return result;
  }
}
