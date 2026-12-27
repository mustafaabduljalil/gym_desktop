import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dumbbell_desktop/core/database/local_database.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Creates/updates a Windows Desktop shortcut (.lnk) named after the activated gym
/// and using a 256x256 .ico converted from the gym's downloaded logo.
class WindowsShortcutService {
  WindowsShortcutService._();

  static String _sanitizeFileName(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    return cleaned.isEmpty ? 'Dumbbell Gym' : cleaned;
  }

  static String _encodePowerShellUtf16Le(String script) {
    final units = script.codeUnits;
    final bytes = Uint8List(units.length * 2);
    for (var i = 0; i < units.length; i++) {
      bytes[i * 2] = units[i] & 0xFF;
      bytes[i * 2 + 1] = (units[i] >> 8) & 0xFF;
    }
    return base64Encode(bytes);
  }

  static String _psEscape(String value) => value.replaceAll("'", "''");

  static Future<void> ensureGymShortcut({
    required LocalDatabase db,
    required String gymName,
    String? logoPath,
  }) async {
    if (!Platform.isWindows) return;

    try {
      final safeName = _sanitizeFileName(gymName);
      final exePath = Platform.resolvedExecutable;
      final workingDir = File(exePath).parent.path;
      final supportDir = await getApplicationSupportDirectory();
      final icoPath = p.join(supportDir.path, 'gym_logo.ico');

      final hasLogo = logoPath != null && logoPath.isNotEmpty && File(logoPath).existsSync();
      final logoStat = hasLogo ? File(logoPath).statSync() : null;
      final signature = '$safeName|${hasLogo ? logoPath : ''}|${logoStat?.size ?? 0}|${logoStat?.modified.millisecondsSinceEpoch ?? 0}';

      final prevSignature = await db.getState('desktop_shortcut_signature');
      final prevShortcutPath = await db.getState('desktop_shortcut_path');
      if (prevSignature == signature && prevShortcutPath != null && prevShortcutPath.isNotEmpty && File(prevShortcutPath).existsSync()) {
        return;
      }

      final logoPathPs = hasLogo ? _psEscape(logoPath) : '';
      final icoPathPs = _psEscape(icoPath);
      final safeNamePs = _psEscape(safeName);
      final exePathPs = _psEscape(exePath);
      final workDirPs = _psEscape(workingDir);
      final prevPathPs = (prevShortcutPath != null && prevShortcutPath.isNotEmpty) ? _psEscape(prevShortcutPath) : '';

      final psScript = '''
\$ErrorActionPreference = 'Stop'
\$logoPath = '$logoPathPs'
\$icoPath = '$icoPathPs'
\$safeName = '$safeNamePs'
\$exePath = '$exePathPs'
\$workDir = '$workDirPs'
\$prevPath = '$prevPathPs'

\$iconLocation = "\$exePath,0"

if (\$logoPath -and (Test-Path -LiteralPath \$logoPath)) {
  try {
    Add-Type -AssemblyName System.Drawing
    \$src = [System.Drawing.Image]::FromFile(\$logoPath)
    \$size = 256
    \$bmp = New-Object System.Drawing.Bitmap(\$size, \$size)
    \$g = [System.Drawing.Graphics]::FromImage(\$bmp)
    \$g.Clear([System.Drawing.Color]::Transparent)
    \$g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    \$g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    \$g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality

    \$path = New-Object System.Drawing.Drawing2D.GraphicsPath
    \$path.AddEllipse(0, 0, \$size, \$size)
    \$g.SetClip(\$path)

    \$scale = [Math]::Min(\$size / [double]\$src.Width, \$size / [double]\$src.Height)
    \$w = [int][Math]::Round(\$src.Width * \$scale)
    \$h = [int][Math]::Round(\$src.Height * \$scale)
    \$x = [int]((\$size - \$w) / 2)
    \$y = [int]((\$size - \$h) / 2)
    \$g.DrawImage(\$src, \$x, \$y, \$w, \$h)
    \$g.ResetClip()
    \$path.Dispose()
    \$g.Dispose()
    \$src.Dispose()

    \$ms = New-Object System.IO.MemoryStream
    \$bmp.Save(\$ms, [System.Drawing.Imaging.ImageFormat]::Png)
    \$bmp.Dispose()
    \$pngBytes = \$ms.ToArray()
    \$ms.Dispose()

    \$fs = [System.IO.File]::Open(\$icoPath, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write)
    \$bw = New-Object System.IO.BinaryWriter(\$fs)
    \$bw.Write([UInt16]0)
    \$bw.Write([UInt16]1)
    \$bw.Write([UInt16]1)
    \$bw.Write([Byte]0)
    \$bw.Write([Byte]0)
    \$bw.Write([Byte]0)
    \$bw.Write([Byte]0)
    \$bw.Write([UInt16]1)
    \$bw.Write([UInt16]32)
    \$bw.Write([UInt32]\$pngBytes.Length)
    \$bw.Write([UInt32]22)
    \$bw.Write(\$pngBytes)
    \$bw.Close()
    \$fs.Close()

    if (Test-Path -LiteralPath \$icoPath) {
      \$iconLocation = "\$icoPath,0"
    }
  } catch {
    \$iconLocation = "\$exePath,0"
  }
}

\$desktop = [Environment]::GetFolderPath('Desktop')
if (-not \$desktop) { exit 0 }
\$lnkPath = Join-Path \$desktop "\$safeName.lnk"

if (\$prevPath -and (\$prevPath -ne \$lnkPath) -and (Test-Path -LiteralPath \$prevPath)) {
  try { Remove-Item -LiteralPath \$prevPath -Force } catch {}
}

\$wsh = New-Object -ComObject WScript.Shell
\$sc = \$wsh.CreateShortcut(\$lnkPath)
\$sc.TargetPath = \$exePath
\$sc.WorkingDirectory = \$workDir
\$sc.IconLocation = \$iconLocation
\$sc.Description = \$safeName
\$sc.Save()

Write-Output \$lnkPath
''';

      final encoded = _encodePowerShellUtf16Le(psScript);
      final res = await Process.run(
        'powershell.exe',
        ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', encoded],
      );

      if (res.exitCode == 0) {
        final createdPath = res.stdout.toString().trim();
        if (createdPath.isNotEmpty) {
          await db.setState('desktop_shortcut_path', createdPath);
          await db.setState('desktop_shortcut_signature', signature);
        }
      }
    } catch (_) {
      // Never block app startup or activation if shortcut creation fails
    }
  }
}
