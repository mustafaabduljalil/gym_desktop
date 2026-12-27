import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';

/// Computes a stable, tamper-resistant Windows Hardware Machine ID
/// (e.g. HWD-9F3A-7721-C04E-8B12) from Registry MachineGuid + CPU + Motherboard.
class MachineIdService {
  String? _cached;

  Future<String> getMachineId() async {
    if (_cached != null) return _cached!;

    final parts = <String>[];

    if (Platform.isWindows) {
      parts.add(await _runCmd('reg', [
        'query',
        r'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Cryptography',
        '/v',
        'MachineGuid',
      ]));
      parts.add(await _runCmd('wmic', ['cpu', 'get', 'ProcessorId']));
      parts.add(await _runCmd('wmic', ['baseboard', 'get', 'SerialNumber']));
    } else if (Platform.isMacOS) {
      final ioreg = await _runCmd('ioreg', ['-rd1', '-c', 'IOPlatformExpertDevice']);
      final uuidMatch = RegExp(r'"IOPlatformUUID"\s*=\s*"([^"]+)"').firstMatch(ioreg);
      final serialMatch = RegExp(r'"IOPlatformSerialNumber"\s*=\s*"([^"]+)"').firstMatch(ioreg);
      final stableMac = [
        if (uuidMatch != null) 'uuid:${uuidMatch.group(1)}',
        if (serialMatch != null) 'serial:${serialMatch.group(1)}',
      ].join('|');
      parts.add(stableMac.isNotEmpty ? stableMac : ioreg);
    } else if (File('/etc/machine-id').existsSync()) {
      parts.add(File('/etc/machine-id').readAsStringSync().trim());
    }

    final raw = parts.where((p) => p.isNotEmpty).join('|');
    final material = raw.isNotEmpty
        ? 'dumbbell-hwid-v1|$raw'
        : 'dumbbell-hwid-v1|${Platform.localHostname}|${Platform.operatingSystem}';

    final digest = sha256.convert(utf8.encode(material)).toString().toUpperCase();
    _cached =
        'HWD-${digest.substring(0, 4)}-${digest.substring(4, 8)}-${digest.substring(8, 12)}-${digest.substring(12, 16)}';
    return _cached!;
  }

  Future<String> _runCmd(String exe, List<String> args) async {
    try {
      final result = await Process.run(exe, args, runInShell: false);
      if (result.exitCode == 0) {
        return result.stdout.toString().trim();
      }
    } catch (_) {
      // Fallback gracefully if a WMI field is unavailable on virtualized PCs
    }
    return '';
  }
}
