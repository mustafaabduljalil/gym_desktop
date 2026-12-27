import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dumbbell_desktop/app/config/app_config.dart';
import 'package:dumbbell_desktop/core/database/local_database.dart';
import 'package:path/path.dart' as p;

/// Silent background auto-updater:
/// Checks `<cloudUrl>/api/v2/desktop/latest-version` 6s after startup.
/// - Windows: downloads installer and runs InnoSetup `/VERYSILENT /RESTARTAPPLICATIONS`.
/// - macOS: downloads .dmg, mounts silently, replaces .app if writable & relaunches (or opens .dmg).
class AutoUpdateService {
  AutoUpdateService._();

  static final AutoUpdateService instance = AutoUpdateService._();
  bool _started = false;

  void scheduleSilentCheck(LocalDatabase db) {
    if (_started || (!Platform.isWindows && !Platform.isMacOS)) return;
    _started = true;
    unawaited(Future<void>.delayed(const Duration(seconds: 6), () => _checkAndApply(db)));
  }

  static bool isNewerVersion(String remote, String current) {
    List<int> parse(String v) => v
        .split('+')
        .first
        .split('.')
        .map((s) => int.tryParse(s.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
        .toList();
    final r = parse(remote);
    final c = parse(current);
    final len = r.length > c.length ? r.length : c.length;
    for (var i = 0; i < len; i++) {
      final rv = i < r.length ? r[i] : 0;
      final cv = i < c.length ? c[i] : 0;
      if (rv > cv) return true;
      if (rv < cv) return false;
    }
    return false;
  }

  Future<void> _checkAndApply(LocalDatabase db) async {
    try {
      final savedCloud = (await db.getState('cloud_url'))?.trim() ?? '';
      final baseUrl = (savedCloud.isNotEmpty ? savedCloud : AppConfig.defaultCloudUrl)
          .replaceAll(RegExp(r'/+$'), '');
      if (baseUrl.isEmpty) return;

      final dio = Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 5),
        receiveTimeout: const Duration(seconds: 15),
        headers: const {'Accept': 'application/json'},
      ));

      final res = await dio.get<Map<String, dynamic>>('$baseUrl/api/v2/desktop/latest-version');
      final body = res.data;
      if (body == null || body['success'] != true) return;
      final data = (body['data'] as Map?)?.cast<String, dynamic>();
      if (data == null) return;

      final remoteVersion = (data['version'] ?? '').toString().trim();
      if (remoteVersion.isEmpty || !isNewerVersion(remoteVersion, AppConfig.appVersion)) {
        return;
      }

      if (Platform.isWindows) {
        final url = (data['windows_url'] ?? '').toString().trim();
        if (url.isEmpty) return;
        final installerPath = p.join(Directory.systemTemp.path, 'Dumbbell-Update-$remoteVersion.exe');
        await dio.download(url, installerPath, options: Options(receiveTimeout: const Duration(minutes: 5)));
        if (!File(installerPath).existsSync()) return;

        await Process.start(
          installerPath,
          const [
            '/VERYSILENT',
            '/SUPPRESSMSGBOXES',
            '/NORESTART',
            '/CLOSEAPPLICATIONS',
            '/RESTARTAPPLICATIONS',
          ],
          mode: ProcessStartMode.detached,
        );
        exit(0);
      }

      if (Platform.isMacOS) {
        final url = (data['macos_url'] ?? '').toString().trim();
        if (url.isEmpty) return;
        final dmgPath = p.join(Directory.systemTemp.path, 'Dumbbell-Update-$remoteVersion.dmg');
        await dio.download(url, dmgPath, options: Options(receiveTimeout: const Duration(minutes: 5)));
        if (!File(dmgPath).existsSync()) return;

        final mountDir = p.join(Directory.systemTemp.path, 'dumbbell_mnt_$remoteVersion');
        await Directory(mountDir).create(recursive: true);
        final attach = await Process.run('hdiutil', ['attach', '-nobrowse', '-quiet', '-mountpoint', mountDir, dmgPath]);
        if (attach.exitCode != 0) {
          await Process.start('open', [dmgPath], mode: ProcessStartMode.detached);
          return;
        }

        try {
          final appEntities = Directory(mountDir)
              .listSync()
              .whereType<Directory>()
              .where((d) => d.path.endsWith('.app'))
              .toList();
          if (appEntities.isEmpty) return;

          final sourceApp = appEntities.first.path;
          final exeDir = File(Platform.resolvedExecutable).parent.parent.parent;
          final targetApp = exeDir.path.endsWith('.app') ? exeDir.path : '/Applications/Dumbbell.app';

          final copyRes = await Process.run('ditto', [sourceApp, targetApp]);
          await Process.run('hdiutil', ['detach', mountDir, '-quiet']);
          if (copyRes.exitCode == 0) {
            await Process.start('open', ['-n', targetApp], mode: ProcessStartMode.detached);
            exit(0);
          } else {
            await Process.start('open', [dmgPath], mode: ProcessStartMode.detached);
          }
        } catch (_) {
          await Process.run('hdiutil', ['detach', mountDir, '-quiet']);
        }
      }
    } catch (_) {
      // Silent: never interrupt offline or online usage if update check fails
    }
  }
}
