import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:dumbbell_desktop/core/scanner/usb_scanner_service.dart';
import 'package:dumbbell_desktop/core/security/license_verifier.dart';
import 'package:flutter_test/flutter_test.dart';

String _hex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

Future<String> _signLicense(
  SimpleKeyPair kp,
  Map<String, dynamic> claims,
) async {
  final ed = Ed25519();
  final payload = utf8.encode(jsonEncode(claims));
  final sig = await ed.sign(payload, keyPair: kp);
  final envelope = jsonEncode({
    'payload': base64Encode(payload),
    'signature': base64Encode(sig.bytes),
  });
  return '-----BEGIN DUMBBELL LICENSE-----\n${base64Encode(utf8.encode(envelope))}\n-----END DUMBBELL LICENSE-----\n';
}

void main() {
  group('UsbScannerHelper', () {
    test('translates Arabic keyboard layout and Arabic-Indic digits', () {
      expect(UsbScannerHelper.normalizeScanInput('١٢٣'), '123');
      expect(UsbScannerHelper.normalizeScanInput('  ab12  '), 'ab12');
      expect(UsbScannerHelper.normalizeScanInput(''), '');
    });
  });

  group('LicenseVerifier', () {
    final verifier = LicenseVerifier();
    const machine = 'HWD-AAAA-BBBB-CCCC-DDDD';

    test('accepts a valid license, rejects other machine, tampering, expiry', () async {
      final ed = Ed25519();
      final kp = await ed.newKeyPair();
      final pub = _hex((await kp.extractPublicKey()).bytes);

      final ok = await _signLicense(kp, {
        'machine_id': machine,
        'mode': 'standalone',
        'gym_name': 'Test Gym',
        'expires_at': DateTime.now().toUtc().add(const Duration(days: 30)).toIso8601String(),
      });

      final good = await verifier.verify(
        licenseText: ok,
        currentMachineId: machine,
        overridePublicKeyHex: pub,
      );
      expect(good.valid, isTrue);
      expect(good.gymName, 'Test Gym');

      final other = await verifier.verify(
        licenseText: ok,
        currentMachineId: 'HWD-0000-0000-0000-0000',
        overridePublicKeyHex: pub,
      );
      expect(other.valid, isFalse);
      expect(other.reason, 'machine_id_mismatch');

      // Wrong public key => signature invalid
      final otherKp = await ed.newKeyPair();
      final otherPub = _hex((await otherKp.extractPublicKey()).bytes);
      final forged = await verifier.verify(
        licenseText: ok,
        currentMachineId: machine,
        overridePublicKeyHex: otherPub,
      );
      expect(forged.valid, isFalse);
      expect(forged.reason, 'invalid_signature');

      final expired = await _signLicense(kp, {
        'machine_id': machine,
        'expires_at': DateTime.now().toUtc().subtract(const Duration(days: 60)).toIso8601String(),
      });
      final exp = await verifier.verify(
        licenseText: expired,
        currentMachineId: machine,
        overridePublicKeyHex: pub,
      );
      expect(exp.valid, isFalse);
      expect(exp.reason, 'license_expired');

      // Clock set back far behind the last seen time
      final nowSec = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
      final rolled = await verifier.verify(
        licenseText: ok,
        currentMachineId: machine,
        overridePublicKeyHex: pub,
        lastClockWatermarkEpochSec: nowSec + 86400,
      );
      expect(rolled.valid, isFalse);
      expect(rolled.reason, 'clock_tampering_detected');
    });
  });
}
